# Pack 05: check manifest and runnable harness SQL for every environment (all packs' checks).
require_relative "gen_common"
nodes = load_nodes
FILES = [["01_retention_enforcement", lambda { |c| c.type == "RETENTION_ROWS_PAST_POLICY" }], ["01_retention_tags", lambda { |c| c.type == "RETENTION_TAG_EXCEPTION" }],
         ["02_fact_grain", lambda { |c| c.pack == "02" }], ["03_history", lambda { |c| c.pack == "03" }], ["04_conformance", lambda { |c| c.pack == "04" }],
         ["05_dimension_keys", lambda { |c| c.id.start_with?("DIM") }], ["05_referential_integrity", lambda { |c| c.id.start_with?("RI") }]]
summary = {}
ENVS.each do |env, file|
  map = env_map(file); cs = build_checks(nodes, map)
  rows = cs.map do |c|
    nk = c.object.split(" vs ").first.split(".")[0, 2].join("."); n = nodes[nk]
    asset = n ? [map[n.loc]["database"], map[n.loc]["schema"], n.name].join(".") : ""
    others = objects_in(c.sql).map { |o| o.delete('"') }.reject { |o| o == asset }
    [c.id, PACKS[c.pack], c.type, c.object, asset, others.join(";"), c.severity, (c.severity == "ERROR" ? "true" : "false"), c.cost, c.basis, c.desc, c.sql]
  end
  write_csv(File.join(pdir("05"), "checks_manifest_#{env}.csv"), %w[check_id pack check_type object asset additional_objects severity suggested_blocking cost_class basis expectation failing_rows_sql], rows)
  d = pdir("05", "sql", env)
  FILES.each do |name, sel|
    part = cs.select(&sel); light = part.select { |c| c.cost == "light" }; heavy = part.select { |c| c.cost == "heavy" }
    notes = name == "01_retention_tags" ? ["Reads SNOWFLAKE.ACCOUNT_USAGE.TAG_REFERENCES (needs imported privileges on the SNOWFLAKE database); the view can lag by up to two hours."] : []
    File.write(File.join(d, "#{name}.sql"), harness("#{name} checks", env, light, notes)) unless light.empty?
    File.write(File.join(d, "#{name}_heavy.sql"), harness("#{name} checks on objects assumed to be high volume (name heuristic; run on a suitably sized warehouse)", env, heavy, notes)) unless heavy.empty?
  end
  File.write(File.join(d, "99_results.sql"), "-- Summary of the checks run in this session.\nSELECT SEVERITY, CHECK_TYPE, COUNT(*) AS CHECKS_RUN, COUNT_IF(FAILING_ROWS > 0) AS CHECKS_FAILED, SUM(FAILING_ROWS) AS FAILING_ROWS FROM DQ_CHECK_RESULTS GROUP BY SEVERITY, CHECK_TYPE ORDER BY SEVERITY, CHECK_TYPE;\nSELECT * FROM DQ_CHECK_RESULTS WHERE FAILING_ROWS > 0 ORDER BY SEVERITY, CHECK_TYPE, CHECK_ID;\n")
  summary[env] = cs
end
cs = summary["EDW_PROD"]
agg = cs.group_by { |c| [PACKS[c.pack], c.type] }.sort.map { |(p, t), v| [p, t, v.length, v.count { |c| c.severity == "ERROR" }, v.count { |c| c.severity == "WARN" }, v.count { |c| c.cost == "heavy" }] }
write_csv(File.join(pdir("05"), "checks_summary.csv"), %w[pack check_type checks error warn heavy], agg)
puts mdt(%w[Pack Check Checks ERROR WARN Heavy], agg)
puts "TOTAL #{cs.length} ERROR #{cs.count { |c| c.severity == "ERROR" }} WARN #{cs.count { |c| c.severity == "WARN" }} heavy #{cs.count { |c| c.cost == "heavy" }}"
puts ENVS.keys.map { |e| "#{e}=#{summary[e].length}" }.join(" ")
puts "no asset: #{cs.select { |c| nodes[c.object.split(" vs ").first.split(".")[0, 2].join(".")].nil? }.map(&:id).inspect}"
