#!/usr/bin/env ruby
# frozen_string_literal: true

require "csv"
require "json"
require "digest"
require "time"

ENV["TZ"] = "Pacific/Auckland"
BASE = ENV.fetch("MDP_ANALYSIS_BASE", File.expand_path(__dir__))
ROOT = File.join(BASE, "extracted/mdp-coalesce-repo-main")
INVENTORY = File.join(BASE, "inventory")
ZIP_PATH = ENV.fetch("MDP_SOURCE_ZIP", File.join(BASE, "mdp-coalesce-repo-main.zip"))

summary = JSON.parse(File.read(File.join(INVENTORY, "analysis_summary.json")))
checks = []

def record(checks, name, expected, actual)
  checks << {
    "name" => name,
    "status" => expected == actual ? "PASS" : "FAIL",
    "expected" => expected,
    "actual" => actual
  }
end

expected_rows = {
  "files.csv" => summary["archive"]["file_count"],
  "nodes.csv" => summary["project"]["node_count"],
  "columns.csv" => summary["nodes"]["total_columns"],
  "dependencies.csv" => summary["lineage"]["dependency_references"],
  "jobs.csv" => summary["project"]["job_count"],
  "subgraphs.csv" => summary["project"]["subgraph_count"],
  "environments.csv" => summary["project"]["environment_count"],
  "storage_locations.csv" => summary["project"]["storage_location_count"],
  "node_types.csv" => summary["project"]["node_type_definition_count"],
  "packages.csv" => summary["project"]["package_count"],
  "workflows.csv" => summary["project"]["workflow_count"],
  "external_dependencies.csv" => summary["lineage"]["external_or_unmodeled_unique_references"],
  "quality_review.csv" => summary["nodes"]["nodes_with_quality_review_reasons"],
  "job_selector_issues.csv" => summary["jobs"]["selector_issue_count"],
  "sql_text_references.csv" => summary["sql_text_reference_audit"]["distinct_macro_targets"],
  "no_link_references.csv" => summary["sql_text_reference_audit"]["structured_no_link_reference_count"],
  "no_link_targets.csv" => summary["sql_text_reference_audit"]["structured_no_link_unique_target_count"]
}

row_counts = {}
expected_rows.each do |filename, expected|
  # CSV.read handles embedded newlines and quoted fields; wc -l is not a logical row count.
  rows = CSV.read(File.join(INVENTORY, filename), headers: true)
  row_counts[filename] = rows.length
  record(checks, "logical CSV row count: #{filename}", expected, rows.length)
end
quality_rows = CSV.read(File.join(INVENTORY, "quality_review.csv"), headers: true)
row_counts["quality_review.csv"] = quality_rows.length

nodes = CSV.read(File.join(INVENTORY, "nodes.csv"), headers: true).map { |row| row.to_h.transform_values(&:to_s) }
node_keys = nodes.map { |row| [row["location"], row["name"]] }
node_ids = nodes.map { |row| row["id"] }
record(checks, "unique node location/name pairs", nodes.length, node_keys.uniq.length)
record(checks, "unique node IDs", nodes.length, node_ids.uniq.length)
record(checks, "SQL node count", 2005, nodes.count { |row| row["operation_type"] == "sql" })
record(checks, "source-input node count", 393, nodes.count { |row| row["operation_type"] == "sourceInput" })
record(checks, "nodes using disabled node types", 3, nodes.count { |row| row["node_type_disabled"] == "true" })
record(checks, "deploy-disabled nodes", 0, nodes.count { |row| row["deploy_enabled"] == "false" })
record(checks, "masking-policy tagged-column references", 106, summary["nodes"]["column_tag_references"])
record(checks, "named masking-policy tagged-column references", 10, summary["nodes"]["column_tag_named_references"])
record(checks, "active column-level tested columns", 23, summary["nodes"]["columns_with_tests"])
record(checks, "active column-level test assertions", 28, summary["nodes"]["active_column_test_assertions"])
record(checks, "columns with non-whitespace transforms", 23847, summary["nodes"]["columns_with_transforms"])
record(checks, "raw metadata dependency references", 3389, summary["lineage"]["raw_dependency_references"])
record(checks, "unique metadata dependency edges", 3266, summary["lineage"]["internal_edges"])


node_key_set = node_keys.to_h { |key| [key, true] }
dependencies = CSV.read(File.join(INVENTORY, "dependencies.csv"), headers: true)
unresolved_dependencies = dependencies.count do |row|
  !node_key_set.key?([row["upstream_location_ref"], row["upstream_node_ref"]])
end
record(checks, "metadata dependencies resolve to exported nodes", 0, unresolved_dependencies)

selector_issues = CSV.read(File.join(INVENTORY, "job_selector_issues.csv"), headers: true)
record(checks, "unresolved literal job selectors", 13, selector_issues.length)
record(checks, "jobs with unresolved literal selectors", 7, selector_issues.map { |row| row["job_id"] }.uniq.length)

sql_refs = CSV.read(File.join(INVENTORY, "sql_text_references.csv"), headers: true)
unresolved_refs = sql_refs.select { |row| row["reference_kind"] == "ref" && row["status"] == "unresolved_in_export" }
record(checks, "unresolved SQL ref() distinct targets", 13, unresolved_refs.length)
record(checks, "unresolved SQL ref() occurrences", 14, unresolved_refs.sum { |row| row["occurrence_count"].to_i })

no_links = CSV.read(File.join(INVENTORY, "no_link_references.csv"), headers: true)
not_modeled_no_links = no_links.select { |row| row["target_status"] == "not_modeled_in_export" }
unique_not_modeled_pairs = not_modeled_no_links.map do |row|
  [row["consumer_location"], row["consumer_node"], row["target_location"], row["target_name"]]
end.uniq
record(checks, "structured noLinkRefs not modeled in export: unique targets", 14,
       not_modeled_no_links.map { |row| [row["target_location"], row["target_name"]] }.uniq.length)
record(checks, "structured noLinkRefs not modeled in export: consumer/target pairs", summary["sql_text_reference_audit"]["structured_no_link_not_modeled_consumer_target_pair_count"], unique_not_modeled_pairs.length)

file_rows = CSV.read(File.join(INVENTORY, "files.csv"), headers: true)
file_errors = []
file_rows.each do |row|
  path = File.join(ROOT, row["path"])
  unless File.file?(path)
    file_errors << "missing: #{row["path"]}"
    next
  end
  file_errors << "size: #{row["path"]}" unless File.size(path) == row["bytes"].to_i
  file_errors << "sha256: #{row["path"]}" unless Digest::SHA256.file(path).hexdigest == row["sha256"]
end
record(checks, "inventory file sizes and SHA-256 hashes", 0, file_errors.length)

record(checks, "source ZIP SHA-256", "279d4ea801b87d8b30dcc006c49277c4eb019997aea78961e92053c2a9e51797",
       Digest::SHA256.file(ZIP_PATH).hexdigest)

zip_test = `unzip -t #{ZIP_PATH} 2>&1`
record(checks, "source ZIP integrity test exit status", 0, $?.exitstatus)
zip_entries = `zipinfo -1 #{ZIP_PATH}`.lines.map(&:strip).reject(&:empty?)
record(checks, "archive entries", summary["archive"]["archive_entry_count"], zip_entries.length)
record(checks, "archive directory entries", summary["archive"]["directory_count"], zip_entries.count { |entry| entry.end_with?("/") })

result = {
  "status" => checks.all? { |check| check["status"] == "PASS" } ? "PASS" : "FAIL",
  "generated_at_nz" => Time.now.iso8601,
  "csv_logical_row_counts" => row_counts,
  "check_count" => checks.length,
  "passed_count" => checks.count { |check| check["status"] == "PASS" },
  "failed_count" => checks.count { |check| check["status"] == "FAIL" },
  "checks" => checks,
  "file_errors" => file_errors,
  "zip_integrity_tail" => zip_test.lines.last(3).map(&:strip)
}

output_path = File.join(INVENTORY, "validation_results.json")
File.write(output_path, JSON.pretty_generate(result))
puts JSON.pretty_generate(result)
exit(result["status"] == "PASS" ? 0 : 1)