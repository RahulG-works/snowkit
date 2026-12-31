# Pack 03: history dimension inventory, static join review and consistency report SQL.
require_relative "gen_common"
nodes = load_nodes; pmap = env_map
NOTES = {
  %w[DIM_ELECTRICITY_CONNECTION CCR_APPLICATION_DETAIL] => "re-filters on the current flag and key <> 0, so fact rows that point at a superseded version drop out of this data product",
  %w[DIM_ELECTRICITY_CONNECTION CCR_FLAT_RECORD] => "joins on the surrogate key with no current filter: returns the version stored on the fact row",
  %w[DIM_FIBRE_BOX TRANSFORM_LV_RESTORATION_ONT] => "surrogate-key join with no current filter; also compares the version-specific LATEST_ALARM_ID",
  %w[DIM_FIBRE_BOX TRANSFORM_DIM_FIBRE_BOX] => "reads its own load target through ref_no_link: a self-dependency that the graph does not show",
  %w[DIM_ICP_REGISTRY_HISTORY TRANSFORM_DIM_ICP_REGISTRY_010] => "only reader of this dimension, and only through ref_no_link",
  %w[DIM_ICP_VECTOR_HISTORY DIM_MEDICALLY_DEPENDENT_ICP_TRACKING] => "view with a QUALIFY over the history; the only consumer",
  %w[DIM_NETWORK_ASSET_CHARACTERISTICS DIM_NETWORK_ASSET_CHARACTERISTICS] => "exposes every row unfiltered; safe only while one version per key exists (no change-tracking columns are flagged)",
  %w[DIMNETWORKICP TRANSFORM_EIEP3_DEFAULT_PROFILES_01] => "joins the two legacy dimensions on ICP only, with an EXISTS date filter: possible version cross-product",
  %w[DIMICPREGISTRY TRANSFORM_EIEP3_DEFAULT_PROFILES_01] => "joins the two legacy dimensions on ICP only, with an EXISTS date filter: possible version cross-product",
  %w[DIMICPREGISTRY STAGE_EIEP3_DETAIL_PRE_DATA_QUALITY_01] => "reads all versions",
  %w[DIMICPREGISTRY STAGE_EIEP3_DATA_QUALITY_EXTREME_READING] => "selects the latest version by comparing ROWVALIDTODATE with a far-future sentinel; depends on that sentinel being used consistently (see the boundary profile)",
  %w[DIMNETWORKICP TRANSFORM_EXPECTED_HALF_HOURLY_ICP_COUNT_010] => "references DIMNETWORKICP.ROWISCURRENT, which the node does not define (it defines NDSROWISCURRENT); the ON clause starts with a bare date column. Verify the compiled SQL" }
CURCOLS = %w[SYSTEM_CURRENT_FLAG IS_CURRENT_FLAG NDSROWISCURRENT ROWISCURRENT]
inv = []; rev = []
HIST.each do |h|
  d = nodes[h[:key]]
  graph = nodes.values.select { |n| n.deps.include?(d.key) && n.key != d.key }
  rnl = nodes.values.select { |n| n.joins.join =~ /ref_no_link\(\s*['"]#{d.loc}['"]\s*,\s*['"]#{d.name}['"]/ && n.key != d.key && !graph.include?(n) }
  inv << [d.key, physn(d, pmap).delete('"'), h[:kind], h[:bk].join(" + "), d.bk.join(" + "), h[:s], h[:e], h[:ver].to_s, h[:cur].to_s, h[:sk].to_s, d.ct.length, graph.length, rnl.length]
  (graph.map { |n| [n, "graph"] } + rnl.map { |n| [n, "ref_no_link"] }).sort_by { |n, _| n.key }.each do |n, how|
    txt = n.joins.join("\n"); al = aliases(n).select { |_, v| v.include?(d.key) }.keys
    used = al.flat_map { |a| txt.scan(/"?#{Regexp.escape(a)}"?\s*\.\s*"?([A-Za-z_][\w$]*)"?/i).flatten }.map(&:upcase).uniq
    usedc = used.select { |c| d.colnames.map(&:upcase).include?(c) || CURCOLS.include?(c) }
    cur = !(usedc & CURCOLS).empty?; rng = !(usedc & [h[:s], h[:e]].map(&:upcase)).empty?; sk = h[:sk] && usedc.include?(h[:sk].upcase); bk = !(usedc & h[:bk].map(&:upcase)).empty?
    pred = cur && rng ? "current flag and validity range" : cur ? "current flag" : rng ? (txt =~ /BETWEEN/i ? "validity range (BETWEEN)" : "validity range") : "none"
    key = [bk ? "business key" : nil, sk ? "surrogate key" : nil].compact.join(" and "); key = "none found in join text" if key.empty?
    assess = if pred == "current flag" then "Current version only. History is not used by this consumer."
             elsif pred =~ /validity range/ then "Point-in-time join. An inclusive range matches two versions when boundaries are shared or ranges overlap (see HIST_BOUNDARY_SHARED and HIST_OVERLAP)."
             elsif pred =~ /and/ then "Mixed predicates; review."
             elsif sk then "Version stored on the row (as-was). Correct only if the stored key was resolved point-in-time."
             else "No version predicate: every version of a key is read. Confirm this is intended." end
    assess = "Latest version selected through the end-date sentinel; not a point-in-time join." if n.name == "STAGE_EIEP3_DATA_QUALITY_EXTREME_READING"
    rev << [d.key, n.key, n.layer, how, key, pred, usedc.join(", "), assess, NOTES[[d.name, n.name]].to_s]
  end
end
write_csv(File.join(pdir("03"), "history_dimension_inventory.csv"), %w[dimension prod_object history_style version_key flagged_business_key start_column end_column version_column current_predicate key_column change_tracking_columns graph_consumers ref_no_link_readers], inv)
write_csv(File.join(pdir("03"), "history_join_review.csv"), %w[dimension consumer consumer_layer reference join_key version_predicate dimension_columns_in_join assessment note], rev)
ENVS.each do |env, file|
  map = env_map(file); out = [sql_header("History consistency report: one summary row and one boundary profile per history dimension", env, ["OVERLAPS and START_AFTER_END should be 0. SHARED_BOUNDARIES > 0 makes inclusive BETWEEN joins return two versions.", "The boundary profile shows how a closed version's end relates to the next start (Coalesce Type 2 is expected to show a 1 millisecond step)."]), ""]
  HIST.each do |h|
    d = nodes[h[:key]]; t = physn(d, map); pk = cols(h[:bk]); s = q(h[:s]); e = q(h[:e])
    live = h[:sk] ? "#{q(h[:sk])} <> 0" : h[:bk].map { |b| "#{q(b)} IS NOT NULL" }.join(" AND ")
    cur = h[:cur] ? "IFF(#{h[:cur]}, 1, 0)" : "NULL"
    inner = "SELECT #{s} AS S, #{e} AS E, LEAD(#{s}) OVER (PARTITION BY #{pk} ORDER BY #{s}) AS NEXT_S, ROW_NUMBER() OVER (PARTITION BY #{pk} ORDER BY #{s}) AS RN, #{cur} AS IS_CUR FROM #{t} WHERE #{live}"
    out << "-- #{d.key} (#{h[:kind]}; version key #{h[:bk].join(' + ')})"
    out << "SELECT #{lit(d.key)} AS DIMENSION, COUNT(*) AS VERSION_ROWS, COUNT_IF(RN = 1) AS BUSINESS_KEYS, SUM(IS_CUR) AS CURRENT_ROWS, COUNT_IF(S > E) AS START_AFTER_END, COUNT_IF(NEXT_S < E) AS OVERLAPS, COUNT_IF(NEXT_S = E) AS SHARED_BOUNDARIES, COUNT_IF(NEXT_S > DATEADD(DAY, 1, E)) AS GAPS_OVER_ONE_DAY, MAX(RN) AS MAX_VERSIONS_PER_KEY, MIN(S) AS EARLIEST_START, MAX(S) AS LATEST_START FROM (\n#{inner}\n);"
    out << "SELECT #{lit(d.key)} AS DIMENSION, IFF(NEXT_S IS NULL, 'open (latest version)', TO_VARCHAR(DATEDIFF(MILLISECOND, E, NEXT_S)) || ' ms from end to next start') AS BOUNDARY, COUNT(*) AS VERSIONS, MIN(E) AS MIN_END, MAX(E) AS MAX_END FROM (\n#{inner}\n) GROUP BY 2 ORDER BY VERSIONS DESC LIMIT 15;\n"
  end
  File.write(File.join(pdir("03", "sql", env), "history_consistency.sql"), out.join("\n"))
end
puts mdt(%w[Dimension Style CT Graph RNL], inv.map { |r| [r[0], r[2], r[10], r[11], r[12]] }); puts
puts mdt(%w[Dimension Consumer Ref Key Predicate Cols], rev.map { |r| [r[0].split(".").last, r[1].split(".").last, r[3], r[4], r[5], r[6][0, 70]] })
