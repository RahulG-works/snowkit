# Builds the full check catalogue (all packs) for one environment mapping. Read-only against the export.
require_relative "lib"; require_relative "resolve"; require_relative "checks_ret"
ENVS = { "EDW_PROD" => "EDW_PROD-106", "EDW_PREPROD" => "EDW_PREPROD-105", "EDW_TEST" => "EDW_TEST-104", "EDW_INTEGRATION" => "EDW_INTEGRATION-193" }
HEAVY = /HALF_HOURLY|POWER_QUALITY|TAG_READING|FEEDER_LOAD|SUBSTATION_LOAD|MEASUREMENT_READING|WEATHER_MEASUREMENT|LOOSE_NEUTRAL|NETWORK_CONSUMPTION/
HIST = [
  { key: "CURATED_CUSTOMER.DIM_ELECTRICITY_CONNECTION", bk: %w[APPLICATION_ID], s: "SYSTEM_START_DATE", e: "SYSTEM_END_DATE", ver: "SYSTEM_VERSION", cur: %q("SYSTEM_CURRENT_FLAG" = 'Y'), sk: "DIM_ELECTRICITY_CONNECTION_KEY", kind: "Coalesce Type 2", strict: true },
  { key: "CURATED_DEFAULT.DIM_FIBRE_BOX", bk: %w[DEVICE_ID], s: "SYSTEM_START_DATE", e: "SYSTEM_END_DATE", ver: "SYSTEM_VERSION", cur: %q("SYSTEM_CURRENT_FLAG" = 'Y'), sk: "DIM_FIBRE_BOX_KEY", kind: "Coalesce Type 2", strict: true },
  { key: "CURATED_DEFAULT.DIM_ICP_VECTOR_HISTORY", bk: %w[ICP_NUMBER], s: "SYSTEM_START_DATE", e: "SYSTEM_END_DATE", ver: "SYSTEM_VERSION", cur: %q("SYSTEM_CURRENT_FLAG" = 'Y'), sk: nil, kind: "Coalesce Type 2", strict: true },
  { key: "CURATED_DEFAULT.DIM_NETWORK_ASSET_CHARACTERISTICS", bk: %w[NETWORK_ASSET_INTERNAL_COUNTER NETWORK_ASSET_CLASS_TYPE_CODE OBJECT_ID NETWORK_ASSET_CHARACTERISTIC_VALUE_COUNTER NETWORK_ASSET_CLASS_CODE NETWORK_ASSET_INTERNAL_CHARACTERISTIC_ID], s: "SYSTEM_START_DATE", e: "SYSTEM_END_DATE", ver: "SYSTEM_VERSION", cur: %q("SYSTEM_CURRENT_FLAG" = 'Y'), sk: "DIM_NETWORK_ASSET_CHARACTERISTICS_KEY", kind: "System version columns, no change-tracking columns", strict: true, single: true },
  { key: "CURATED_DEFAULT.DIM_ICP_REGISTRY_HISTORY", bk: %w[ICP_NUMBER], s: "EFFECTIVE_START_DATE", e: "EFFECTIVE_END_DATE", ver: nil, cur: %q("IS_CURRENT_FLAG" = TRUE), sk: nil, kind: "Effective-dated history", strict: false },
  { key: "CURATED_SMARTMETER.DIMNETWORKICP", bk: %w[ICPNUMBER], s: "NDSROWVALIDFROM", e: "NDSROWVALIDTO", ver: "NDSROWVERSION", cur: %q("NDSROWISCURRENT" = 'Y'), sk: "NETWORKICPKEY", kind: "Legacy NDS validity range", strict: false },
  { key: "CURATED_SMARTMETER.DIMICPREGISTRY", bk: %w[ICP], s: "ROWVALIDFROMDATE", e: "ROWVALIDTODATE", ver: nil, cur: nil, sk: "ICPREGISTRYKEY", kind: "Legacy NDS validity range", strict: false }
].freeze
# Grain columns for facts without a flagged business key. status: description = taken from the node description; candidate = inferred, owner must confirm.
GRAIN_OVERRIDE = {
  "CURATED_CUSTOMER.FACT_CUSTOMER_PROJECT_VARIATION" => [%w[VARIATION_ID], "candidate", "VARIATION_ID is present but not flagged; no grain statement"],
  "CURATED_DEFAULT.FACT_DISTRIBUTED_GENERATION_RESERVATION" => [%w[DIM_SERVICE_REQUEST_KEY DIM_DISTRIBUTED_GENERATION_RESERVATION_GENERATING_UNIT_KEY], "description", "description: one row per generating unit per reservation request"],
  "CURATED_DEFAULT.FACT_ELECTRICITY_NETWORK_SECTION" => [%w[DIM_ELECTRICITY_NETWORK_SECTION_KEY DIM_ELECTRICITY_NETWORK_PROTECTION_SECTION_KEY], "description", "description: network section and protection section, current view only"],
  "CURATED_SMARTMETER.FACT_HALF_HOURLY_USAGE" => [%w[ICP_NUMBER READING_DATE TRADING_PERIOD_NUMBER], "description", "description: ICP per trading period per date; DATA_STREAM_ID, ENERGY_FLOW_DIRECTION_INDICATOR and UNIQUE_FILE_ID suggest a finer physical grain"],
  "CURATED_SMARTMETER.FACT_HALF_HOURLY_ESTIMATED_USAGE" => [%w[ICP_NUMBER READING_DATE TRADING_PERIOD_NUMBER], "description", "description: ICP per trading period per date; DATA_STREAM_ID and ENERGY_FLOW_DIRECTION_INDICATOR suggest a finer physical grain"],
  "CURATED_DEFAULT.FACT_DISTRIBUTED_GENERATION_EVENT" => [%w[DIM_ICP_KEY EVENT_AUDIT_NUMBER GENERATING_UNIT_CODE], "candidate", "no grain statement; event audit number per ICP and generating unit is the narrowest identifying set in the columns"],
  "CURATED_SAFETY.FACT_HSE_STATISTICS" => [%w[INCIDENT_ID INJURY_ID], "candidate", "no grain statement; upstream joins incident to injury"],
  "CURATED_DEFAULT.FACT_MATERIAL_DOCUMENTS" => [nil, "undetermined", "no grain statement; the fact carries no document line column, so the source line grain cannot be expressed with its own columns"]
}.freeze
def tsql(lines); lines.map(&:rstrip).join("\n"); end
def cols(a, al = nil); a.map { |c| al ? "#{al}.#{q(c)}" : q(c) }.join(", "); end
def dim_keycol(d)
  return d.sk.first unless d.sk.empty?
  return nil if %w[DIM_ICP_VECTOR_HISTORY DIM_ICP_REGISTRY_HISTORY].include?(d.name) || d.name =~ /\ABRIDGE/
  c = d.colnames.first; c =~ /KEY\z/i ? c : d.colnames.grep(/KEY\z/i).find { |k| norm(k) == norm(d.name.sub(/\ADIM_?/, "") + "KEY") || %w[DATE_KEY MONTH_KEY TIME_OF_DAY_KEY].include?(k) }
end
def load_pattern(f)
  pre = f.cfg["preSQL"].to_s.strip
  base = if f.sql == "56" then "looped load (#{f.cfg["loadType"] || "load type set at run time"})"
         elsif f.bk.empty? then "INSERT (no business key flagged)" else "MERGE on business key" end
  pre_d = pre.empty? ? "no pre-SQL" : (pre =~ /\ATRUNCATE/i ? "pre-SQL TRUNCATE" : (pre =~ /DELETE/i ? "pre-SQL DELETE" : "pre-SQL other"))
  "#{base}; #{pre_d}"
end
def grain_sentence(desc)
  s = desc.split(/(?<=[.;\n])\s+/).find { |x| x =~ /\bgrain\b|\b(one|1|a single)\s+(row|record|line|entry)\b|\bper\b.+\bper\b|\beach (row|record)\b/i }
  s ? s.gsub(/\s+/, " ").strip : nil
end
def fk_rows(nodes)
  rows = resolve_all(nodes)
  rows.each do |r|
    if r[:fact] == "CURATED_SMARTMETER.FACT_HALF_HOURLY_ESTIMATED_USAGE" && r[:column] == "ICP_REGISTRY_KEY"
      r[:actual_source] = "#{r[:target]}.#{r[:target_key]}"
      r[:target] = "CURATED_SMARTMETER.DIMICPREGISTRY"; r[:target_key] = "ICPREGISTRYKEY"; r[:base_dimension] = r[:target]; r[:target_kind] = "dimension"
      r[:basis] = "intended_parent_by_name"; r[:note] = "metadata maps this column to upstream NETWORK_ICP_KEY; probable column-mapping defect"
    end
  end
  rows
end
def role_views(nodes)
  ix = col_index(nodes)
  nodes.values.select { |n| n.layer == "Curated" && n.sql == "32" && n.name =~ /\ADIM/ }.sort_by(&:key).map do |v|
    base = nodes[v.deps.first]
    computed = v.cols.count { |c| t = (c["sourceColumnReferences"] || []).map { |s| s["transform"].to_s.strip }.reject(&:empty?); !t.empty? && t.any? { |e| e !~ /\A"?[\w$]+"?\."?[\w$]+"?\z/ } }
    clause = v.joins.join(" ")[/\b(WHERE|JOIN|QUALIFY|GROUP BY)\b/i]
    vk = v.colnames.find { |c| c =~ /KEY\z/i }; bkc = nil
    if vk && base
      c = v.cols.find { |x| x["name"] == vk }; r = (c["sourceColumnReferences"] || []).flat_map { |s| s["columnReferences"] || [] }
      if r.length == 1 then tn, tc = ix[[r[0]["stepCounter"], r[0]["columnCounter"]]]; bkc = tc["name"] if tn && tn.key == base.key end
    end
    { view: v, base: base, computed: computed, clause: clause, pure: (computed.zero? && clause.nil? && v.mat == "view"), view_key: vk, base_key: bkc }
  end
end
def retention_rows(nodes)
  types = {}; Dir.glob(File.join(ROOT, "nodeTypes", "*")).each { |d| id = File.basename(d)[/-(\d+)\z/, 1]; types[id] = Dir.glob(File.join(d, "*.j2")).any? { |f| File.read(f).include?("RETENTION_POLICY") } }
  prev = {}; CSV.foreach(File.join(BASE, "methodology-review/retention.csv"), headers: true) { |r| prev[r["node"]] = r }
  nodes.values.select { |n| n.layer == "Curated" }.sort_by(&:key).map do |n|
    it = (n.cfg.dig("dataRetentionPolicy", "items") || [])[0]; p = prev[n.key] || {}
    rc = it && it["retentionDateColumn"]; stored = rc.is_a?(Hash) ? rc["name"].to_s : ""
    status = p["reference_status"].to_s; col = p["column"].to_s
    local = status == "local ID match" ? col : nil
    dt = local && (n.cols.find { |c| c["name"] == local } || {})["dataType"].to_s
    tmpl = types.key?(n.sql) ? (types[n.sql] ? "yes" : "no") : "unknown (package node type)"
    tag_applied = !it ? "no policy" : (tmpl == "yes" ? (n.mat == "table" ? "yes" : "unconfirmed (non-table materialisation)") : (tmpl == "no" ? "no (template has no retention logic)" : tmpl))
    { node: n, policy: it, disposal: it && it["retentionDisposalType"], duration: it && it["retentionDuration"], period: it && it["retentionPeriodType"], status: (it ? status : "no policy"),
      resolved_col: col, local_col: local, datatype: dt, name_stored: stored, template_has_retention: tmpl, tag_applied: tag_applied }
  end
end
Check = Struct.new(:id, :pack, :type, :object, :severity, :cost, :basis, :desc, :sql)
def build_checks(nodes, map)
  cs = []; seq = Hash.new(0)
  add = lambda do |prefix, pack, type, object, sev, basis, desc, sql|
    seq[prefix] += 1
    cs << Check.new(format("%s-%04d", prefix, seq[prefix]), pack, type, object, sev, (object =~ HEAVY ? "heavy" : "light"), basis, desc, sql.gsub(/\n\s*/, "\n").strip)
  end
  cur = nodes.values.select { |n| n.layer == "Curated" }.sort_by(&:key)
  histkeys = HIST.map { |h| h[:key] }
  # ---- dimensions
  cur.select(&:dim?).each do |d|
    t = physn(d, map); k = dim_keycol(d); flagged = !d.sk.empty?
    if k
      add.("DIM", "05", "DIM_KEY_UNIQUE", d.key, flagged ? "ERROR" : "WARN", flagged ? "surrogate key flag" : "key column by naming (not flagged as surrogate key)", "#{k} is unique", "SELECT #{q(k)} FROM #{t} GROUP BY #{q(k)} HAVING COUNT(*) > 1")
      add.("DIM", "05", "DIM_KEY_NOT_NULL", d.key, flagged ? "ERROR" : "WARN", flagged ? "surrogate key flag" : "key column by naming", "#{k} is never null", "SELECT 1 FROM #{t} WHERE #{q(k)} IS NULL")
    end
    unless d.bk.empty?
      h = HIST.find { |x| x[:key] == d.key }
      if h && h[:cur] && d.bk.sort == h[:bk].sort
        add.("DIM", "05", "DIM_BUSINESS_KEY_UNIQUE", d.key, "ERROR", "business key flag, current rows only", "#{d.bk.join(' + ')} is unique among current rows", "SELECT #{cols(d.bk)} FROM #{t} WHERE #{h[:cur]} GROUP BY #{cols(d.bk)} HAVING COUNT(*) > 1")
      else
        add.("DIM", "05", "DIM_BUSINESS_KEY_UNIQUE", d.key, "ERROR", "business key flag", "#{d.bk.join(' + ')} is unique", "SELECT #{cols(d.bk)} FROM #{t} GROUP BY #{cols(d.bk)} HAVING COUNT(*) > 1")
      end
    end
    if d.cfg["insertZeroKey"] == true && flagged
      add.("DIM", "05", "DIM_ZERO_KEY_MEMBER", d.key, "ERROR", "insertZeroKey = true, zero surrogate value 0", "exactly one zero-key member exists", "SELECT C FROM (SELECT COUNT(*) AS C FROM #{t} WHERE #{q(k)} = 0) WHERE C <> 1")
    end
  end
  # ---- referential integrity
  fks = fk_rows(nodes)
  fks.each do |r|
    f = nodes[r[:fact]]; tg = nodes[r[:target]]; ft = physn(f, map); tt = physn(tg, map)
    sev = r[:basis] =~ /sql_expression|column_id_lineage/ ? "ERROR" : "WARN"
    add.("RI", "05", "FACT_FK_ORPHAN", "#{f.key}.#{r[:column]}", sev, "#{r[:basis]} -> #{tg.key}.#{r[:target_key]}", "every non-null #{r[:column]} exists in #{tg.name}.#{r[:target_key]}",
         "SELECT F.#{q(r[:column])} FROM #{ft} F WHERE F.#{q(r[:column])} IS NOT NULL AND NOT EXISTS (SELECT 1 FROM #{tt} D WHERE D.#{q(r[:target_key])} = F.#{q(r[:column])})")
    add.("RI", "05", "FACT_FK_NULL", "#{f.key}.#{r[:column]}", "WARN", r[:basis], "#{r[:column]} is populated (unknown members use the zero key, not NULL)", "SELECT 1 FROM #{ft} F WHERE F.#{q(r[:column])} IS NULL")
  end
  # ---- fact grain
  cur.select(&:fact?).each do |f|
    t = physn(f, map)
    if !f.bk.empty?
      add.("GRN", "02", "FACT_GRAIN_UNIQUE", f.key, "ERROR", "flagged business key (merge key)", "one row per #{f.bk.join(' + ')}", "SELECT #{cols(f.bk)} FROM #{t} GROUP BY #{cols(f.bk)} HAVING COUNT(*) > 1")
    else
      g, st, note = GRAIN_OVERRIDE.fetch(f.key)
      add.("GRN", "02", "FACT_GRAIN_UNIQUE", f.key, "WARN", "#{st}: #{note}", "one row per #{g.join(' + ')}", "SELECT #{cols(g)} FROM #{t} GROUP BY #{cols(g)} HAVING COUNT(*) > 1") if g
      if f.sql == "26" && f.cfg["preSQL"].to_s.strip.empty?
        c = f.colnames - %w[SYSTEM_CREATE_DATE SYSTEM_UPDATE_DATE]
        add.("GRN", "02", "FACT_FULL_ROW_DUPLICATE", f.key, "ERROR", "no business key and no pre-SQL: the Fact template inserts without clearing the target", "no fully duplicated rows (ignoring system audit columns)", "SELECT #{cols(c)} FROM #{t} GROUP BY #{cols(c)} HAVING COUNT(*) > 1")
      end
    end
  end
  ev = nodes["CURATED_SMARTMETER.FACT_HALF_HOURLY_ESTIMATED_USAGE"]
  add.("GRN", "02", "FACT_COLUMN_MAPPING", "#{ev.key}.ICP_REGISTRY_KEY", "WARN", "node metadata maps ICP_REGISTRY_KEY to upstream NETWORK_ICP_KEY", "ICP_REGISTRY_KEY is not a copy of NETWORK_ICP_KEY", "SELECT 1 FROM #{physn(ev, map)} WHERE \"ICP_REGISTRY_KEY\" = \"NETWORK_ICP_KEY\" AND \"NETWORK_ICP_KEY\" <> 0")
  # ---- history
  HIST.each do |h|
    d = nodes[h[:key]]; t = physn(d, map); pk = cols(h[:bk]); s = q(h[:s]); e = q(h[:e])
    live = h[:sk] ? "#{q(h[:sk])} <> 0" : h[:bk].map { |b| "#{q(b)} IS NOT NULL" }.join(" AND ")
    win = "SELECT #{pk}, #{s} AS S, #{e} AS E, LEAD(#{s}) OVER (PARTITION BY #{pk} ORDER BY #{s}) AS NEXT_S FROM #{t} WHERE #{live}"
    sevc = h[:strict] ? "ERROR" : "WARN"
    add.("HIS", "03", "HIST_START_AFTER_END", d.key, "ERROR", h[:kind], "#{h[:s]} is not later than #{h[:e]}", "SELECT 1 FROM #{t} WHERE #{live} AND #{e} IS NOT NULL AND #{s} > #{e}")
    add.("HIS", "03", "HIST_OVERLAP", d.key, "ERROR", h[:kind], "validity ranges of one key do not overlap", "SELECT * FROM (#{win}) WHERE NEXT_S < E")
    add.("HIS", "03", "HIST_BOUNDARY_SHARED", d.key, "WARN", h[:kind], "consecutive versions do not share a boundary value (inclusive BETWEEN joins would match both)", "SELECT * FROM (#{win}) WHERE NEXT_S = E")
    add.("HIS", "03", "HIST_GAP", d.key, "WARN", h[:kind], "no gap longer than one day between consecutive versions", "SELECT * FROM (#{win}) WHERE NEXT_S > DATEADD(DAY, 1, E)")
    vk = h[:ver] ? "#{pk}, #{q(h[:ver])}" : "#{pk}, #{s}"
    add.("HIS", "03", "HIST_VERSION_DUPLICATE", d.key, "ERROR", h[:kind], "one row per key and #{h[:ver] || h[:s]}", "SELECT #{vk} FROM #{t} WHERE #{live} GROUP BY #{vk} HAVING COUNT(*) > 1")
    if h[:cur]
      add.("HIS", "03", "HIST_CURRENT_ROW_COUNT", d.key, sevc, h[:kind], "exactly one current row per key", "SELECT #{pk} FROM #{t} WHERE #{live} GROUP BY #{pk} HAVING COUNT_IF(#{h[:cur]}) <> 1")
      add.("HIS", "03", "HIST_CURRENT_NOT_LATEST", d.key, sevc, h[:kind], "the current row is the latest version of its key", "SELECT * FROM (SELECT #{pk}, #{s} AS S, MAX(#{s}) OVER (PARTITION BY #{pk}) AS MAX_S, IFF(#{h[:cur]}, 1, 0) AS IS_CUR FROM #{t} WHERE #{live}) WHERE IS_CUR = 1 AND S < MAX_S")
    end
    add.("HIS", "03", "HIST_UNEXPECTED_VERSIONS", d.key, "WARN", "no change-tracking columns are flagged, so the template should never create a second version", "one row per business key", "SELECT #{pk} FROM #{t} WHERE #{live} GROUP BY #{pk} HAVING COUNT(*) > 1") if h[:single]
  end
  fks.select { |r| %w[CURATED_CUSTOMER.DIM_ELECTRICITY_CONNECTION CURATED_DEFAULT.DIM_FIBRE_BOX].include?(r[:target]) }.each do |r|
    f = nodes[r[:fact]]; d = nodes[r[:target]]
    add.("HIS", "03", "HIST_FACT_ON_SUPERSEDED_VERSION", "#{f.key}.#{r[:column]}", "WARN", "lookups use SYSTEM_CURRENT_FLAG = 'Y' at load time; data products that re-filter on the current flag drop these rows", "fact rows point at the current dimension version",
         "SELECT 1 FROM #{physn(f, map)} F JOIN #{physn(d, map)} D ON D.#{q(r[:target_key])} = F.#{q(r[:column])} WHERE F.#{q(r[:column])} <> 0 AND D.\"SYSTEM_CURRENT_FLAG\" <> 'Y'")
  end
  [["CURATED_SMARTMETER.FACT_HALF_HOURLY_USAGE", "NETWORK_ICP_KEY", "CURATED_SMARTMETER.DIMNETWORKICP", "NETWORKICPKEY", "NDSROWVALIDFROM", "NDSROWVALIDTO"],
   ["CURATED_SMARTMETER.FACT_HALF_HOURLY_USAGE", "ICP_REGISTRY_KEY", "CURATED_SMARTMETER.DIMICPREGISTRY", "ICPREGISTRYKEY", "ROWVALIDFROMDATE", "ROWVALIDTODATE"],
   ["CURATED_SMARTMETER.FACT_HALF_HOURLY_ESTIMATED_USAGE", "NETWORK_ICP_KEY", "CURATED_SMARTMETER.DIMNETWORKICP", "NETWORKICPKEY", "NDSROWVALIDFROM", "NDSROWVALIDTO"]].each do |fk, fc, dk, dc, s, e|
    add.("HIS", "03", "HIST_FACT_POINT_IN_TIME", "#{fk}.#{fc}", "WARN", "upstream join uses reading date BETWEEN #{s} AND #{e}", "the stored dimension version was valid on READING_DATE",
         "SELECT 1 FROM #{physn(nodes[fk], map)} F JOIN #{physn(nodes[dk], map)} D ON D.#{q(dc)} = F.#{q(fc)} WHERE F.#{q(fc)} <> 0 AND NOT (F.\"READING_DATE\" BETWEEN D.#{q(s)} AND D.#{q(e)})")
  end
  # ---- conformance
  role_views(nodes).each do |rv|
    v = rv[:view]; b = rv[:base]; next unless b
    if rv[:pure]
      add.("CNF", "04", "ROLE_VIEW_ROW_COUNT", v.key, "ERROR", "view is a plain projection of #{b.key}", "row count equals the base dimension", "SELECT A, B FROM (SELECT (SELECT COUNT(*) FROM #{physn(v, map)}) AS A, (SELECT COUNT(*) FROM #{physn(b, map)}) AS B) WHERE A <> B")
    elsif rv[:view_key] && rv[:base_key]
      add.("CNF", "04", "ROLE_VIEW_KEY_SUBSET", v.key, "WARN", "view filters or computes over #{b.key}", "every #{rv[:view_key]} exists in #{b.name}.#{rv[:base_key]}", "SELECT V.#{q(rv[:view_key])} FROM #{physn(v, map)} V WHERE NOT EXISTS (SELECT 1 FROM #{physn(b, map)} B WHERE B.#{q(rv[:base_key])} = V.#{q(rv[:view_key])})")
    end
  end
  pair = lambda do |type, la, lcol, lpred, ra, rcol, note|
    l = nodes[la]; r = nodes[ra]; w = lpred ? " AND #{lpred}" : ""
    add.("CNF", "04", type, "#{la}.#{lcol} vs #{ra}.#{rcol}", "WARN", note, "every #{l.name}.#{lcol} exists in #{r.name}.#{rcol}", "SELECT DISTINCT L.#{q(lcol)} FROM #{physn(l, map)} L WHERE L.#{q(lcol)} IS NOT NULL#{w} AND NOT EXISTS (SELECT 1 FROM #{physn(r, map)} R WHERE R.#{q(rcol)} = L.#{q(lcol)})")
  end
  pair.("LEGACY_KEY_COVERAGE", "CURATED_SMARTMETER.DIMNETWORKICP", "ICPNUMBER", %q(L."NDSROWISCURRENT" = 'Y'), "CURATED_DEFAULT.DIM_ICP", "ICP_NUMBER", "legacy NDS ICP dimension against the conformed ICP dimension")
  pair.("LEGACY_KEY_COVERAGE", "CURATED_DEFAULT.DIM_ICP", "ICP_NUMBER", nil, "CURATED_SMARTMETER.DIMNETWORKICP", "ICPNUMBER", "conformed ICP dimension against the legacy NDS ICP dimension")
  pair.("LEGACY_KEY_COVERAGE", "CURATED_SMARTMETER.DIMICPREGISTRY", "ICP", nil, "CURATED_DEFAULT.DIM_ICP_REGISTRY_HISTORY", "ICP_NUMBER", "legacy registry history against the new registry history")
  pair.("LEGACY_KEY_COVERAGE", "CURATED_DEFAULT.DIM_ICP_REGISTRY_HISTORY", "ICP_NUMBER", nil, "CURATED_SMARTMETER.DIMICPREGISTRY", "ICP", "new registry history against the legacy registry history")
  pair.("LEGACY_KEY_COVERAGE", "CURATED_SMARTMETER.DIMTRANSFORMER", "TRANSFORMERCODE", nil, "CURATED_DEFAULT.DIM_TRANSFORMER", "TRANSFORMER_CODE", "candidate natural key TRANSFORMER_CODE; owner to confirm it identifies the same asset in both dimensions")
  pair.("LEGACY_KEY_COVERAGE", "CURATED_DEFAULT.DIM_TRANSFORMER", "TRANSFORMER_CODE", nil, "CURATED_SMARTMETER.DIMTRANSFORMER", "TRANSFORMERCODE", "candidate natural key TRANSFORMER_CODE; owner to confirm")
  pair.("DATE_VARIANT_KEY_COVERAGE", "CURATED_DEFAULT.DIM_DATE", "DATE_KEY", nil, "CURATED_SMARTMETER.DIM_DATE_SF", "DIM_DATE_KEY", "DIM_DATE_SF recomputes 50 columns over DIM_DATE; it must cover the same dates")
  tp = nodes["CURATED_SMARTMETER.DIMTRADINGPERIOD"]; tb = nodes["CURATED_DEFAULT.DIM_TRADING_PERIOD"]
  add.("CNF", "04", "ROLE_VIEW_ROW_COUNT", tp.key, "ERROR", "legacy-named view over #{tb.key}", "row count equals the base dimension", "SELECT A, B FROM (SELECT (SELECT COUNT(*) FROM #{physn(tp, map)}) AS A, (SELECT COUNT(*) FROM #{physn(tb, map)}) AS B) WHERE A <> B")
  # ---- retention
  ret = retention_rows(nodes)
  ret.select { |r| r[:policy] && r[:disposal] == "Remove" && r[:local_col] && r[:node].mat == "table" && r[:duration].to_i < 99 && %w[Years Months].include?(r[:period]) }.each do |r|
    n = r[:node]; c = q(r[:local_col]); unit = r[:period] == "Years" ? "YEAR" : "MONTH"
    expr = if r[:datatype] =~ /DATE|TIME/i then "MIN(IFF(#{c}::DATE <= '1900-01-01'::DATE, NULL, #{c}::DATE))"
           elsif r[:datatype] =~ /NUMBER|INT|DECIMAL/i then "TRY_TO_DATE(TO_VARCHAR(MIN(IFF(#{c} IN (0, 19000101), NULL, #{c}))), 'YYYYMMDD')"
           else "MIN(TRY_TO_DATE(TO_VARCHAR(#{c})))" end
    add.("RET", "01", "RETENTION_ROWS_PAST_POLICY", n.key, "WARN", "policy Remove:#{r[:duration]}:#{r[:period]} on #{r[:local_col]} (#{r[:datatype]})", "no row is older than the retention period", "SELECT OLDEST FROM (SELECT #{expr} AS OLDEST FROM #{physn(n, map)}) WHERE OLDEST < DATEADD(#{unit}, -#{r[:duration].to_i}, CURRENT_DATE())")
  end
  add.("RET", "01", "RETENTION_TAG_EXCEPTION", "curated tables with a retention policy", "WARN", "expected values rendered from the export; ACCOUNT_USAGE latency applies", "RETENTION_POLICY tag is present with the configured policy and a date column", "SELECT * FROM (#{retention_tag_sql(ret, map)}) WHERE STATUS <> 'OK'")
  cs
end
