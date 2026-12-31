#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "csv"
require "time"

ENV["TZ"] = "Pacific/Auckland"
BASE = ENV.fetch("MDP_ANALYSIS_BASE", File.expand_path(__dir__))
INVENTORY = File.join(BASE, "inventory")
REPORT_PATH = File.join(BASE, "mdp-coalesce-repo-analysis.md")

summary = JSON.parse(File.read(File.join(INVENTORY, "analysis_summary.json")))
validation = JSON.parse(File.read(File.join(INVENTORY, "validation_results.json")))
nodes = CSV.read(File.join(INVENTORY, "nodes.csv"), headers: true).map { |row| row.to_h.transform_values(&:to_s) }
columns = CSV.read(File.join(INVENTORY, "columns.csv"), headers: true).map { |row| row.to_h.transform_values(&:to_s) }
jobs = CSV.read(File.join(INVENTORY, "jobs.csv"), headers: true).map { |row| row.to_h.transform_values(&:to_s) }
subgraphs = CSV.read(File.join(INVENTORY, "subgraphs.csv"), headers: true).map { |row| row.to_h.transform_values(&:to_s) }
environments = CSV.read(File.join(INVENTORY, "environments.csv"), headers: true).map { |row| row.to_h.transform_values(&:to_s) }
storage_locations = CSV.read(File.join(INVENTORY, "storage_locations.csv"), headers: true).map { |row| row.to_h.transform_values(&:to_s) }
selector_issues = CSV.read(File.join(INVENTORY, "job_selector_issues.csv"), headers: true).map { |row| row.to_h.transform_values(&:to_s) }
workflows = CSV.read(File.join(INVENTORY, "workflows.csv"), headers: true).map { |row| row.to_h.transform_values(&:to_s) }

SOURCE_REPO = "https://github.com/RahulG-works/snowkit"
SOURCE_ZIP = "https://raw.githubusercontent.com/RahulG-works/snowkit/main/mdp-coalesce-repo-main.zip"

def fmt(value)
  value.to_i.to_s.reverse.gsub(/(\d{3})(?=\d)/, '\\1,').reverse
end

def pct(part, whole)
  return "0.0%" if whole.to_i.zero?
  format("%.1f%%", part.to_f * 100 / whole)
end

def esc(value)
  value.to_s.gsub("|", "\\|").gsub(/\r?\n/, " ").strip
end

def table(headers, rows)
  lines = []
  lines << "| #{headers.map { |header| esc(header) }.join(" | ")} |"
  lines << "| #{headers.map { "---" }.join(" | ")} |"
  rows.each { |row| lines << "| #{row.map { |cell| esc(cell) }.join(" | ")} |" }
  lines.join("\n")
end

def bool_label(value)
  value == "true" ? "Yes" : "No"
end

md = []
md << "# MDP Coalesce Repository: Complete Static Analysis and Inventory"
md << ""
md << "**Analysis date:** 1 January 2027 (Pacific/Auckland)  "
md << "**Source repository:** [RahulG-works/snowkit](#{SOURCE_REPO})  "
md << "**Source artifact:** [mdp-coalesce-repo-main.zip](#{SOURCE_ZIP})  "
md << "**Scope:** Read-only static analysis of the exported Coalesce project; no source files were changed."
md << ""
md << "> **Interpretation boundary.** This is an inventory of the exported files, not proof of what is deployed, compiled, scheduled, or running in Coalesce or Snowflake. Items described as absent are absent from this export only. Runtime compilation and owner review are required before changing selectors, SQL, node types, environment mappings, or deployment workflows."
md << ""
md << "## 1. Executive summary"
md << ""
exec_rows = [
  ["Archive", "#{fmt(summary["archive"]["archive_entry_count"])} entries: #{fmt(summary["archive"]["file_count"])} files plus #{summary["archive"]["directory_count"]} directories; #{fmt(summary["archive"]["bytes"])} uncompressed bytes; ZIP integrity passed."],
  ["Project", "#{fmt(summary["project"]["node_count"])} nodes (#{fmt(summary["nodes"]["by_operation_type"]["sql"])} SQL and #{fmt(summary["nodes"]["by_operation_type"]["sourceInput"])} source-input), #{fmt(summary["nodes"]["total_columns"])} columns, #{summary["project"]["job_count"]} jobs, #{summary["project"]["subgraph_count"]} subgraphs."],
  ["Configuration", "#{summary["project"]["storage_location_count"]} declared storage locations, #{summary["project"]["environment_count"]} environments, #{summary["project"]["node_type_definition_count"]} custom node-type directories, #{summary["project"]["package_count"]} Coalesce packages, #{summary["project"]["workflow_count"]} GitHub Actions workflows."],
  ["Declared lineage", "All #{fmt(summary["lineage"]["raw_dependency_references"])} raw metadata dependency references (#{fmt(summary["lineage"]["internal_edges"])} unique directed edges) resolve to exported nodes. No self-references, duplicate node IDs, duplicate location/name pairs, external metadata dependencies, or cycles were found."],
  ["Job definitions", "#{summary["jobs"]["selector_issue_count"]} literal selectors across seven jobs have no exact exported-node match; one job has a trailing OR. These require Coalesce selector-semantic validation."],
  ["Subgraphs", "#{summary["subgraphs"]["unknown_step_count"]} unresolved steps across 26 subgraphs; two empty subgraphs; #{fmt(summary["subgraphs"]["nodes_not_covered"])} nodes are outside every subgraph."],
  ["SQL text cross-check", "#{summary["sql_text_reference_audit"]["unresolved_ref_target_count"]} ref() targets are absent from the exported node index in #{summary["sql_text_reference_audit"]["unresolved_ref_occurrence_count"]} occurrences. Three are in preSQL and deserve priority compilation checks; ten are in DP_009 custom SQL."],
  ["Testing", "Only 49 SQL nodes have any applied node- or column-level test. Of #{summary["nodes"]["nodes_with_tests_enabled"]} nodes with testing enabled, 712 have no applied tests."],
  ["Governance", "#{fmt(summary["nodes"]["data_classification"]["(missing)"])} nodes lack classification and data-domain metadata; #{summary["nodes"]["missing_description"]} nodes lack descriptions; #{fmt(summary["nodes"]["total_columns"] - summary["nodes"]["columns_with_descriptions"])} columns lack descriptions."],
  ["Configuration risks", "Three nodes use disabled node-type definitions. 260 Dynamic Table Work nodes contain dev_wh_xs; 109 Copy Into nodes and one Persistent Stage contain the example external URI placeholder."],
  ["CI/CD", "Deployment uses COA 7.52.1 while plan, job-impact, and development-standards workflows use 7.39.0. Deployment path filters omit macros, environments, locations.yml, and data.yml."],
  ["Validation result", "#{validation["passed_count"]}/#{validation["check_count"]} reproducibility checks passed, including CSV logical row counts, source-file hashes, dependency resolution, and ZIP integrity."]
]
md << table(["Area", "Confirmed static result"], exec_rows)
md << ""
md << "### Highest-priority actions"
md << ""
priority_rows = [
  ["P1", "Compile with the deployment COA version (7.52.1), starting with the three smartmeter preSQL references and DP_009 custom SQL.", "A Coalesce plan is the decisive check for whether these names resolve at runtime; static absence alone is not a deployment failure."],
  ["P1", "Review the 13 unmatched job selectors and the trailing OR in Process to FIXED_ASSET.", "An unmatched include can omit intended work; an unmatched exclude can leave nodes in scope. Similar valid names suggest stale or mistyped selectors."],
  ["P1", "Review 98 unresolved subgraph steps before relying on subgraph-based job coverage.", "Subgraph names resolve, but stale member UUIDs can make the documented and executed scope differ."],
  ["P2", "Resolve three disabled-node-type usages and review warehouse, URI, environment-isolation, and CI version/path configuration.", "These affect deployability, environment portability, cost control, and whether changes trigger deployment."],
  ["P2/P3", "Remediate test, classification, ownership, retention, and documentation gaps in prioritized waves.", "The exported metadata shows low test application and incomplete governance, but business criticality should determine remediation order."]
]
md << table(["Priority", "Action", "Reasoning"], priority_rows)
md << ""
md << "No selector, SQL, or configuration change is recommended without an owner-reviewed diff. No repository files were modified during this analysis."
md << ""

md << "## 2. Scope, source identity, and method"
md << ""
source_rows = [
  ["Repository", SOURCE_REPO],
  ["Archive URL", SOURCE_ZIP],
  ["SHA-256", summary["archive"]["zip_sha256"]],
  ["Compressed size", "#{fmt(summary["archive"]["zip_bytes"])} bytes"],
  ["Uncompressed size", "#{fmt(summary["archive"]["bytes"])} bytes"],
  ["Archive entries", "#{fmt(summary["archive"]["archive_entry_count"])} = #{fmt(summary["archive"]["file_count"])} files + #{summary["archive"]["directory_count"]} directory entries"],
  ["Coalesce project ID", summary["project"]["id"]],
  ["Coalesce export file version", summary["project"]["file_version"]],
  ["Default storage mapping", summary["project"]["default_storage_mapping"]],
  ["CODEOWNERS", summary["project"]["codeowners"].join("; ")],
  ["README", "#{summary["project"]["readme_bytes"]} bytes"],
  ["Git metadata", "No .git directory is present, so commits, branches, authors, history, and deployed revisions cannot be assessed."]
]
md << table(["Attribute", "Value"], source_rows)
md << ""
md << "### Method"
md << ""
md << "1. Tested the ZIP, counted actual archive entries, extracted it without modifying the source, and calculated SHA-256 for the archive and every extracted file."
md << "2. Parsed YAML, JSON-compatible structures, CSV, and Jinja/text files with Ruby. JSON/YAML values were used for structural checks; regular expressions were used only for supplemental SQL-macro discovery."
md << "3. Built node identity indexes on UUID and on location/name. Resolved `dependencies`, source mappings, subgraph UUID steps, job selectors, and environment location mappings against those indexes."
md << "4. Constructed directed upstream-to-downstream edges from resolved metadata dependencies. Computed weak components, cycles, roots, leaves, isolated nodes, fan-in/fan-out, and maximum topological level."
md << "5. Scanned SQL-bearing strings for `ref()` and `ref_no_link()` and separately inventoried structured `noLinkRefs`. These supplemental checks do not replace Coalesce's parser or compiler."
md << "6. Reviewed tests, classifications, domains, retention, masking/row-access metadata, warehouses, external URIs, node-type disabled flags, packages, environments, and GitHub Actions."
md << "7. Re-read every CSV with Ruby's CSV parser for logical row counts; embedded newlines in descriptions make line counts unreliable. Validation results are in `inventory/validation_results.json`."
md << ""
md << "### Evidence conventions"
md << ""
md << "Evidence paths below are relative to the evidence bundle. `nodes.csv` is the main node inventory; `columns.csv` is the column-level inventory; `analysis_summary.json` contains aggregate metrics; `quality_review.csv` lists node-level review reasons. A zero count is a confirmed zero only within the named static check."
md << ""

md << "## 3. Repository and project inventory"
md << ""
file_area_descriptions = {
  "(root)" => "Project configuration, locations, README, .gitignore, and agent guidance",
  ".github" => "Workflows, composite actions, scripts, CODEOWNERS, and configuration base",
  ".snowflake" => "One proposed Cortex plan document",
  "environments" => "Five environment mapping definitions",
  "jobs" => "Coalesce job definitions",
  "macros" => "One macro file containing nine macros",
  "nodeTypes" => "15 custom node-type directories: 15 definition.yml files and 30 templates",
  "nodes" => "One YAML file per exported node",
  "packages" => "Four Coalesce package configurations",
  "subgraphs" => "Coalesce subgraph definitions"
}
file_area_rows = summary["archive"]["file_count_by_top_level"].map do |area, count|
  [area, fmt(count), file_area_descriptions[area]]
end
md << table(["Top-level area", "Files", "Contents"], file_area_rows)
md << ""
extension_rows = summary["archive"]["file_count_by_extension"].map { |extension, count| [extension, fmt(count)] }
md << table(["Extension", "Files"], extension_rows)
md << ""
md << "Evidence: `inventory/files.csv` contains every file's relative path, top-level area, extension, byte size, and SHA-256."
md << ""

md << "### Nodes and materialization"
md << ""
operation_rows = summary["nodes"]["by_operation_type"].map { |kind, count| [kind, fmt(count), pct(count, summary["project"]["node_count"])] }
md << table(["Operation type", "Nodes", "Share"], operation_rows)
md << ""
materialization_rows = summary["nodes"]["by_materialization"].map { |kind, count| [kind, fmt(count)] }
md << table(["Materialization", "Nodes"], materialization_rows)
md << ""
md << "`table` here is the configured materialization setting. Three of the 1,106 use the View node type, whose create SQL only builds views: `CURATED_DEFAULT.DIM_HOUR_OF_DAY`, `ENRICHED_DEFAULT.ENRICHED_HVSPEC_CURRENT_ASSET` and `TRANSFORM_DEFAULT.STAGE_EIEP3_DETAIL_DATA_QUALITY_SUMMARY`. By object actually built, the export has 1,103 ordinary tables and 636 views."
md << ""

layer_for = lambda do |location|
  case location
  when /\ARAW_/ then "Raw/source"
  when /\AENRICHED_/ then "Enriched"
  when /\ATRANSFORM_/ then "Transform"
  when /\ACURATED_/ then "Curated"
  when /\ADP_/ then "Data products"
  when /\ALEGACY_/ then "Legacy"
  else "Other"
  end
end
layer_counts = nodes.group_by { |node| layer_for.call(node["location"]) }.transform_values(&:length)
layer_order = ["Raw/source", "Enriched", "Transform", "Curated", "Data products", "Legacy", "Other"]
layer_rows = layer_order.select { |layer| layer_counts.key?(layer) }.map { |layer| [layer, fmt(layer_counts[layer]), pct(layer_counts[layer], nodes.length)] }
md << table(["Location-derived layer", "Nodes", "Share"], layer_rows)
md << ""
md << "Layer labels above are analytical groupings of location prefixes, not a claimed Coalesce deployment-layer setting."
md << ""

md << "### Node types"
md << ""
node_type_rows = summary["nodes"]["by_node_type"].map { |name, count| [name, fmt(count)] }
md << table(["Node type", "Nodes"], node_type_rows)
md << ""
custom_type_rows = summary["node_types"].map do |row|
  [row["id"], row["name"], row["disabled"] ? "Yes" : "No", row["template_count"], row["path"]]
end
md << table(["Definition ID", "Name", "Definition disabled", "Templates", "Path"], custom_type_rows)
md << ""
md << "Evidence: `inventory/nodes.csv`, `inventory/node_types.csv`, and `inventory/packages.csv`."
md << ""

md << "### Storage locations"
md << ""
location_rows = summary["nodes"]["by_location"].first(15).map { |location, count| [location, fmt(count)] }
md << table(["Location", "Nodes"], location_rows)
md << ""
unused_locations = storage_locations.select { |row| row["node_count"].to_i.zero? }.map { |row| row["location"] }
md << "**Declared locations with zero exported nodes (#{unused_locations.length}):** #{unused_locations.join(", ")}."
md << ""
md << "The complete 53-location by five-environment mapping matrix is in `inventory/storage_locations.csv`; full node counts by location are in `analysis_summary.json`."
md << ""

md << "### Other project objects"
md << ""
macro_rows = summary["project"]["macro_names"].map { |name| [name, "macros/macro-1.yml"] }
md << table(["Macro", "File"], macro_rows)
md << ""
md << "Source-input nodes contain logical node/location metadata in this export, not physical source database/table connection details. Consequently, the 393 source inputs can be inventoried as Coalesce nodes, but their source connections and Snowflake physical objects cannot be validated from these files alone."
md << ""

md << "## 4. Dependency and lineage analysis"
md << ""
lineage = summary["lineage"]
lineage_rows = [
  ["Source-mapping entries", fmt(lineage["source_mapping_entries"])],
  ["Raw metadata dependency references", "#{fmt(lineage["raw_dependency_references"])} (#{fmt(lineage["repeated_dependency_references"])} repeated across multi-mapping nodes)"],
  ["Unique directed edges", fmt(lineage["dependency_references"])],
  ["Resolved internal edges", fmt(lineage["internal_edges"])],
  ["External/unmodeled metadata dependencies", fmt(lineage["external_or_unmodeled_unique_references"])],
  ["Location mismatches", fmt(lineage["same_name_elsewhere_count"])],
  ["Self-references", fmt(lineage["self_reference_count"])],
  ["Duplicate node IDs / location-name pairs", "0 / 0"],
  ["Cycles", fmt(lineage["cycle_node_count"])],
  ["Maximum topological level", fmt(lineage["max_topological_level"])],
  ["Weakly connected components", fmt(lineage["weak_component_count"])],
  ["Largest weak component", "#{fmt(lineage["largest_components"].first["size"])} nodes"],
  ["Root nodes without internal upstream", fmt(lineage["root_nodes_without_internal_upstream"])],
  ["Leaf nodes without internal downstream", fmt(lineage["leaf_nodes_without_internal_downstream"])],
  ["Isolated nodes", "#{lineage["isolated_nodes"].length} total: 9 SQL and 11 source-input"]
]
md << table(["Check", "Result"], lineage_rows)
md << ""
md << "All 393 source inputs are roots; the other 131 roots are SQL nodes. Zero external metadata dependencies does not mean the project has no external sources: source-input nodes and no-link/external references represent those boundaries."
md << ""

fan_out_rows = lineage["top_fan_out"].first(10).map { |row| [row["node"], fmt(row["downstream_count"])] }
md << "### Highest fan-out: change-impact priorities"
md << ""
md << table(["Node", "Direct downstream nodes"], fan_out_rows)
md << ""
fan_in_rows = lineage["top_fan_in"].first(10).map { |row| [row["node"], fmt(row["upstream_count"])] }
md << "### Highest fan-in: integration-complexity priorities"
md << ""
md << table(["Node", "Direct upstream nodes"], fan_in_rows)
md << ""
md << "Fan-in and fan-out are direct metadata edges, not transitive impact counts. `CURATED_DEFAULT.DIM_DATE` has the largest direct fan-out (70), so changes to its keys or grain warrant broad regression testing."
md << ""

isolated = nodes.select { |node| lineage["isolated_nodes"].include?("#{node["location"]}.#{node["name"]}") }
isolated_rows = isolated.sort_by { |node| [node["operation_type"], node["location"], node["name"]] }.map do |node|
  [node["operation_type"], "#{node["location"]}.#{node["name"]}", node["node_type"]]
end
md << "### Isolated nodes"
md << ""
md << table(["Operation", "Node", "Type"], isolated_rows)
md << ""
md << "Isolation can be legitimate for source registrations or independently loaded objects; it is a review flag, not an error. Evidence: `inventory/dependencies.csv` and `inventory/nodes.csv`."
md << ""

md << "## 5. Supplemental SQL-reference audit"
md << ""
md << "This check found strings that the declared metadata dependency graph does not represent. The two populations below are intentionally not described as broken references."
md << ""
audit = summary["sql_text_reference_audit"]
audit_rows = [
  ["All SQL-text ref()/ref_no_link() macro occurrences", fmt(audit["macro_reference_occurrences"])],
  ["Distinct macro target/kind rows", fmt(audit["distinct_macro_targets"])],
  ["ref() targets absent from export", "#{audit["unresolved_ref_target_count"]} targets / #{audit["unresolved_ref_occurrence_count"]} occurrences"],
  ["ref_no_link() targets absent from export", fmt(audit["unresolved_ref_no_link_targets"].length)],
  ["Structured noLinkRefs entries", fmt(audit["structured_no_link_reference_count"])],
  ["Structured noLinkRefs unique targets", fmt(audit["structured_no_link_unique_target_count"])],
  ["Structured noLinkRefs unique consumer/target pairs", fmt(audit["structured_no_link_unique_consumer_target_pairs"])],
  ["Structured targets not modeled in export", "#{audit["structured_no_link_not_modeled_target_count"]} unique targets / #{audit["structured_no_link_not_modeled_consumer_target_pair_count"]} consumer-target pairs"]
]
md << table(["Audit measure", "Result"], audit_rows)
md << ""

ref_rows = audit["unresolved_ref_targets"].map do |row|
  context = row["contexts"].include?("preSQL") ? "preSQL" : "Custom SQL"
  interpretation = context == "preSQL" ? "Higher-priority compile check; no similarly named exported target" : "May intentionally name a physical/legacy object; validate with DP_009 owner"
  [context, "#{row["target_location"]}.#{row["target_name"]}", row["consumers"], row["occurrence_count"], interpretation]
end
md << "### ref() targets absent from the exported node index"
md << ""
md << table(["Context", "Target", "Consumer node", "Occurrences", "Assessment"], ref_rows)
md << ""
md << "The ten DP_009 targets account for 11 occurrences, including two references to `POWAPLANNER_COST_SECOND_WORKING_DAY`; the three smartmeter preSQL targets account for three occurrences. Evidence: `inventory/sql_text_references.csv`."
md << ""

no_link_rows = audit["structured_no_link_not_modeled_targets"].map do |row|
  ["#{row["target_location"]}.#{row["target_name"]}", row["consumers"]]
end
md << "### Structured noLinkRefs targets not modeled in the export"
md << ""
md << table(["Target", "Consumer node(s)"], no_link_rows)
md << ""
md << "`noLinkRefs` are excluded from lineage by design and may intentionally reference stages, functions, external objects, or legacy objects. For example, the target names include functions and BI/RAW objects. Do not convert these to lineage edges without confirming Coalesce semantics. Evidence: `inventory/no_link_references.csv` and `inventory/no_link_targets.csv`."
md << ""

md << "## 6. Jobs and subgraphs"
md << ""
job_rows = [
  ["Jobs", summary["project"]["job_count"]],
  ["Jobs referencing subgraphs", summary["jobs"]["with_subgraph_references"]],
  ["Jobs with exclusion selectors", summary["jobs"]["with_exclude_selector"]],
  ["Jobs with wildcards in include selectors", summary["jobs"]["with_wildcards"]],
  ["Missing subgraph-name references", summary["jobs"]["missing_subgraph_references"].length],
  ["Unbalanced selector braces", summary["jobs"]["with_unbalanced_braces"].length],
  ["Unmatched literal selectors", "#{summary["jobs"]["selector_issue_count"]} across seven jobs"],
  ["Trailing boolean operator", summary["jobs"]["with_possible_trailing_boolean_operator"].join(", ")]
]
md << table(["Check", "Result"], job_rows)
md << ""

selector_rows = selector_issues.map do |row|
  [row["job_id"], row["job_name"], row["selector_kind"], "#{row["location"]}.#{row["name"]}"]
end
md << "### Unmatched literal job selectors"
md << ""
md << table(["Job ID", "Job", "Include/exclude", "Absent target"], selector_rows)
md << ""
md << "Ten are include selectors across six jobs and three are exclude selectors across two jobs. `BI_CORE` and `BI_SMARTMETER` have zero exported nodes. Several near-name candidates exist, including singular `ENRICHED_*_STANDARD`, `TRANSFORM_ELECTRICITY_NETWORK_SECTION_PATH_030`, `CURATED_SMARTMETER.FACT_LOOSE_NEUTRAL_DETECTION`, and `CURATED_DEFAULT.DIM_DATE`. These are owner-review candidates, not automatic replacements."
md << ""
md << "`Process to FIXED_ASSET` includes a terminal `OR`. Separately, `Process HSE Worked Hours` (ID 90) uses comma-separated `{ location: \"...\", name: \"...\" }` syntax on seven of its eight exclude clauses and duplicates `CURATED_SAFETY.DIM_RESPONSE_DATE` (all referenced nodes exist in the export). The analyzer found balanced braces overall; a Coalesce parse is still required to determine the runtime effect. Evidence: `inventory/jobs.csv` and `inventory/job_selector_issues.csv`."
md << ""
md << "**Coverage warning.** Literal/wildcard expansion matches #{fmt(summary["jobs"]["estimated_unique_nodes_covered"])} unique node IDs. This is not runtime scheduled coverage because Coalesce `+` operators and full selector semantics were not emulated. It is therefore invalid to call the remaining #{fmt(summary["jobs"]["estimated_nodes_not_covered"])} nodes unscheduled."
md << ""

total_subgraph_steps = subgraphs.sum { |row| row["step_count"].to_i }
unique_subgraph_steps = subgraphs.sum { |row| row["unique_step_count"].to_i }
resolved_subgraph_memberships = subgraphs.sum { |row| row["resolved_node_count"].to_i }
subgraph_rows = [
  ["Total / unique step entries", "#{fmt(total_subgraph_steps)} / #{fmt(unique_subgraph_steps)}"],
  ["Resolved memberships", fmt(resolved_subgraph_memberships)],
  ["Unique nodes covered", fmt(summary["subgraphs"]["unique_nodes_covered"])],
  ["Nodes outside every subgraph", "#{fmt(summary["subgraphs"]["nodes_not_covered"])}: 273 SQL and 144 source-input"],
  ["Unresolved steps", "#{summary["subgraphs"]["unknown_step_count"]}: 97 UUIDs absent from the node export plus one literal 'empty'"],
  ["Subgraphs with unresolved steps", subgraphs.count { |row| row["unknown_step_count"].to_i.positive? }],
  ["Nodes in multiple subgraphs", fmt(summary["subgraphs"]["duplicate_memberships"])],
  ["Empty subgraphs", summary["subgraphs"]["empty"].join("; ")]
]
md << "### Subgraph integrity and coverage"
md << ""
md << table(["Check", "Result"], subgraph_rows)
md << ""
md << "The two empty subgraphs are not referenced by a job. The largest uncovered concentrations are 212 nodes in `ENRICHED_DEFAULT` and 142 in `RAW_SAP`."
md << ""

unknown_subgraph_rows = subgraphs.select { |row| row["unknown_step_count"].to_i.positive? }
  .sort_by { |row| [-row["unknown_step_count"].to_i, row["name"]] }
  .first(8)
  .map { |row| [row["name"], fmt(row["resolved_node_count"]), row["unknown_step_count"]] }
md << table(["Subgraph (highest unresolved counts)", "Resolved nodes", "Unresolved steps"], unknown_subgraph_rows)
md << ""
md << "Other notable unresolved counts include 12 each in `daa-1679-pi-to-mdp-zonesub-load` and `daa-1679-pi-to-mdp-feeder-load`. Evidence: `inventory/subgraphs.csv`."
md << ""

md << "## 7. Data governance, testing, and quality"
md << ""
governance_rows = [
  ["Missing node description", "#{summary["nodes"]["missing_description"]}", "125 SQL; 358 source-input"],
  ["Missing column description", "#{fmt(summary["nodes"]["total_columns"] - summary["nodes"]["columns_with_descriptions"])} columns", "Affects #{nodes.count { |node| node["column_count"].to_i.positive? && node["columns_with_descriptions"].to_i < node["column_count"].to_i }} nodes: 441 SQL and 379 source-input"],
  ["Columns without source references", "#{fmt(summary["nodes"]["total_columns"] - summary["nodes"]["columns_with_source_refs"])} columns", "Incomplete coverage on #{nodes.count { |node| node["column_count"].to_i.positive? && node["columns_with_source_refs"].to_i < node["column_count"].to_i }} nodes: 225 SQL and all 393 source-input"],
  ["Columns with transforms", fmt(summary["nodes"]["columns_with_transforms"]), "Non-whitespace transforms only (excludes one newline-only entry); transform correctness was not tested"],
  ["Business-key / surrogate-key columns", "#{fmt(summary["nodes"]["business_key_columns"])} / #{fmt(summary["nodes"]["surrogate_key_columns"])}", "Declared key metadata"],
  ["Missing classification", "#{fmt(summary["nodes"]["data_classification"]["(missing)"])} nodes", "647 SQL; all 393 source-input"],
  ["Missing data domain", "#{fmt(summary["nodes"]["data_domain"]["(missing)"])} nodes", "647 SQL; all 393 source-input"],
  ["No subgraph membership", fmt(summary["subgraphs"]["nodes_not_covered"]), "Organizational/documentation gap; not necessarily an execution gap"],
  ["Uses disabled node type", summary["nodes"]["using_disabled_node_types"].length, "Three nodes; details below"]
]
md << table(["Measure", "Count", "Breakdown / interpretation"], governance_rows)
md << ""

classification_rows = summary["nodes"]["data_classification"].map { |name, count| [name, fmt(count)] }
md << "### Classification values"
md << ""
md << table(["Classification", "Nodes"], classification_rows)
md << ""
md << "Of the #{fmt(summary["nodes"]["data_classification"]["Internal Use Only"])} `Internal Use Only` nodes, #{fmt(summary["nodes"]["data_classification_raw_quoted_nodes"])} store literal embedded quotes (`\"Internal Use Only\"`) in raw YAML and were normalized here."
md << ""
domain_rows = summary["nodes"]["data_domain"].map { |name, count| [name, fmt(count)] }
md << "### Data domains"
md << ""
md << table(["Domain", "Nodes"], domain_rows)
md << ""

md << "### Test application"
md << ""
test_rows = [
  ["Tests enabled", "#{fmt(summary["nodes"]["nodes_with_tests_enabled"])} SQL nodes", "#{pct(summary["nodes"]["nodes_with_tests_enabled"], summary["nodes"]["by_operation_type"]["sql"])} of SQL nodes"],
  ["Any applied node or column test", "49 SQL nodes", "#{pct(49, summary["nodes"]["by_operation_type"]["sql"])} of SQL nodes"],
  ["Node-level tests", "#{summary["nodes"]["nodes_with_applied_node_tests"]} nodes / 59 definitions", "Declared tests"],
  ["Column-level tests", "#{summary["nodes"]["nodes_with_column_tests"]} nodes / #{fmt(summary["nodes"]["columns_with_tests"])} active tested columns (#{fmt(summary["nodes"]["active_column_test_assertions"])} active assertions)", "Active (true) tests only; #{fmt(summary["nodes"]["columns_with_false_only_tests"])} additional columns carry false-only flags"],
  ["Testing enabled but no applied tests", "712 SQL nodes", "#{pct(712, summary["nodes"]["nodes_with_tests_enabled"])} of test-enabled nodes"]
]
md << table(["Measure", "Count", "Interpretation"], test_rows)
md << ""
md << "The 49 unique nodes are 33 with node-level tests plus 18 with active column-level tests, less two nodes in both groups. Across those 18 nodes, #{fmt(summary["nodes"]["columns_with_nonempty_test_hashes"])} columns contain a non-empty `appliedColumnTests` hash, but #{fmt(summary["nodes"]["columns_with_false_only_tests"])} contain only `false` flags (`hasNull: false` or `isDistinct: false`); only #{fmt(summary["nodes"]["columns_with_tests"])} columns have enabled (`true`) tests (14 `hasNull: true` and 14 `isDistinct: true`). Test presence is not evidence that tests passed or run in deployment."
md << ""

md << "### Security and retention metadata"
md << ""
security_rows = [
  ["Nodes with columnTaggingTabular structure", fmt(summary["nodes"]["nodes_with_column_tags"]), "Structure alone does not prove a policy is applied"],
  ["Column-tag item entries", fmt(summary["nodes"]["column_tag_items"]), "Includes entries without a resolved column reference"],
  ["Nodes with actual masking-policy tags", fmt(summary["nodes"]["nodes_with_masking_policy_tags"]), "#{summary["nodes"]["masking_policy_tag_items"]} policy-tag items"],
  ["Tagged-column references", fmt(summary["nodes"]["column_tag_references"]), "Only #{summary["nodes"]["column_tag_named_references"]} include a column name; the remainder use column/step counters"],
  ["Masking enabled", fmt(summary["nodes"]["masking_enabled_nodes"]), "Static flag"],
  ["Row-access policy enforcement", fmt(summary["nodes"]["row_access_enabled_nodes"]), "Static flag"],
  ["Retention policy present", fmt(summary["nodes"]["retention_policy_nodes"]), "Static policy labels"]
]
md << table(["Measure", "Count", "Note"], security_rows)
md << ""
policy_rows = summary["nodes"]["column_tag_types"].map { |name, count| [name, fmt(count)] }
md << table(["Masking policy tag", "Items"], policy_rows)
md << ""

retention = summary["nodes"]["retention_policies"]
retention_rows = [
  ["Duration of at least 100 years", "283", "Includes finite and indefinite labels"],
  ["Duration of at least 999 years", "185", "Includes 999, 9999, and 6666-year labels"],
  ["Indefinitely", "60", "All five policies containing 'Indefinitely'"],
  ["Zero duration", "5", "All are 'Retain 0 Indefinitely'"],
  ["Remove 9999 Years", retention["Remove 9999 Years"], "Review possible placeholder/normalization issue"],
  ["Remove 6666 Years", retention["Remove 6666 Years"], "Review possible placeholder/normalization issue"],
  ["Retain 666 Years", retention["Retain 666 Years"], "Review possible placeholder/normalization issue"]
]
md << "### Retention review"
md << ""
md << table(["Policy pattern", "Nodes", "Assessment"], retention_rows)
md << ""
md << "The full distribution is in `analysis_summary.json`; these values require business/policy validation rather than automatic normalization."
md << ""

md << "### Configuration and data-type review flags"
md << ""
warehouse_counts = nodes.group_by { |node| node["warehouse"] }.transform_values(&:length)
config_rows = [
  ["dev_wh_xs", "#{warehouse_counts["dev_wh_xs"]} nodes", "260 Dynamic Table Work; 50 Persistent Stage; 32 View", "Prioritize the 260 dynamic tables for environment/cost review; other node types may contain vestigial settings."],
  ["EGF_BI_DEV_DW", "#{warehouse_counts["EGF_BI_DEV_DW"]} View nodes", "All 16 in ENRICHED_SIEBEL", "Verify whether this is vestigial view configuration or an intentional environment reference."],
  ["{targetDynamicTableWarehouse}", "#{warehouse_counts["{targetDynamicTableWarehouse}"]} Dynamic Table Work nodes", "Single-brace parameter", "Check syntax/consistency in Coalesce."],
  ["{{ parameters.targetDynamicTableWarehouse }}", "#{warehouse_counts["{{ parameters.targetDynamicTableWarehouse }}"]} View nodes", "Parameter expression", "Verify intended parameter resolution."],
  ["{{ parameters.searchServiceWarehouse }}", "#{warehouse_counts["{{ parameters.searchServiceWarehouse }}"]} Cortex node", "Parameter expression", "Verify intended parameter resolution."],
  ["Example external URI placeholder", "#{nodes.count { |node| node["external_uri"] == "Enter external URI-Ex:s3://snowflake-docs" }} nodes", "109 Copy Into; one Persistent Stage", "Check stage/load configuration before calling these broken."],
  ["Blank external URI", "#{nodes.count { |node| node["node_type"] == "Copy Into" && node["external_uri"].empty? }} Copy Into nodes", "Two nodes", "Confirm whether another stage mechanism supplies the source."],
  ["Copy Into formats", "111 nodes", "106 CSV; four XML; one JSON", "Inventory only; format correctness was not tested."]
]
md << table(["Configuration", "Count", "Distribution", "Assessment"], config_rows)
md << ""

blank_type_nodes = columns.select { |column| column["data_type"].empty? }.group_by { |column| "#{column["location"]}.#{column["node_name"]}" }.transform_values(&:length)
typo_column = columns.find { |column| column["data_type"] == "VARHCAR(5000)" }
data_type_rows = [
  ["Blank data type", "#{columns.count { |column| column["data_type"].empty? }} columns", blank_type_nodes.map { |node, count| "#{node} (#{count})" }.join("; ")],
  ["VARHCAR(5000)", "One column", "#{typo_column["location"]}.#{typo_column["node_name"]}.#{typo_column["column_name"]}; apparent typo requiring correction review"],
  ["TIMESTAMPNTZ", "#{columns.count { |column| column["data_type"].sub(/\(.*/, "").strip == "TIMESTAMPNTZ" }} columns", "Validate accepted alias/compilation rather than assuming failure"],
  ["DATETIME", "#{columns.count { |column| column["data_type"].sub(/\(.*/, "").strip == "DATETIME" }} columns", "Validate accepted alias/compilation rather than assuming failure"]
]
md << table(["Data-type pattern", "Count", "Evidence / assessment"], data_type_rows)
md << ""
md << "Evidence for this section: `inventory/nodes.csv`, `inventory/columns.csv`, and `inventory/quality_review.csv`. The local secret-pattern scan found no private-key blocks, AWS access-key patterns, or obvious hard-coded password/token assignments; it was not a dedicated secret scanner and is not a guarantee that no secrets exist."
md << ""

md << "## 8. Disabled node types and packages"
md << ""
disabled_nodes = nodes.select { |node| node["node_type_disabled"] == "true" }
disabled_rows = disabled_nodes.map { |node| ["#{node["location"]}.#{node["name"]}", node["sql_type"], node["node_type"]] }
md << table(["Node", "SQL type", "Disabled node type"], disabled_rows)
md << ""
md << "The base package explicitly disables types 173, 188, 194, 204, 205, and 248; type 204 is used by `RAW_DEFAULT.RAW_REGULATORY_DOCS_TEXT`. The local Transform - Date (33) and Transform - Looped Load (55) definitions are also marked disabled. Used package types `data-security-package:::455`, `external-data-package-120:::302`, and `cortex:::499` are not in their packages' disabled lists."
md << ""
package_rows = summary["packages"].map do |row|
  [row["package_id"], row["release_id"], row["configured_node_type_count"], row["disabled_node_type_ids"].empty? ? "None listed" : row["disabled_node_type_ids"]]
end
md << table(["Package", "Release ID", "Configured types", "Disabled type IDs"], package_rows)
md << ""

md << "## 9. Environments and isolation"
md << ""
environment_rows = environments.map do |row|
  [row["name"], row["id"], row["mapping_count"], row["databases"], row["missing_declared_locations"].empty? && row["undeclared_mappings"].empty? ? "Complete" : "Review"]
end
md << table(["Environment", "ID", "Mappings", "Target databases", "Declared-location coverage"], environment_rows)
md << ""
md << "Every environment maps all 53 declared locations with no missing or undeclared mappings. This confirms mapping completeness, not isolation or correctness."
md << ""

integration_shared = storage_locations.select { |row| row["EDW_INTEGRATION"].include?("EDW_TEST_RAW") }.map { |row| row["location"] }
ephemeral_shared = storage_locations.select { |row| row["EPHEMERAL_SLOT_1"].include?("EPHEMERAL_SLOT_1_EDW_TEST_RAW") }.map { |row| row["location"] }
exception_rows = [
  ["EDW_INTEGRATION", integration_shared.join(", "), "EDW_TEST_RAW"],
  ["EPHEMERAL_SLOT_1", ephemeral_shared.join(", "), "EPHEMERAL_SLOT_1_EDW_TEST_RAW"],
  ["EDW_TEST", "RAW_ADMS", storage_locations.find { |row| row["location"] == "RAW_ADMS" }["EDW_TEST"]],
  ["EDW_TEST", "RAW_SIEBEL", storage_locations.find { |row| row["location"] == "RAW_SIEBEL" }["EDW_TEST"]]
]
md << "### Cross-environment mappings to verify"
md << ""
md << table(["Environment", "Location(s)", "Mapped target"], exception_rows)
md << ""
md << "Seven integration raw locations point to test raw, and the ephemeral slot similarly references its test-raw database. `EDW_TEST.RAW_SIEBEL` also includes a date-suffixed schema. These may be intentional shared-raw-source designs, but they weaken straightforward environment isolation and deserve explicit owner confirmation."
md << ""

md << "## 10. GitHub Actions and deployment"
md << ""
workflow_rows = workflows.sort_by { |row| row["file"] }.map do |row|
  [row["file"], row["name"], row["triggers"], row["coa_version"].empty? ? "—" : row["coa_version"]]
end
md << table(["Workflow file", "Name", "Triggers", "COA version"], workflow_rows)
md << ""
md << "No cron schedules were found in `.github`, so no UTC-to-New Zealand schedule conversion is required."
md << ""
md << "### Deployment behavior"
md << ""
deployment_rows = [
  ["Branch/tag mapping", "main or v* tags → prod; preprod → preprod; test → test; other refs → integration"],
  ["Deployment trigger", "Closed pull request targeting integration, test, preprod, or main; the resolve job additionally requires merged == true"],
  ["Included paths", "jobs/**, nodes/**, nodeTypes/**, packages/**, subgraphs/**"],
  ["Omitted paths", "macros/**, environments/**, locations.yml, data.yml"],
  ["Potential consequence", "Macro-, environment-, location-, or project-config-only changes may not trigger deployment"],
  ["Version skew", "Deploy/refresh COA 7.52.1 versus plan/job-impact/development-standards COA 7.39.0"],
  ["Change-history evidence", "Deploy workflow comments include versions through 2026; comments are evidence of workflow intent, not successful runtime deployment"]
]
md << table(["Aspect", "Static finding"], deployment_rows)
md << ""
md << "Aligning plan and deploy CLI versions, or documenting why the skew is safe, would make pre-merge plans more representative of deployment. Adding omitted configuration paths requires care to avoid unintended deployments and should be reviewed with the workflow owners."
md << ""
md << "`.snowflake/cortex/plans/service-request-transform-standards.plan.md` is a proposed service-request refactor plan, not evidence that the refactor was implemented."
md << ""

md << "## 11. Prioritized remediation and validation plan"
md << ""
md << "### Phase 0: preserve and establish a runtime baseline"
md << ""
md << "1. Preserve the source ZIP and its SHA-256 (`#{summary["archive"]["zip_sha256"]}`). Do not treat the extracted directory as a Git working tree."
md << "2. In a secure, authorized non-production checkout, configure the same `COALESCE_CONFIG` used by CI and run a plan with COA 7.52.1. Do not run `coa deploy` as part of this review."
md << "3. Capture the plan/compile output by environment and map every failure to an inventory row before editing. This establishes which static flags are real runtime failures."
md << ""
md << "```bash"
md << "# Reproduce the local static inventory and validation"
md << "cd mdp-coalesce-analysis"
md << "unzip -t ./mdp-coalesce-repo-main.zip"
md << "ruby ./analyze.rb"
md << "ruby ./check_selectors.rb"
md << "ruby ./validate_inventory.rb"
md << ""
md << "# Read-only Coalesce plan; requires the CI-equivalent CLI and authorized config"
md << "cd mdp-coalesce-analysis/extracted/mdp-coalesce-repo-main"
md << "npx coa plan --config COALESCE_CONFIG --enableCache --out /tmp/mdp-coa-plan-7.52.1 --debug"
md << "```"
md << ""
md << "The bundle also contains `reproduce.sh`, which resolves paths relative to its own location."
md << ""

md << "### Phase 1: correctness and deployment gates"
md << ""
phase1_rows = [
  ["1", "Compile the three smartmeter preSQL consumers first.", "CURATED_SMARTMETER.FACTHALFHOURLYUSAGE, FACTHALFHOURLYESTIMATEDUSAGE, and FACTHALFHOURLYTRANSFORMERSUMMARY each reference an absent TRANSFORM_SMARTMETER stage.", "A successful plan and inspected preSQL order; otherwise an owner-approved SQL correction."],
  ["2", "Review DP_009 custom SQL and its ten absent targets.", "These references bypass the exported dependency metadata; compilation or physical-object checks will distinguish intentional physical names from stale SQL.", "Successful plan plus object/owner confirmation; do not blindly replace names with similarly named nodes."],
  ["3", "Review all 13 unmatched job selectors and the terminal OR.", "Include/exclude scope may differ from intent; seven jobs are affected.", "Re-run selector audit; zero unexplained exact-selector misses and valid Coalesce parse."],
  ["4", "Repair/validate 98 subgraph member steps and two empty subgraphs.", "Subgraph names resolve, but membership can silently omit intended nodes.", "All member UUIDs resolve or each exception is documented; empty subgraphs are populated or removed through review."],
  ["5", "Review three disabled-node-type usages.", "Disabled definitions can make behavior version- or upgrade-sensitive even if current deployment works.", "Each node is migrated through an approved change or has documented support for its current type."]
]
md << table(["Step", "Action", "Reason", "Exit criterion"], phase1_rows)
md << ""

md << "### Phase 2: environment, runtime, and CI/CD reliability"
md << ""
phase2_rows = [
  ["Parameterize and validate warehouses", "Review 260 dynamic tables using dev_wh_xs, 16 ENRICHED_SIEBEL views using EGF_BI_DEV_DW, and parameter-style variants.", "Prevents environment-specific compute and inconsistent deployment behavior; validate cost/performance impact before changing."],
  ["Validate external locations", "Review 110 example URI values and two blank Copy Into URIs against stage/storage-integration configuration.", "Distinguishes placeholders from unused/vestigial settings and actual load failures."],
  ["Confirm environment isolation", "Review seven integration raw mappings to test raw, ephemeral shared-raw mappings, and EDW_TEST RAW_ADMS/RAW_SIEBEL exceptions.", "Shared sources may be intentional, but write/read isolation and refresh safety must be explicit."],
  ["Align or justify COA versions", "Compare 7.39.0 plan/job-impact/development-standards behavior with 7.52.1 deployment behavior.", "Reduces the risk that pre-merge checks and deployment interpret the project differently."],
  ["Review deployment path filters", "Assess macros, environments, locations.yml, and data.yml omissions with workflow owners.", "Prevents configuration-only changes from silently missing deployment; avoid broad triggers without testing deployment intent."],
  ["Correct obvious metadata defects", "Review VARHCAR(5000), 70 blank data types, and extreme retention values.", "Small metadata defects can cause compile failures or governance misinterpretation; aliases require validation, not blanket replacement."]
]
md << table(["Action", "Scope", "Reason and validation"], phase2_rows)
md << ""

md << "### Phase 3: tests, governance, and maintainability"
md << ""
phase3_rows = [
  ["Testing", "Prioritize high-fan-out/fan-in nodes and the 712 test-enabled nodes with no tests.", "Start with DIM_DATE, DIM_ICP, DIM_SERVICE_REQUEST, and complex network-asset/financial nodes; require node/column tests in change policy."],
  ["Classification and domains", "Remediate 1,040 nodes missing each field, starting with Confidential/Personal Information candidates and internet-facing/regulatory data.", "Improves masking, retention, access review, and ownership; do not infer sensitivity solely from column names."],
  ["Descriptions and lineage documentation", "Remediate 483 node descriptions and 23,045 column descriptions; add 417 uncovered nodes to appropriate subgraphs where useful.", "Improves impact analysis and handover; subgraph membership should reflect ownership rather than inflate coverage."],
  ["Security metadata", "Reconcile 40 nodes with masking tags, 16 masking-enabled flags, and 64 row-access flags against deployed Snowflake policies.", "Exported structures show intent but do not prove effective enforcement."],
  ["Retention", "Review 185 values at least 999 years, 60 indefinite labels, and five zero-duration labels with data owners.", "Prevents accidental permanent retention or unintended deletion."],
  ["Repository documentation", "Replace the 25-byte README with architecture, ownership, local validation, environment, and deployment instructions.", "The current export contains substantial custom behavior but almost no entry-point documentation."]
]
md << table(["Workstream", "Recommended action", "Reasoning / sequencing"], phase3_rows)
md << ""

md << "### Ready-to-run Snowflake existence checks"
md << ""
md << "These read-only PROD examples check the unresolved names as tables/views. Replace the database/schema with the environment under review. They do not validate functions, stages, procedures, permissions, or SQL semantics; use the Coalesce plan for those checks."
md << ""
md << "```sql"
md << "-- DP_009 custom-SQL targets: EDW_PROD_DATA_PRODUCTS.DP_009_CAPITAL_PROJECT"
md << "SELECT e.object_name, t.table_catalog, t.table_schema, t.table_type"
md << "FROM ("
md << "  SELECT * FROM VALUES"
md << "    ('PROJECT'),"
md << "    ('CAPITAL_PROJECT_SAP_ACCRUAL'),"
md << "    ('SAP_PROJECT_TRANSACTION_ACTUAL'),"
md << "    ('SAP_PROJECT_TRANSACTION_BUDGET'),"
md << "    ('POWAPLANNER_COST_BASE'),"
md << "    ('POWAPLANNER_COST'),"
md << "    ('POWAPLANNER_COST_BASE_UNPIVOT'),"
md << "    ('POWAPLANNER_COST_SECOND_WORKING_DAY'),"
md << "    ('CAPITAL_PROJECT_STAGING'),"
md << "    ('POWAPLANNER_PROJECT_STATUS')"
md << ") AS e(object_name)"
md << "LEFT JOIN EDW_PROD_DATA_PRODUCTS.INFORMATION_SCHEMA.TABLES t"
md << "  ON t.table_schema = 'DP_009_CAPITAL_PROJECT'"
md << " AND t.table_name = e.object_name"
md << "ORDER BY e.object_name;"
md << ""
md << "-- Smartmeter preSQL targets: EDW_PROD_TRANSFORM.SMARTMETER"
md << "SELECT e.object_name, t.table_catalog, t.table_schema, t.table_type"
md << "FROM ("
md << "  SELECT * FROM VALUES"
md << "    ('STAGE_FACTHALFHOURLYUSAGE'),"
md << "    ('STAGE_FACTHALFHOURLYESTIMATEDUSAGE'),"
md << "    ('STAGE_FACTHALFHOURLYTRANSFORMERSUMMARY')"
md << ") AS e(object_name)"
md << "LEFT JOIN EDW_PROD_TRANSFORM.INFORMATION_SCHEMA.TABLES t"
md << "  ON t.table_schema = 'SMARTMETER'"
md << " AND t.table_name = e.object_name"
md << "ORDER BY e.object_name;"
md << "```"
md << ""
md << "For `BI_CORE.DIM_DATE`, the PROD mapping is `EDW_PROD_BI.CORE`; for `BI_SMARTMETER.FACT_LOOSE_NEUTRAL_DETECTION`, it is `EDW_PROD_BI.OUTDATED_SMARTMETER`. These physical checks supplement, but do not replace, Coalesce selector validation."
md << ""

md << "## 12. Limitations and unverified areas"
md << ""
limitations = [
  "No Coalesce API, compiler, deployment plan, job execution, scheduler, or run history was available. Static absence is not proof of runtime failure.",
  "No Snowflake account metadata, query history, row counts, performance data, cost data, grants, or effective masking/row-access policies were queried.",
  "No .git metadata is present. Commit history, branch divergence, authorship, deployment revisions, and whether the archive matches a particular commit cannot be established.",
  "The SQL audit is a regular-expression discovery pass, not a full Jinja renderer or SQL parser. Dynamic SQL, macro expansion, quoting, and Coalesce-specific selector semantics may resolve differently.",
  "Job expansion is a lower-fidelity estimate only. Coalesce `+` operators and complete selector semantics were not emulated; 982 literal matches must not be interpreted as scheduled coverage.",
  "Structured noLinkRefs and ref_no_link() are intentionally outside normal lineage. Their targets may be functions, stages, external objects, or physical legacy names.",
  "Source-input files do not expose physical source connection details, so source connectivity and completeness cannot be audited.",
  "Data-quality findings concern metadata completeness, not correctness of transformations, business keys, tests, or data values.",
  "The secret scan used basic local patterns only. It was not a dedicated secret scanner and does not prove the absence of credentials or sensitive data.",
  "Large retention values and data-type variants are review flags. Some type names can be valid aliases; Coalesce/Snowflake compilation is required."
]
limitations.each { |item| md << "- #{item}" }
md << ""

md << "## 13. Inventory guide and data dictionary"
md << ""
artifact_descriptions = {
  "files.csv" => ["One row per extracted file", "Path, area, extension, bytes, SHA-256"],
  "nodes.csv" => ["One row per Coalesce node", "Identity, type, materialization, behavior, tests, governance, runtime config, lineage, subgraph and estimated job coverage"],
  "columns.csv" => ["One row per node column", "Ordinal, name, type, description, nullability, keys, tests, source references, transform presence"],
  "dependencies.csv" => ["One row per unique declared metadata dependency edge", "Downstream node, upstream reference, resolution status"],
  "jobs.csv" => ["One row per job", "Selectors, subgraph references, basic syntax flags, literal-match estimate"],
  "subgraphs.csv" => ["One row per subgraph", "Step counts, resolved nodes, unresolved UUIDs"],
  "environments.csv" => ["One row per environment", "ID, mapping completeness, target databases"],
  "storage_locations.csv" => ["One row per declared location", "Five environment mappings and exported node count"],
  "node_types.csv" => ["One row per custom node-type directory", "Definition ID/name, disabled flag, template count/path"],
  "packages.csv" => ["One row per Coalesce package", "Package/release IDs, configured and disabled types"],
  "workflows.csv" => ["One row per GitHub Actions workflow", "Name, triggers, jobs, COA version"],
  "external_dependencies.csv" => ["One row per unresolved metadata dependency", "Empty: all declared metadata dependencies resolved internally"],
  "quality_review.csv" => ["One row per node with at least one review reason", "Node identity and semicolon-separated reasons"],
  "job_selector_issues.csv" => ["One row per unmatched literal job selector", "Job, include/exclude kind, location/name, selector type"],
  "sql_text_references.csv" => ["One row per distinct macro target/kind", "Status, occurrence/consumer counts, contexts, source files"],
  "no_link_references.csv" => ["One row per structured noLinkRefs entry", "Consumer, target, source file, whether target is modeled in export"],
  "no_link_targets.csv" => ["One row per unique structured noLinkRefs target", "Status, occurrence/consumer counts and consumers"]
}
artifact_rows = artifact_descriptions.map do |filename, (grain, contents)|
  [filename, grain, fmt(validation["csv_logical_row_counts"][filename]), contents]
end
md << table(["Artifact", "Grain", "Logical rows", "Contents"], artifact_rows)
md << ""
md << "Additional machine-readable outputs: `analysis_summary.json` (all aggregate metrics), `analysis_summary.pretty.json` (same readable summary), `run_summary.json` (run-level headline metrics), and `validation_results.json` (#{validation["check_count"]} checks, all passing)."
md << ""
md << "### Common fields and caveats"
md << ""
md << "- **location/name:** Coalesce logical location and node name. This pair is unique for all 2,398 exported nodes and is the stable static join key used here."
md << "- **status = internal:** The referenced location/name exists in the export. It does not prove the physical object exists or is deployable."
md << "- **status = unresolved_in_export / not_modeled_in_export:** No exact exported location/name match. This is a validation queue, not an error verdict."
md << "- **estimated_job_count / estimated_jobs:** Literal-selector estimate only, not Coalesce runtime scheduling."
md << "- **topological_level:** Longest upstream path length from a root in the static metadata graph; meaningful only because no cycles were found."
md << "- **quality reasons:** Semicolon-separated review categories, not severity scores. Use `node_type`, fan-in/out, classification, and owner knowledge to prioritize."
md << "- **CSV quoting:** Descriptions can contain newlines. Always use a CSV parser, not `wc -l`, to count records."
md << "- **Blank values:** Blank means absent/not applicable in the export; it does not distinguish why Coalesce omitted a value."
md << ""
md << "The companion `inventory/data_dictionary.md` lists every field in each CSV with its artifact-specific meaning."
md << ""

md << "## 14. Conclusion"
md << ""
md << "The export is structurally substantial and its declared metadata lineage is internally coherent: 2,398 nodes, 85,836 columns, 3,266 unique resolved dependency edges (from 3,389 raw metadata references), no cycles, and complete environment location coverage. The principal risks are not duplicate IDs or broken declared edges. They are the gaps between declared metadata and actual execution scope: unmatched job selectors, stale subgraph steps, SQL-text references outside the metadata graph, disabled node types, environment-specific configuration, and CI path/version differences."
md << ""
md << "The largest maintainability exposure is test and governance coverage: only 49 SQL nodes have applied tests, 712 test-enabled nodes have none, and 1,040 nodes lack classification/domain metadata. These should be remediated after runtime validation of the P1 items, using business criticality and lineage fan-out to sequence the work."
md << ""
md << "---"
md << "Generated from the source archive identified above. No source repository files were modified. All counts are static inventory results; runtime statements are explicitly marked as requiring Coalesce or Snowflake validation."

File.write(REPORT_PATH, md.join("\n") + "\n")
puts "Wrote #{REPORT_PATH}: #{File.size(REPORT_PATH)} bytes, #{md.length} blocks"