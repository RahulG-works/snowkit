# Pack 01: retention inventory, exceptions and verification SQL.
require_relative "gen_common"
nodes = load_nodes; ret = retention_rows(nodes); pmap = env_map
prev = {}; CSV.foreach(File.join(BASE, "methodology-review/retention.csv"), headers: true) { |r| prev[r["node"]] = r }
pol = lambda { |r| r[:policy] ? "#{r[:disposal]}:#{r[:duration]}:#{r[:period]}" : "" }
inv = ret.map do |r|
  n = r[:node]; p = pol.(r)
  [n.key, physn(n, pmap).delete('"'), n.sql, n.mat, p, r[:status], r[:local_col], r[:datatype], r[:name_stored], r[:template_has_retention], r[:tag_applied],
   (r[:policy] && r[:local_col] ? "#{p}:#{r[:local_col]}" : ""), (r[:policy] ? "#{p}:#{r[:name_stored]}" : "")]
end
write_csv(File.join(pdir("01"), "retention_policy_inventory.csv"), %w[node prod_object node_type materialisation policy date_column_reference_status resolved_date_column date_column_datatype column_name_stored_in_policy template_has_retention_logic tag_applied_by_template tag_value_if_column_name_is_hydrated tag_value_from_stored_name_only], inv)
ex = []
cand = lambda do |n, stored|
  c = n.colnames
  return [stored, "name stored in the policy exists on the node; only the column ID is stale"] if !stored.empty? && c.include?(stored)
  %w[SYSTEM_UPDATE_DATE ROWCREATEDATETIME SYSTEM_CREATE_DATE ROW_CREATE_DATETIME].each { |x| return [x, "most common choice among comparable nodes; owner to confirm"] if c.include?(x) }
  [nil, "no audit date column on the node; owner to nominate one"]
end
ret.each do |r|
  n = r[:node]; p = pol.(r)
  if !r[:policy] then ex << [n.key, "NO_POLICY", "CONFIRM", "#{n.sql}/#{n.mat}: no dataRetentionPolicy item", "Decide whether a policy is required; if not, record the exemption"]; next end
  if r[:status] != "local ID match"
    g = prev[n.key] && prev[n.key]["global_matches"].to_s; c, why = cand.(n, r[:name_stored])
    kind = g.empty? ? "column ID matches no column in the export" : "column ID belongs to another node (#{g})"
    ex << [n.key, "DATE_COLUMN_UNRESOLVED", "ACTION", "#{p}: #{kind}", "Re-select the retention date column in Coalesce. Candidate: #{c || 'none'} (#{why})"]
  end
  ex << [n.key, "POLICY_NOT_APPLIED", "ACTION", "#{p}: node type #{n.sql} (#{n.mat}) has no retention logic in its templates, so no tag is set", "Remove the inert policy or move it to the underlying table"] if r[:tag_applied] =~ /\Ano \(/
  ex << [n.key, "TAG_APPLICATION_UNCONFIRMED", "CONFIRM", "#{p}: materialised as #{n.mat}; the template issues ALTER TABLE ... SET TAG", "Confirm in Snowflake with verify_retention_tags.sql"] if r[:tag_applied] =~ /\Aunconfirmed/
  ex << [n.key, "DATE_COLUMN_NAME_NOT_STORED", "CONFIRM", "#{p}: retentionDateColumn holds IDs only; the template renders .name into the tag", "Run verify_retention_tags.sql: DATE_COLUMN_BLANK means the tag carries no date column"] if r[:name_stored].empty?
  ex << [n.key, "RETAIN_DISPOSAL", "INFO", "#{p}: disposal type Retain; nothing is due for removal", "Confirm the intended meaning of Retain with the policy owner"] if r[:disposal] == "Retain"
  ex << [n.key, "EFFECTIVELY_INDEFINITE", "INFO", "#{p}: removal horizon of #{r[:duration]} #{r[:period].to_s.downcase}", "Confirm this is a deliberate keep-forever marker"] if r[:disposal] == "Remove" && r[:duration].to_i >= 99
  ex << [n.key, "RETENTION_CLOCK_IS_LOAD_AUDIT_COLUMN", "INFO", "#{p}: age is measured on #{r[:local_col]}, a load audit column, not a business event date", "Confirm that age since load or last update is the intended retention clock"] if r[:local_col] =~ /\A(SYSTEM_(UPDATE|CREATE)_DATE|ROW_?CREATE_?DATETIME|LATEST_LOAD_TIMESTAMP)\z/ && r[:disposal] == "Remove" && r[:duration].to_i < 99
  ex << [n.key, "DATE_COLUMN_NOT_A_DATE", "INFO", "#{p}: #{r[:local_col]} is #{r[:datatype]}", "Any purge process must convert the key to a date"] if r[:local_col] && r[:datatype] !~ /DATE|TIME/i
end
write_csv(File.join(pdir("01"), "retention_exceptions.csv"), %w[node exception_type priority detail proposed_action], ex)
ENVS.each do |env, file|
  map = env_map(file); d = pdir("01", "sql", env); cs = build_checks(nodes, map); cur = map["CURATED_DEFAULT"]["database"]; tag = map["TAG"]
  tagsql = retention_tag_sql(ret, map)
  File.write(File.join(d, "verify_retention_tags.sql"), [sql_header("Retention tag verification: expected tag per table (from the export) against the tags actually set", env,
    ["Reads SNOWFLAKE.ACCOUNT_USAGE.TAG_REFERENCES (needs imported privileges on the SNOWFLAKE database); the view can lag by up to two hours.",
     "STATUS values: OK, TAG_MISSING, POLICY_MISMATCH, DATE_COLUMN_BLANK, DATE_COLUMN_MISMATCH, DATE_COLUMN_UNRESOLVED_IN_EXPORT."]),
    "", "-- 1. Summary by status.", "SELECT STATUS, NAME_STORED_IN_EXPORT, COUNT(*) AS TABLES FROM (\n#{tagsql}\n) GROUP BY STATUS, NAME_STORED_IN_EXPORT ORDER BY STATUS, NAME_STORED_IN_EXPORT;",
    "", "-- 2. Detail, exceptions first.", "SELECT * FROM (\n#{tagsql}\n) ORDER BY IFF(STATUS = 'OK', 1, 0), STATUS, NODE;",
    "", "-- 3. Objects in the curated database that carry the tag (includes objects that are not in the export).",
    "SELECT OBJECT_DATABASE, OBJECT_SCHEMA, OBJECT_NAME, DOMAIN, TAG_VALUE FROM SNOWFLAKE.ACCOUNT_USAGE.TAG_REFERENCES\nWHERE TAG_DATABASE = #{lit(tag["database"])} AND TAG_SCHEMA = #{lit(tag["schema"])} AND TAG_NAME = 'RETENTION_POLICY' AND OBJECT_DATABASE = #{lit(cur)} AND OBJECT_DELETED IS NULL\nORDER BY OBJECT_SCHEMA, OBJECT_NAME;",
    "", "-- 4. Real-time check of one table (no latency). Replace the object name as needed.",
    "SELECT TAG_DATABASE, TAG_SCHEMA, TAG_NAME, TAG_VALUE, LEVEL FROM TABLE(#{q(cur)}.INFORMATION_SCHEMA.TAG_REFERENCES(#{lit(phys("CURATED_DEFAULT", "DIM_ICP", map))}, 'TABLE'));"].join("\n") + "\n")
  parts = { "light" => [], "heavy" => [] }
  cs.select { |c| c.type == "RETENTION_ROWS_PAST_POLICY" }.each do |c|
    m = c.sql.match(/\ASELECT OLDEST FROM \(SELECT (.*) AS OLDEST FROM (\S+)\) WHERE OLDEST < (.*)\z/m) or abort "parse #{c.id}"
    parts[c.cost] << "SELECT #{lit(c.object)} AS NODE, #{lit(c.basis)} AS POLICY, COUNT(*) AS TOTAL_ROWS, #{m[1]} AS OLDEST_DATE, #{m[3]} AS REMOVAL_CUTOFF FROM #{m[2]}"
  end
  parts.each do |k, sel|
    File.write(File.join(d, "verify_retention_enforcement#{k == 'heavy' ? '_heavy' : ''}.sql"), [sql_header("Retention enforcement: oldest retained date per table against its removal cut-off#{k == 'heavy' ? ' (objects assumed to be high volume)' : ''}", env,
      ["Covers Remove policies shorter than 99 years on tables whose date column resolves. Zero-key rows (1900-01-01, key 0 or 19000101) are ignored.", "ROWS_PAST_POLICY means nothing has removed data older than the policy allows."]),
      "", "SELECT NODE, POLICY, TOTAL_ROWS, OLDEST_DATE, REMOVAL_CUTOFF, IFF(OLDEST_DATE < REMOVAL_CUTOFF, 'ROWS_PAST_POLICY', IFF(OLDEST_DATE IS NULL, 'NO_DATED_ROWS', 'WITHIN_POLICY')) AS STATUS FROM (",
      sel.join("\nUNION ALL\n"), ") ORDER BY STATUS, NODE;"].join("\n") + "\n")
  end
  File.write(File.join(d, "find_retention_enforcement_mechanism.sql"), [sql_header("Search for whatever acts on the RETENTION_POLICY tag (the export contains no purge logic)", env, ["SHOW TASKS lists only tasks the current role can see; use a role with broad visibility."]),
    "", "-- 1. The tag itself.", "SHOW TAGS LIKE 'RETENTION_POLICY' IN SCHEMA #{q(tag["database"])}.#{q(tag["schema"])};",
    "", "-- 2. Tasks whose definition mentions retention, purging or deletes.", "SHOW TASKS IN ACCOUNT;",
    "SELECT \"database_name\", \"schema_name\", \"name\", \"schedule\", \"state\", \"definition\" FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()))\nWHERE \"definition\" ILIKE ANY ('%RETENTION%', '%PURGE%', '%TAG_REFERENCES%', '%DELETE FROM%');",
    "", "-- 3. Stored procedures that read the tag or tag references.",
    "SELECT PROCEDURE_CATALOG, PROCEDURE_SCHEMA, PROCEDURE_NAME, PROCEDURE_LANGUAGE, CREATED, LAST_ALTERED FROM SNOWFLAKE.ACCOUNT_USAGE.PROCEDURES\nWHERE DELETED IS NULL AND (PROCEDURE_DEFINITION ILIKE '%RETENTION_POLICY%' OR PROCEDURE_DEFINITION ILIKE '%TAG_REFERENCES%')\nORDER BY PROCEDURE_CATALOG, PROCEDURE_SCHEMA, PROCEDURE_NAME;",
    "", "-- 4. Deletes actually issued against the curated database in the last 90 days, by user and role.",
    "SELECT USER_NAME, ROLE_NAME, QUERY_TYPE, COUNT(*) AS STATEMENTS, SUM(ROWS_DELETED) AS ROWS_DELETED, MIN(START_TIME) AS FIRST_SEEN, MAX(START_TIME) AS LAST_SEEN, ANY_VALUE(LEFT(QUERY_TEXT, 200)) AS SAMPLE_TEXT\nFROM SNOWFLAKE.ACCOUNT_USAGE.QUERY_HISTORY\nWHERE START_TIME >= DATEADD(DAY, -90, CURRENT_TIMESTAMP()) AND DATABASE_NAME = #{lit(cur)} AND QUERY_TYPE IN ('DELETE', 'TRUNCATE_TABLE') AND EXECUTION_STATUS = 'SUCCESS'\nGROUP BY USER_NAME, ROLE_NAME, QUERY_TYPE ORDER BY ROWS_DELETED DESC NULLS LAST;",
    "", "-- 5. Statements that read the tag value in the last 90 days (a purge job has to read it somewhere).",
    "SELECT USER_NAME, ROLE_NAME, COUNT(*) AS STATEMENTS, MAX(START_TIME) AS LAST_SEEN, ANY_VALUE(LEFT(QUERY_TEXT, 200)) AS SAMPLE_TEXT\nFROM SNOWFLAKE.ACCOUNT_USAGE.QUERY_HISTORY\nWHERE START_TIME >= DATEADD(DAY, -90, CURRENT_TIMESTAMP()) AND QUERY_TEXT ILIKE '%RETENTION_POLICY%' AND QUERY_TEXT NOT ILIKE '%SET TAG%' AND QUERY_TEXT NOT ILIKE '%WITH TAG%'\nGROUP BY USER_NAME, ROLE_NAME ORDER BY STATEMENTS DESC;"].join("\n") + "\n")
end
puts "inventory=#{inv.length} exceptions=#{ex.length}"; puts mdt(%w[Exception Priority Nodes], freq(ex.map { |e| [e[1], e[2]] }).map { |(a, b), c| [a, b, c] })
ex.select { |e| e[1] == "DATE_COLUMN_UNRESOLVED" }.each { |e| puts "#{e[0]} | #{e[3][0, 110]} | #{e[4][44, 90]}" }
