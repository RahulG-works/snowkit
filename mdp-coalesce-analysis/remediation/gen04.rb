# Pack 04: bus matrix, role-playing views, legacy object verdicts and conformance SQL.
require_relative "gen_common"
nodes = load_nodes; pmap = env_map; fks = fk_rows(nodes); rvs = role_views(nodes)
facts = nodes.values.select { |n| n.layer == "Curated" && n.fact? }.sort_by(&:key)
bases = fks.map { |r| r[:base_dimension] }.uniq.sort
write_csv(File.join(pdir("04"), "bus_matrix.csv"), ["fact"] + bases, facts.map { |f| [f.key] + bases.map { |b| c = fks.count { |r| r[:fact] == f.key && r[:base_dimension] == b }; c.zero? ? "" : c } })
write_csv(File.join(pdir("04"), "bus_matrix_long.csv"), %w[fact key_column lookup_object lookup_key lookup_kind base_dimension basis], fks.map { |r| [r[:fact], r[:column], r[:target], r[:target_key], r[:target_kind], r[:base_dimension], r[:basis]] })
usage = bases.map do |b|
  rs = fks.select { |r| r[:base_dimension] == b }; fs = rs.map { |r| r[:fact] }.uniq; areas = fs.map { |f| f.split(".").first.sub("CURATED_", "") }.uniq.sort
  [b, fs.length, areas.length, areas.join(";"), rs.length, rs.map { |r| r[:target] }.uniq.reject { |t| t == b }.length]
end.sort_by { |u| [-u[1], u[0]] }
write_csv(File.join(pdir("04"), "dimension_usage.csv"), %w[base_dimension facts subject_areas subject_area_list key_columns role_views_used], usage)
rvrows = rvs.map do |rv|
  v = rv[:view]; b = rv[:base]; used = fks.select { |r| r[:target] == v.key }
  [v.key, v.mat, (b ? b.key : ""), v.cols.length, rv[:computed], rv[:clause].to_s, (rv[:pure] ? "plain projection" : "filters or computes"), rv[:view_key].to_s, rv[:base_key].to_s, used.map { |r| r[:fact] }.uniq.length, used.length]
end
write_csv(File.join(pdir("04"), "role_playing_views.csv"), %w[view materialisation base_object columns computed_columns clause classification view_key base_key facts_using_it fact_key_columns], rvrows)
consumers = lambda { |d| nodes.values.select { |n| n.key != d.key && (n.deps.include?(d.key) || n.joins.join =~ /ref_no_link\(\s*['"]#{d.loc}['"]\s*,\s*['"]#{d.name}['"]/) } }
similar = lambda { |a, b| a.colnames.select { |c| b.colnames.any? { |x| norm(x) == norm(c) } } }
LEGACY = [
  ["CURATED_SMARTMETER.DIMNETWORKICP", "CURATED_DEFAULT.DIM_ICP", "Do not consolidate yet", "Versioned legacy dimension used for point-in-time joins; DIM_ICP flags no change-tracking columns, so repointing would change historical results. First pass: CNF key coverage both ways, attribute_profile.sql, HIS checks on the legacy dimension, and a decision on where ICP history will live."],
  ["CURATED_SMARTMETER.DIMICPREGISTRY", "CURATED_DEFAULT.DIM_ICP_REGISTRY_HISTORY", "Do not consolidate yet", "Legacy registry history is read by transforms; the new registry history has no graph consumers (one ref_no_link reader). First pass: CNF key coverage both ways, attribute_profile.sql, and a comparison of validity ranges for the same ICP."],
  ["CURATED_SMARTMETER.DIMTRANSFORMER", "CURATED_DEFAULT.DIM_TRANSFORMER", "Consolidation candidate after validation", "Natural key TRANSFORMERCODE to TRANSFORMER_CODE is a candidate only; confirm it identifies the same asset, then pass key coverage and the attribute profile before repointing consumers."],
  ["CURATED_SMARTMETER.DIMTRADINGPERIOD", "CURATED_DEFAULT.DIM_TRADING_PERIOD", "Repoint, then drop the alias", "Already a view over the conformed dimension; confirm the row-count check, repoint the consumer, then remove the view."],
  ["CURATED_SMARTMETER.DIMMETSERVICEELEMENT", nil, "Retire candidate", "No consumers in the export. Confirm with legacy_object_usage.sql that nothing outside Coalesce reads it."],
  ["CURATED_SMARTMETER.DIMMETSERVICELOCATION", nil, "Retire candidate", "No consumers in the export. Confirm with legacy_object_usage.sql that nothing outside Coalesce reads it."],
  ["CURATED_SMARTMETER.DIMMETERDATAPROVIDER", nil, "Keep", "No conformed counterpart found by name; read only by smart-meter transforms and data products."],
  ["CURATED_SMARTMETER.DIMENERGYFLOWDIRECTION", nil, "Keep", "No conformed counterpart found by name; read only by smart-meter transforms and data products."],
  ["CURATED_SMARTMETER.DIMDDACONTRACT", nil, "Keep", "No conformed counterpart found by name; read only by smart-meter transforms and data products."],
  ["CURATED_SMARTMETER.DIMDDAFILE", nil, "Keep", "No conformed counterpart found by name; read only by smart-meter transforms and data products."]]
leg = LEGACY.map do |k, c, verdict, why|
  d = nodes[k] or abort "missing #{k}"; cn = c && (nodes[c] or abort "missing #{c}"); cons = consumers.(d)
  [k, d.mat, d.cols.length, cons.length, cons.map(&:layer).uniq.sort.join(";"), (c || "none found by name"), (cn ? similar.(d, cn).length : ""), (cn ? consumers.(cn).length : ""), verdict, why]
end
write_csv(File.join(pdir("04"), "legacy_objects.csv"), %w[legacy_object materialisation columns consumers_in_export consumer_layers conformed_counterpart name_matched_columns counterpart_consumers verdict preconditions], leg)
PROFILE = [["CURATED_SMARTMETER.DIMNETWORKICP", "ICPNUMBER", %q(WHERE "NDSROWISCURRENT" = 'Y'), "CURATED_DEFAULT.DIM_ICP", "ICP_NUMBER", ""],
           ["CURATED_SMARTMETER.DIMICPREGISTRY", "ICP", %q(QUALIFY ROW_NUMBER() OVER (PARTITION BY "ICP" ORDER BY "ROWVALIDFROMDATE" DESC) = 1), "CURATED_DEFAULT.DIM_ICP_REGISTRY_HISTORY", "ICP_NUMBER", %q(WHERE "IS_CURRENT_FLAG" = TRUE)],
           ["CURATED_SMARTMETER.DIMTRANSFORMER", "TRANSFORMERCODE", "", "CURATED_DEFAULT.DIM_TRANSFORMER", "TRANSFORMER_CODE", ""]]
AUDIT = /\A(SYSTEM_|NDSROW|ROW(VALID|CREATE|UPDATE|ISCURRENT)|ROW_|EFFECTIVE_|IS_CURRENT)/i
ENVS.each do |env, file|
  map = env_map(file); d = pdir("04", "sql", env)
  rc = rvs.select { |rv| rv[:base] }.map { |rv| "SELECT #{lit(rv[:view].key)} AS VIEW_NAME, #{lit(rv[:base].key)} AS BASE_OBJECT, #{lit(rv[:pure] ? 'plain projection' : 'filters or computes')} AS CLASSIFICATION, (SELECT COUNT(*) FROM #{physn(rv[:view], map)}) AS VIEW_ROWS, (SELECT COUNT(*) FROM #{physn(rv[:base], map)}) AS BASE_ROWS" }
  cov = build_checks(nodes, map).select { |c| %w[LEGACY_KEY_COVERAGE DATE_VARIANT_KEY_COVERAGE].include?(c.type) }.map { |c| "SELECT #{lit(c.id)} AS CHECK_ID, #{lit(c.object)} AS COMPARISON, COUNT(*) AS KEYS_MISSING_FROM_RIGHT FROM (\n#{c.sql}\n)" }
  File.write(File.join(d, "conformance_report.sql"), [sql_header("Conformance report: role-playing view row counts and legacy-to-conformed key coverage", env, ["A plain projection must have VIEW_ROWS = BASE_ROWS. KEYS_MISSING_FROM_RIGHT > 0 means the two dimensions do not hold the same members."]),
    "", "-- 1. Role-playing views against their base dimension.", "SELECT *, VIEW_ROWS - BASE_ROWS AS DIFFERENCE FROM (\n" + rc.join("\nUNION ALL\n") + "\n) ORDER BY ABS(VIEW_ROWS - BASE_ROWS) DESC, VIEW_NAME;",
    "", "-- 2. Key coverage between legacy and conformed dimensions (each direction is one row).", cov.join("\nUNION ALL\n") + "\nORDER BY CHECK_ID;"].join("\n") + "\n")
  prof = [sql_header("Attribute profile: legacy dimension against its conformed counterpart, joined on the natural key", env, ["Columns are paired by name after removing underscores; audit and validity columns are excluded.", "DIFFERING_KEYS counts matched keys whose values differ (compared as text). The natural key for the transformer pair is a candidate only."]), ""]
  PROFILE.each do |lk, lcol, lf, rk, rcol, rf|
    l = nodes[lk]; r = nodes[rk]; pairs = l.colnames.reject { |c| c =~ AUDIT || c == lcol }.map { |c| [c, r.colnames.find { |x| norm(x) == norm(c) && x !~ AUDIT }] }.select { |_, x| x }
    abort "no pairs #{lk}" if pairs.empty?
    prof << "-- #{lk} against #{rk}: #{pairs.length} paired attributes"
    prof << "SELECT * FROM (\nSELECT COUNT(*) AS MATCHED_KEYS,\n" + pairs.map { |a, b| "COUNT_IF(TO_VARCHAR(L.#{q(a)}) IS DISTINCT FROM TO_VARCHAR(R.#{q(b)})) AS #{q(a)}" }.join(",\n") +
            "\nFROM (SELECT * FROM #{physn(l, map)} #{lf}) L\nJOIN (SELECT * FROM #{physn(r, map)} #{rf}) R ON R.#{q(rcol)} = L.#{q(lcol)}\n) UNPIVOT (DIFFERING_KEYS FOR ATTRIBUTE IN (#{pairs.map { |a, _| q(a) }.join(', ')}))\nORDER BY DIFFERING_KEYS DESC;\n"
  end
  File.write(File.join(d, "attribute_profile.sql"), prof.join("\n"))
  objs = LEGACY.map { |k, *_| physn(nodes[k], map).delete('"') }
  File.write(File.join(d, "legacy_object_usage.sql"), [sql_header("Who reads the legacy objects (last 90 days)", env, ["Reads SNOWFLAKE.ACCOUNT_USAGE.ACCESS_HISTORY (Enterprise Edition or higher; needs imported privileges on the SNOWFLAKE database)."]), "",
    "SELECT F.VALUE:\"objectName\"::STRING AS OBJECT_NAME, AH.USER_NAME, COUNT(DISTINCT AH.QUERY_ID) AS QUERIES, MAX(AH.QUERY_START_TIME) AS LAST_READ\nFROM SNOWFLAKE.ACCOUNT_USAGE.ACCESS_HISTORY AH, LATERAL FLATTEN(INPUT => AH.BASE_OBJECTS_ACCESSED) F\nWHERE AH.QUERY_START_TIME >= DATEADD(DAY, -90, CURRENT_TIMESTAMP())\nAND F.VALUE:\"objectName\"::STRING IN (#{objs.map { |o| lit(o) }.join(', ')})\nGROUP BY 1, 2 ORDER BY 1, QUERIES DESC;"].join("\n") + "\n")
end
puts "base dims=#{bases.length} facts=#{facts.length} fk=#{fks.length} role-view fk cols=#{fks.count { |r| r[:target_kind] == 'role_view' }}"
puts mdt(%w[Base Facts Areas AreaList KeyCols RoleViews], usage.first(12)); puts "dims used by >1 area: #{usage.count { |u| u[2] > 1 }}; by 1 fact only: #{usage.count { |u| u[1] == 1 }}"
puts mdt(%w[Classification Views], freq(rvrows.map { |r| [r[6], r[2]] }).map { |(a, b), c| ["#{a} of #{b}", c] })
puts mdt(%w[Legacy Mat Cols Cons Layers Counterpart Similar CCons Verdict], leg.map { |r| r[0, 9].each_with_index.map { |x, i| i == 0 || i == 5 ? x.to_s.split(".").last : x } })
