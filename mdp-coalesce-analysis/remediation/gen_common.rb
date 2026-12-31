# Shared output helpers for the pack generators.
require_relative "checks"
PACKS = { "01" => "01-retention", "02" => "02-fact-grain", "03" => "03-history", "04" => "04-conformance", "05" => "05-integrity-checks", "06" => "06-dagster-migration" }
def pdir(p, *sub); d = File.join(OUT, PACKS.fetch(p), *sub); FileUtils.mkdir_p(d); d; end
def write_csv(path, header, rows); CSV.open(path, "w") { |c| c << header; rows.each { |r| c << r } }; rows.length; end
def mdt(header, rows)
  esc = lambda { |v| v.to_s.gsub("|", "\\|").gsub(/\s*\n\s*/, " ") }
  (["| " + header.join(" | ") + " |", "|" + header.map { " --- " }.join("|") + "|"] + rows.map { |r| "| " + r.map(&esc).join(" | ") + " |" }).join("\n")
end
def lit(s); "'" + s.to_s.gsub("'", "''") + "'"; end
RESULTS_DDL = "CREATE TEMPORARY TABLE IF NOT EXISTS DQ_CHECK_RESULTS (CHECK_ID VARCHAR, CHECK_TYPE VARCHAR, OBJECT_NAME VARCHAR, SEVERITY VARCHAR, FAILING_ROWS NUMBER, CHECKED_AT TIMESTAMP_LTZ);"
def sql_header(title, env, notes = [])
  (["-- #{title}", "-- Environment: #{env}. Generated from the Coalesce export (static metadata). Read-only: SELECT statements only, plus a session-scoped temporary results table where stated.",
    "-- Not executed by the generator. Run with a role that can read the listed objects; an object-not-found or invalid-identifier error is itself a finding."] + notes.map { |n| "-- #{n}" }).join("\n")
end
def harness(title, env, checks, notes = [])
  out = [sql_header(title, env, notes + ["Requires a current database and schema in which the role may create a temporary table (USE SCHEMA <db>.<schema>;)."]), "", RESULTS_DDL, ""]
  checks.each do |c|
    out << "-- #{c.id} | #{c.type} | #{c.severity} | #{c.object}\n-- Expectation: #{c.desc}. Basis: #{c.basis}."
    out << "INSERT INTO DQ_CHECK_RESULTS SELECT #{lit(c.id)}, #{lit(c.type)}, #{lit(c.object)}, #{lit(c.severity)}, COUNT(*), CURRENT_TIMESTAMP() FROM (\n#{c.sql}\n);\n"
  end
  out << "-- Failures recorded in this session so far (FAILING_ROWS = number of violating rows or groups).\nSELECT * FROM DQ_CHECK_RESULTS WHERE FAILING_ROWS > 0 ORDER BY SEVERITY, CHECK_TYPE, CHECK_ID;"
  out.join("\n") + "\n"
end
def objects_in(sql); sql.scan(/"[^"]+"\."[^"]+"\."[^"]+"/).uniq; end
