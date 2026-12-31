require "yaml"
require "json"
require "csv"
require "set"
require "digest"
require "fileutils"

BASE = ENV.fetch("MDP_ANALYSIS_BASE", File.expand_path(__dir__))
ROOT = File.join(BASE, "extracted/mdp-coalesce-repo-main")
OUT = File.join(BASE, "inventory")
ZIP_PATH = ENV.fetch("MDP_SOURCE_ZIP", File.join(BASE, "mdp-coalesce-repo-main.zip"))
FileUtils.mkdir_p(OUT)

def present?(value)
  return false if value.nil?
  return !value.strip.empty? if value.is_a?(String)
  !(value.respond_to?(:empty?) && value.empty?)
end

def clean(value)
  value.to_s.strip.sub(/\A"/, "").sub(/"\z/, "")
end

def count_by(values)
  values.each_with_object(Hash.new(0)) { |value, counts| counts[value] += 1 }
end

def write_csv(name, headers, rows)
  CSV.open(File.join(OUT, name), "w") do |csv|
    csv << headers
    rows.each { |row| csv << headers.map { |header| row[header] } }
  end
end

def test_count(value)
  case value
  when Array then value.length
  when Hash then value.count { |_, v| v == true || (v.is_a?(Hash) && !v.empty?) }
  else 0
  end
end

def walk_strings(value, path = [], &block)
  case value
  when Hash
    value.each { |key, child| walk_strings(child, path + [key], &block) }
  when Array
    value.each_with_index { |child, index| walk_strings(child, path + [index], &block) }
  when String
    yield value, path
  end
end

REF_MACRO_PATTERN = %r{\{\{[-\s]*(ref_no_link|ref)\(\s*['"]([^'"]+)['"]\s*,\s*['"]([^'"]+)['"]\s*\)}

files = Dir.glob(File.join(ROOT, "**", "*"), File::FNM_DOTMATCH).select { |path| File.file?(path) }
zip_entries = `zipinfo -1 #{ZIP_PATH}`.lines.map(&:strip).reject(&:empty?)
file_rows = files.map do |path|
  rel = path.delete_prefix("#{ROOT}/")
  {
    "path" => rel,
    "top_level" => rel.include?("/") ? rel.split("/").first : "(root)",
    "extension" => File.extname(rel).empty? ? "(none)" : File.extname(rel).downcase,
    "bytes" => File.size(path),
    "sha256" => Digest::SHA256.file(path).hexdigest
  }
end

node_type_defs = {}
node_type_rows = []
Dir.glob(File.join(ROOT, "nodeTypes", "*")).sort.each do |dir|
  next unless File.directory?(dir)
  definition_path = File.join(dir, "definition.yml")
  next unless File.exist?(definition_path)
  definition = YAML.load_file(definition_path)
  spec = definition.dig("metadata", "nodeMetadataSpec").to_s
  capitalized = spec[/^capitalized:\s*(.+?)\s*$/, 1]
  short = spec[/^short:\s*(.+?)\s*$/, 1]
  plural = spec[/^plural:\s*(.+?)\s*$/, 1]
  id = definition["id"].to_s
  node_type_defs[id] = {
    "name" => definition["name"],
    "capitalized" => capitalized,
    "short" => short,
    "plural" => plural,
    "disabled" => definition["isDisabled"] == true
  }
  templates = Dir.glob(File.join(dir, "*"))
  node_type_rows << {
    "id" => id,
    "name" => definition["name"],
    "capitalized" => capitalized,
    "short" => short,
    "plural" => plural,
    "disabled" => definition["isDisabled"] == true,
    "template_count" => templates.count { |path| File.file?(path) && File.basename(path) != "definition.yml" },
    "template_bytes" => templates.sum { |path| File.file?(path) ? File.size(path) : 0 },
    "path" => dir.delete_prefix("#{ROOT}/")
  }
end

package_rows = []
package_aliases = {}
package_disabled_types = {}
Dir.glob(File.join(ROOT, "packages", "*.yml")).sort.each do |path|
  package = YAML.load_file(path)
  alias_name = File.basename(path, ".yml")
  package_aliases[package["packageID"].to_s] = alias_name
  package_aliases[alias_name] = alias_name
  disabled = package.dig("config", "entities", "nodeTypes") || {}
  disabled.each do |type_id, config|
    package_disabled_types["#{alias_name}:::#{type_id}"] = config["isDisabled"] == true
  end
  package_rows << {
    "file" => File.basename(path),
    "name" => package["name"],
    "package_id" => package["packageID"],
    "release_id" => package["releaseID"],
    "configured_node_type_count" => disabled.size,
    "disabled_node_type_ids" => disabled.select { |_, config| config["isDisabled"] == true }.keys.join(";"),
    "default_storage_locations" => disabled.values.map { |config| config["defaultStorageLocation"] }.compact.uniq.join(";")
  }
end

node_rows = []
dependency_rows = []
column_rows = []
nodes = []
node_by_key = {}
node_by_id = {}
node_names = Hash.new { |hash, key| hash[key] = [] }
duplicate_ids = Hash.new { |hash, key| hash[key] = [] }
duplicate_keys = Hash.new { |hash, key| hash[key] = [] }
macro_ref_occurrences = []
no_link_reference_rows = []

Dir.glob(File.join(ROOT, "nodes", "*.yml")).sort.each do |path|
  data = YAML.load_file(path)
  operation = data["operation"] || {}
  config = operation["config"] || {}
  metadata = operation["metadata"] || {}
  columns = metadata["columns"] || []
  source_mapping = metadata["sourceMapping"] || []
  id = data["id"].to_s
  name = data["name"].to_s
  location = operation["locationName"].to_s
  sql_type = operation["sqlType"].to_s
  key = [location, name]
  duplicate_ids[id] << path
  duplicate_keys[key] << path
  node_by_key[key] = data
  node_by_id[id] = data
  node_names[name.downcase] << key

  if sql_type.include?(":::")
    package_alias, package_type = sql_type.split(":::", 2)
    type_name = "#{package_aliases[package_alias] || package_alias} type #{package_type}"
  elsif operation["type"] == "sourceInput"
    type_name = "Source Input"
  else
    type_name = node_type_defs.dig(sql_type, "name") || "Unmapped type #{sql_type}"
  end

  dependencies = []
  no_link_refs = []
  custom_sql = []
  source_mapping.each do |source|
    (source["dependencies"] || []).each do |dependency|
      dependencies << [dependency["locationName"].to_s, dependency["nodeName"].to_s]
    end
    (source["noLinkRefs"] || []).each do |dependency|
      no_link_location = dependency["locationName"].to_s
      no_link_name = dependency["nodeName"].to_s
      no_link_refs << [no_link_location, no_link_name]
      no_link_reference_rows << {
        "consumer_id" => id,
        "consumer_location" => location,
        "consumer_node" => name,
        "target_location" => no_link_location,
        "target_name" => no_link_name,
        "file" => File.basename(path)
      }
    end
    sql = source.dig("customSQL", "customSQL")
    custom_sql << sql if present?(sql)
  end

  tag_items = config.dig("columnTaggingTabular", "items") || []
tag_references = tag_items.count do |item|
  tagged = item["taggedColumns"]
  if tagged.is_a?(Hash)
    present?(tagged["name"]) || present?(tagged["columnCounter"])
  else
    present?(tagged)
  end
end
tag_named_references = tag_items.count do |item|
  tagged = item["taggedColumns"]
  tagged.is_a?(Hash) && present?(tagged["name"])
end
  tag_counts = Hash.new(0)
  tag_items.each do |item|
    item.each do |tag_key, tag_value|
      next if tag_key == "taggedColumns"
      tag_counts["#{tag_key}=#{tag_value}"] += 1
    end
  end

  retention_items = config.dig("dataRetentionPolicy", "items") || []
  retention = retention_items.find { |item| present?(item["retentionDuration"]) || present?(item["retentionPeriodType"]) }
  retention_summary = if retention
    [retention["retentionDisposalType"], retention["retentionDuration"], retention["retentionPeriodType"]].compact.join(" ")
  else
    ""
  end

  columns_with_tests = columns.count { |column| test_count(column["appliedColumnTests"]).positive? }
  columns_with_nonempty_test_hashes = columns.count { |column| column["appliedColumnTests"].is_a?(Hash) && !column["appliedColumnTests"].empty? }
  active_column_test_assertions = columns.sum { |column| test_count(column["appliedColumnTests"]) }
  columns_with_descriptions = columns.count { |column| present?(column["description"]) }
  columns_with_source_refs = columns.count do |column|
    (column["sourceColumnReferences"] || []).any? do |source|
      present?(source["transform"]) || (source["columnReferences"] || []).any?
    end
  end
  columns_with_transforms = columns.count do |column|
    (column["sourceColumnReferences"] || []).any? { |source| present?(source["transform"]) }
  end
  business_keys = columns.count { |column| column["isBusinessKey"] == true }
  surrogate_keys = columns.count { |column| column["isSurrogateKey"] == true }
  node_tests = test_count(metadata["appliedNodeTests"])

  record = {
    "file" => File.basename(path),
    "id" => id,
    "name" => name,
    "location" => location,
    "operation_type" => operation["type"],
    "sql_type" => sql_type,
    "node_type" => type_name,
    "node_type_disabled" => node_type_defs.dig(sql_type, "disabled") == true || package_disabled_types[sql_type] == true,
    "materialization" => operation["materializationType"],
    "deploy_enabled" => operation["deployEnabled"] != false,
    "description" => operation["description"],
    "override_sql" => operation["overrideSQL"] == true,
    "multisource" => operation["isMultisource"] == true,
    "database_override" => operation["database"],
    "schema_override" => operation["schema"],
    "version" => operation["version"],
    "column_count" => columns.length,
    "columns_with_descriptions" => columns_with_descriptions,
    "columns_with_source_refs" => columns_with_source_refs,
    "columns_with_transforms" => columns_with_transforms,
    "business_key_columns" => business_keys,
    "surrogate_key_columns" => surrogate_keys,
    "columns_with_tests" => columns_with_tests,
    "columns_with_nonempty_test_hashes" => columns_with_nonempty_test_hashes,
    "active_column_test_assertions" => active_column_test_assertions,
    "node_test_count" => node_tests,
    "enabled_column_test_ids" => (metadata["enabledColumnTestIDs"] || []).length,
    "tests_enabled" => config["testsEnabled"] == true,
    "source_mapping_count" => source_mapping.length,
    "raw_dependency_count" => dependencies.length,
    "dependency_count" => dependencies.uniq.length,
    "no_link_ref_count" => no_link_refs.uniq.length,
    "custom_sql_source_count" => custom_sql.length,
    "pre_sql_present" => present?(config["preSQL"]),
    "post_sql_present" => present?(config["postSQL"]),
    "select_distinct" => config["selectDistinct"] == true,
    "group_by_all" => config["groupByAll"] == true,
    "truncate_before" => config["truncateBefore"] == true,
    "insert_zero_key" => config["insertZeroKey"] == true,
    "insert_strategy" => config["insertStrategy"],
    "data_classification" => clean(config["dataClassification"]),
    "data_classification_raw_quoted" => config["dataClassification"].is_a?(String) && config["dataClassification"].strip.start_with?("\"") && config["dataClassification"].strip.end_with?("\""),
    "data_domain" => clean(config["dataDomain"]),
    "retention_policy" => retention_summary,
    "column_tag_items" => tag_items.length,
    "column_tag_references" => tag_references,
    "column_tag_named_references" => tag_named_references,
    "column_tag_type_counts" => tag_counts,
    "column_tags" => tag_counts.map { |tag, count| "#{tag} (#{count})" }.join("; "),
    "masking_enabled" => config["enableMasking"] == true,
    "row_access_enabled" => config["enablerowacessMasking"] == true,
    "warehouse" => config["warehouseName"],
    "refresh_mode" => config["refresh_mode"],
    "lag_specification" => config["lagSpecification"],
    "external_uri" => config["externalURI"],
    "storage_integration" => config["storageintegration"],
    "stage_name" => config["stageName"],
    "file_type" => config["fileType"],
    "source_dependencies" => dependencies.uniq.map { |dep_location, dep_name| "#{dep_location}.#{dep_name}" }.join("; "),
    "custom_sql" => custom_sql.join("\n---\n"),
    "raw" => data
  }
  node_rows << record
  nodes << record

  walk_strings(data) do |text, string_path|
    next unless text.include?("ref")

    text.scan(REF_MACRO_PATTERN) do |reference_kind, target_location, target_name|
      macro_ref_occurrences << {
        "consumer_id" => id,
        "consumer_location" => location,
        "consumer_node" => name,
        "reference_kind" => reference_kind,
        "target_location" => target_location,
        "target_name" => target_name,
        "context" => string_path.join("."),
        "file" => File.basename(path)
      }
    end
  end

  columns.each_with_index do |column, index|
    column_rows << {
      "node_id" => id,
      "node_name" => name,
      "location" => location,
      "ordinal" => index + 1,
      "column_name" => column["name"],
      "data_type" => column["dataType"],
      "description" => column["description"],
      "nullable" => column["nullable"],
      "business_key" => column["isBusinessKey"] == true,
      "surrogate_key" => column["isSurrogateKey"] == true,
      "test_count" => test_count(column["appliedColumnTests"]),
      "source_reference_count" => (column["sourceColumnReferences"] || []).sum { |source| (source["columnReferences"] || []).length },
      "has_transform" => (column["sourceColumnReferences"] || []).any? { |source| present?(source["transform"]) }
    }
  end
end

# Resolve sourceMapping dependencies into internal lineage and external/unmodeled references.
internal_edges = Set.new
external_dependencies = Hash.new { |hash, key| hash[key] = [] }
location_mismatches = []
self_references = []
dependency_rows = []
nodes.each do |node|
  downstream_key = [node["location"], node["name"]]
  node["source_dependencies"].to_s.split("; ").reject(&:empty?).each do |dependency|
    dep_location, dep_name = dependency.split(".", 2)
    upstream_key = [dep_location, dep_name]
    if node_by_key.key?(upstream_key)
      if upstream_key == downstream_key
        self_references << [upstream_key, downstream_key]
      else
        internal_edges << [upstream_key, downstream_key]
      end
      status = "internal"
      resolved = "#{dep_location}.#{dep_name}"
    else
      external_dependencies[upstream_key] << downstream_key
      same_name = node_names[dep_name.to_s.downcase] || []
      if same_name.any?
        location_mismatches << {
          "upstream" => upstream_key,
          "downstream" => downstream_key,
          "same_name_locations" => same_name.map(&:first).uniq
        }
        status = "unresolved_same_name_elsewhere"
      else
        status = "external_or_unmodeled"
      end
      resolved = ""
    end
    dependency_rows << {
      "downstream_id" => node["id"],
      "downstream_location" => node["location"],
      "downstream_node" => node["name"],
      "upstream_location_ref" => dep_location,
      "upstream_node_ref" => dep_name,
      "status" => status,
      "resolved_upstream" => resolved
    }
  end
end

upstream_by_node = Hash.new { |hash, key| hash[key] = Set.new }
downstream_by_node = Hash.new { |hash, key| hash[key] = Set.new }
internal_edges.each do |upstream, downstream|
  downstream_by_node[upstream] << downstream
  upstream_by_node[downstream] << upstream
end

# Weakly connected components and cycle check.
all_keys = node_by_key.keys
visited = Set.new
components = []
all_keys.each do |start|
  next if visited.include?(start)
  queue = [start]
  visited << start
  component = []
  until queue.empty?
    current = queue.shift
    component << current
    neighbors = (upstream_by_node[current].to_a + downstream_by_node[current].to_a).uniq
    neighbors.each do |neighbor|
      next if visited.include?(neighbor)
      visited << neighbor
      queue << neighbor
    end
  end
  components << component
end

indegree = Hash.new(0)
internal_edges.each { |_, downstream| indegree[downstream] += 1 }
queue = all_keys.select { |key| indegree[key].zero? }
topological = []
levels = Hash.new(0)
until queue.empty?
  current = queue.shift
  topological << current
  downstream_by_node[current].each do |neighbor|
    levels[neighbor] = [levels[neighbor], levels[current] + 1].max
    indegree[neighbor] -= 1
    queue << neighbor if indegree[neighbor].zero?
  end
end
cyclic_nodes = all_keys.reject { |key| topological.include?(key) }

# Subgraph membership.
subgraph_rows = []
subgraph_by_name = {}
subgraph_node_ids = Hash.new { |hash, key| hash[key] = Set.new }
unknown_subgraph_steps = []
Dir.glob(File.join(ROOT, "subgraphs", "*.yml")).sort.each do |path|
  subgraph = YAML.load_file(path)
  steps = subgraph["steps"] || []
  resolved_ids = Set.new
  unknown = []
  steps.each do |step|
    if node_by_id.key?(step.to_s)
      resolved_ids << step.to_s
    else
      same_name = node_names[step.to_s.downcase] || []
      if same_name.length == 1
        resolved_ids << node_by_key[same_name.first]["id"].to_s
      else
        unknown << step.to_s
      end
    end
  end
  name = subgraph["name"].to_s
  subgraph_by_name[name.downcase] = subgraph
  subgraph_node_ids[name.downcase] = resolved_ids
  unknown.each { |step| unknown_subgraph_steps << [name, step] }
  subgraph_rows << {
    "file" => File.basename(path),
    "id" => subgraph["id"],
    "name" => name,
    "step_count" => steps.length,
    "unique_step_count" => steps.uniq.length,
    "resolved_node_count" => resolved_ids.length,
    "unknown_step_count" => unknown.length,
    "unknown_steps" => unknown.join("; "),
    "node_ids" => resolved_ids.to_a.join(";")
  }
end
covered_by_subgraphs = subgraph_node_ids.values.each_with_object(Set.new) { |ids, all| all.merge(ids) }

# Selector parsing is intentionally conservative: exact/wildcard node references and subgraph references.
parse_selectors = lambda do |expression|
  selectors = []
  expression.to_s.scan(/\{([^{}]*)\}/).flatten.each do |body|
    subgraph_name = body[/\bsubgraph\s*:\s*["']?([^\}"']+?)["']?\s*(?=\+|$)/i, 1]
    # More reliable extraction for the simple key/value expressions used by this export.
    if body =~ /\bsubgraph\s*:/i
      raw = body.sub(/.*?\bsubgraph\s*:\s*/i, "").strip
      subgraph_name = raw.sub(/\s*\+\s*\z/, "").sub(/\A["']/, "").sub(/["']\z/, "").strip
      selectors << { "type" => "subgraph", "name" => subgraph_name }
    else
      location = body[/\blocation\s*:\s*["']?([^\s},"']+)/i, 1]
      name = body[/\bname\s*:\s*["']?([^\s},"']+)/i, 1]
      if name
        selectors << { "type" => "node", "location" => location, "name" => name }
      else
        bare = body.strip.sub(/\A\+/, "").sub(/\+\z/, "").strip.sub(/\A["']/, "").sub(/["']\z/, "")
        selectors << { "type" => "bare", "name" => bare } unless bare.empty?
      end
    end
  end
  selectors
end

selector_nodes = lambda do |selector|
  pattern = Regexp.new("\\A#{Regexp.escape(selector["name"].to_s).gsub('\*', '.*')}\\z", Regexp::IGNORECASE)
  nodes.select do |node|
    name_match = node["name"].match?(pattern)
    location_match = !selector["location"] || node["location"].casecmp?(selector["location"])
    name_match && location_match
  end
end

job_rows = []
job_selector_issues = []
job_node_coverage = Hash.new { |hash, key| hash[key] = Set.new }
missing_subgraph_refs = []
Dir.glob(File.join(ROOT, "jobs", "*.yml")).sort.each do |path|
  job = YAML.load_file(path)
  include_selectors = parse_selectors.call(job["includeSelector"])
  exclude_selectors = parse_selectors.call(job["excludeSelector"])
  subgraph_refs = include_selectors.select { |selector| selector["type"] == "subgraph" }
  missing_subgraph_refs.concat(
    subgraph_refs.map { |selector| [job["name"], selector["name"]] }
      .reject { |_, name| subgraph_by_name.key?(name.downcase) }
  )
  included_nodes = Set.new
  include_selectors.each do |selector|
    if selector["type"] == "subgraph"
      included_nodes.merge(subgraph_node_ids[selector["name"].downcase] || Set.new)
    else
      selector_nodes.call(selector).each { |node| included_nodes << node["id"] }
    end
  end
  excluded_nodes = Set.new
  exclude_selectors.each do |selector|
    if selector["type"] == "subgraph"
      excluded_nodes.merge(subgraph_node_ids[selector["name"].downcase] || Set.new)
    else
      selector_nodes.call(selector).each { |node| excluded_nodes << node["id"] }
    end
  end
  estimated = included_nodes - excluded_nodes
  (include_selectors.map { |selector| ["include", selector] } +
    exclude_selectors.map { |selector| ["exclude", selector] }).each do |selector_kind, selector|
    next if selector["type"] == "subgraph"
    next unless selector_nodes.call(selector).empty?

    job_selector_issues << {
      "job_id" => job["id"],
      "job_name" => job["name"],
      "selector_kind" => selector_kind,
      "location" => selector["location"],
      "name" => selector["name"],
      "selector_type" => selector["type"],
      "wildcard" => selector["name"].to_s.include?("*")
    }
  end
  job_node_coverage[job["id"].to_s] = estimated
  include_text = job["includeSelector"].to_s.strip
  job_rows << {
    "file" => File.basename(path),
    "id" => job["id"],
    "name" => job["name"],
    "include_selector" => include_text,
    "exclude_selector" => job["excludeSelector"],
    "include_selector_count" => include_selectors.length,
    "exclude_selector_count" => exclude_selectors.length,
    "subgraph_references" => subgraph_refs.map { |selector| selector["name"] }.join("; "),
    "explicit_node_selector_count" => include_selectors.count { |selector| selector["type"] != "subgraph" },
    "estimated_direct_node_count_before_operators" => estimated.length,
    "possible_trailing_boolean_operator" => include_text.match?(/\b(AND|OR)\s*\+?\s*\z/i),
    "unbalanced_braces" => include_text.count("{") != include_text.count("}")
  }
end
covered_by_jobs_estimate = job_node_coverage.values.each_with_object(Set.new) { |ids, all| all.merge(ids) }

# Environments and storage locations.
location_file = YAML.load_file(File.join(ROOT, "locations.yml"))
declared_locations = location_file["locations"] || []
environment_rows = []
environment_maps = {}
Dir.glob(File.join(ROOT, "environments", "*.yml")).sort.each do |path|
  environment = YAML.load_file(path)
  mappings = environment["mappingDefinitions"] || {}
  environment_maps[environment["name"]] = mappings
  environment_rows << {
    "file" => File.basename(path),
    "id" => environment["id"],
    "name" => environment["name"],
    "mapping_count" => mappings.length,
    "databases" => mappings.values.map { |mapping| mapping["database"] }.compact.uniq.sort.join("; "),
    "missing_declared_locations" => (declared_locations - mappings.keys).join("; "),
    "undeclared_mappings" => (mappings.keys - declared_locations).join("; ")
  }
end
location_rows = declared_locations.map do |location|
  row = { "location" => location }
  environment_maps.each do |environment, mappings|
    mapping = mappings[location] || {}
    row[environment] = [mapping["database"], mapping["schema"]].compact.join(".")
  end
  row["node_count"] = nodes.count { |node| node["location"] == location }
  row
end

# Workflow inventory.
workflow_rows = []
Dir.glob(File.join(ROOT, ".github", "workflows", "*")).sort.each do |path|
  begin
    workflow = YAML.load_file(path)
    triggers = workflow["on"] || workflow[true] || {}
    workflow_rows << {
      "file" => File.basename(path),
      "name" => workflow["name"],
      "triggers" => triggers.is_a?(Hash) ? triggers.keys.join("; ") : triggers.to_s,
      "jobs" => (workflow["jobs"] || {}).keys.join("; "),
      "coa_version" => workflow.dig("env", "COA_VERSION")
    }
  rescue => error
    workflow_rows << {
      "file" => File.basename(path),
      "name" => "PARSE ERROR",
      "triggers" => error.message,
      "jobs" => "",
      "coa_version" => ""
    }
  end
end

macro_path = File.join(ROOT, "macros", "macro-1.yml")
macro_data = File.exist?(macro_path) ? YAML.load_file(macro_path) : {}
macro_string = macro_data["macroString"].to_s
macro_names = macro_string.scan(/\{%-?\s*macro\s+([A-Za-z0-9_]+)/).flatten.uniq

# Basic secret indicators; this is not a substitute for a dedicated secret scanner.
secret_patterns = {
  "private_key_block" => /-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----/,
  "aws_access_key" => /\bAKIA[0-9A-Z]{16}\b/,
  "password_assignment" => /\bpassword\s*[:=]\s*["'][^"']{4,}["']/i,
  "token_assignment" => /\b(?:api[_-]?key|access[_-]?token|client[_-]?secret)\s*[:=]\s*["'][^"'<>]{8,}["']/i
}
secret_findings = []
files.each do |path|
  next if File.size(path) > 2_000_000
  begin
    content = File.read(path)
    secret_patterns.each do |kind, pattern|
      secret_findings << { "file" => path.delete_prefix("#{ROOT}/"), "kind" => kind } if content.match?(pattern)
    end
  rescue StandardError
    next
  end
end

# Cross-check SQL-embedded references against the exported node name/location index.
macro_reference_rows = macro_ref_occurrences.group_by { |row| [row["reference_kind"], row["target_location"], row["target_name"]] }.map do |(kind, target_location, target_name), occurrences|
  consumers = occurrences.map { |row| "#{row["consumer_location"]}.#{row["consumer_node"]}" }.uniq.sort
  {
    "reference_kind" => kind,
    "target_location" => target_location,
    "target_name" => target_name,
    "status" => node_by_key.key?([target_location, target_name]) ? "internal" : "unresolved_in_export",
    "occurrence_count" => occurrences.length,
    "consumer_count" => consumers.length,
    "consumers" => consumers.join("; "),
    "contexts" => occurrences.map { |row| row["context"] }.uniq.sort.join("; "),
    "files" => occurrences.map { |row| row["file"] }.uniq.sort.join("; ")
  }
end.sort_by { |row| [row["status"] == "internal" ? 1 : 0, row["reference_kind"], row["target_location"], row["target_name"]] }

no_link_reference_rows.each do |row|
  row["target_status"] = node_by_key.key?([row["target_location"], row["target_name"]]) ? "internal" : "not_modeled_in_export"
end
no_link_target_rows = no_link_reference_rows.group_by { |row| [row["target_location"], row["target_name"]] }.map do |(target_location, target_name), occurrences|
  consumers = occurrences.map { |row| "#{row["consumer_location"]}.#{row["consumer_node"]}" }.uniq.sort
  {
    "target_location" => target_location,
    "target_name" => target_name,
    "target_status" => occurrences.first["target_status"],
    "occurrence_count" => occurrences.length,
    "consumer_count" => consumers.length,
    "consumers" => consumers.join("; ")
  }
end.sort_by { |row| [row["target_status"] == "internal" ? 1 : 0, row["target_location"], row["target_name"]] }

# Aggregate node-level quality and governance.
write_csv("files.csv", %w[path top_level extension bytes sha256], file_rows)
node_public_keys = node_rows.first.keys - ["raw", "custom_sql", "column_tag_type_counts"]
write_csv("nodes.csv", node_public_keys, node_rows)
write_csv("dependencies.csv", dependency_rows.first.keys, dependency_rows)
write_csv("columns.csv", column_rows.first.keys, column_rows)
write_csv("subgraphs.csv", subgraph_rows.first.keys - ["node_ids"], subgraph_rows)
write_csv("jobs.csv", job_rows.first.keys, job_rows)
write_csv("environments.csv", environment_rows.first.keys, environment_rows)
write_csv("storage_locations.csv", location_rows.first.keys, location_rows)
write_csv("node_types.csv", node_type_rows.first.keys, node_type_rows)
write_csv("packages.csv", package_rows.first.keys, package_rows)
write_csv("workflows.csv", workflow_rows.first.keys, workflow_rows)
write_csv("job_selector_issues.csv", %w[job_id job_name selector_kind location name selector_type wildcard], job_selector_issues)

external_rows = external_dependencies.map do |(location, name), consumers|
  {
    "location" => location,
    "name" => name,
    "consumer_count" => consumers.uniq.length,
    "consumers" => consumers.uniq.map { |consumer_location, consumer_name| "#{consumer_location}.#{consumer_name}" }.sort.join("; ")
  }
end.sort_by { |row| [-row["consumer_count"], row["location"], row["name"]] }
write_csv("external_dependencies.csv", %w[location name consumer_count consumers], external_rows)

quality_rows = []
nodes.each do |node|
  reasons = []
  reasons << "deployment_disabled" if node["deploy_enabled"] == false
  reasons << "missing_description" unless present?(node["description"])
  reasons << "uses_disabled_node_type" if node["node_type_disabled"]
  reasons << "missing_classification" unless present?(node["data_classification"])
  reasons << "missing_domain" unless present?(node["data_domain"])
  reasons << "missing_column_descriptions" if node["column_count"].positive? && node["columns_with_descriptions"] < node["column_count"]
  reasons << "missing_column_source_refs" if node["column_count"].positive? && node["columns_with_source_refs"] < node["column_count"]
  reasons << "no_subgraph_membership" unless covered_by_subgraphs.include?(node["id"])
  unless reasons.empty?
    quality_rows << {
      "id" => node["id"],
      "location" => node["location"],
      "name" => node["name"],
      "node_type" => node["node_type"],
      "materialization" => node["materialization"],
      "reasons" => reasons.join("; ")
    }
  end
end
write_csv("quality_review.csv", quality_rows.first.keys, quality_rows)
write_csv("sql_text_references.csv", macro_reference_rows.first.keys, macro_reference_rows)
write_csv("no_link_references.csv", no_link_reference_rows.first.keys, no_link_reference_rows)
write_csv("no_link_targets.csv", no_link_target_rows.first.keys, no_link_target_rows)

summary = {
  "archive" => {
    "file_count" => files.length,
    "directory_count" => zip_entries.count { |entry| entry.end_with?("/") },
    "archive_entry_count" => zip_entries.length,
    "bytes" => files.sum { |path| File.size(path) },
    "zip_bytes" => File.size(ZIP_PATH),
    "zip_sha256" => Digest::SHA256.file(ZIP_PATH).hexdigest,
    "file_count_by_top_level" => file_rows.group_by { |row| row["top_level"] }.transform_values(&:length).sort_by { |key, _| key }.to_h,
    "file_count_by_extension" => count_by(file_rows.map { |row| row["extension"] }).sort_by { |_, count| -count }.to_h,
    "bytes_by_top_level" => file_rows.group_by { |row| row["top_level"] }.transform_values { |rows| rows.sum { |row| row["bytes"] } }.sort_by { |_, bytes| -bytes }.to_h
  },
  "project" => {
    "id" => YAML.load_file(File.join(ROOT, "data.yml"))["projectID"],
    "file_version" => YAML.load_file(File.join(ROOT, "data.yml"))["fileVersion"],
    "default_storage_mapping" => YAML.load_file(File.join(ROOT, "data.yml"))["defaultStorageMapping"],
    "node_count" => nodes.length,
    "job_count" => job_rows.length,
    "subgraph_count" => subgraph_rows.length,
    "node_type_definition_count" => node_type_rows.length,
    "package_count" => package_rows.length,
    "environment_count" => environment_rows.length,
    "storage_location_count" => declared_locations.length,
    "workflow_count" => workflow_rows.length,
    "macro_count" => macro_names.length,
    "macro_names" => macro_names,
    "readme_bytes" => File.size(File.join(ROOT, "README.md")),
    "codeowners" => File.read(File.join(ROOT, ".github", "CODEOWNERS")).lines.map(&:strip).reject { |line| line.empty? || line.start_with?("#") }
  },
  "nodes" => {
    "by_operation_type" => count_by(nodes.map { |node| node["operation_type"] }),
    "by_node_type" => count_by(nodes.map { |node| node["node_type"] }).sort_by { |_, count| -count }.to_h,
    "by_sql_type" => count_by(nodes.map { |node| node["sql_type"] }).sort_by { |_, count| -count }.to_h,
    "by_materialization" => count_by(nodes.map { |node| node["materialization"] || "(none/source)" }),
    "by_location" => count_by(nodes.map { |node| node["location"] }).sort_by { |_, count| -count }.to_h,
    "deploy_disabled" => nodes.count { |node| node["deploy_enabled"] == false },
    "missing_description" => nodes.count { |node| !present?(node["description"]) },
    "nodes_with_quality_review_reasons" => quality_rows.length,
    "override_sql" => nodes.count { |node| node["override_sql"] },
    "multisource" => nodes.count { |node| node["multisource"] },
    "custom_sql_nodes" => nodes.count { |node| node["custom_sql_source_count"].positive? },
    "pre_sql_nodes" => nodes.count { |node| node["pre_sql_present"] },
    "post_sql_nodes" => nodes.count { |node| node["post_sql_present"] },
    "select_distinct_nodes" => nodes.count { |node| node["select_distinct"] },
    "group_by_all_nodes" => nodes.count { |node| node["group_by_all"] },
    "truncate_before_nodes" => nodes.count { |node| node["truncate_before"] },
    "zero_key_nodes" => nodes.count { |node| node["insert_zero_key"] },
    "using_disabled_node_types" => nodes.select { |node| node["node_type_disabled"] }.map { |node| "#{node["location"]}.#{node["name"]} (#{node["sql_type"]})" },
    "duplicate_ids" => duplicate_ids.select { |id, paths| !id.empty? && paths.length > 1 }.transform_values { |paths| paths.map { |path| File.basename(path) } },
    "duplicate_location_names" => duplicate_keys.select { |_, paths| paths.length > 1 }.transform_keys { |key| key.join(".") }.transform_values { |paths| paths.map { |path| File.basename(path) } },
    "total_columns" => node_rows.sum { |node| node["column_count"] },
    "columns_with_descriptions" => node_rows.sum { |node| node["columns_with_descriptions"] },
    "columns_with_source_refs" => node_rows.sum { |node| node["columns_with_source_refs"] },
    "columns_with_transforms" => node_rows.sum { |node| node["columns_with_transforms"] },
    "business_key_columns" => node_rows.sum { |node| node["business_key_columns"] },
    "surrogate_key_columns" => node_rows.sum { |node| node["surrogate_key_columns"] },
    "columns_with_tests" => node_rows.sum { |node| node["columns_with_tests"] },
    "columns_with_nonempty_test_hashes" => node_rows.sum { |node| node["columns_with_nonempty_test_hashes"] },
    "columns_with_false_only_tests" => node_rows.sum { |node| node["columns_with_nonempty_test_hashes"] - node["columns_with_tests"] },
    "active_column_test_assertions" => node_rows.sum { |node| node["active_column_test_assertions"] },
    "nodes_with_tests_enabled" => nodes.count { |node| node["tests_enabled"] },
    "nodes_with_applied_node_tests" => nodes.count { |node| node["node_test_count"].positive? },
    "nodes_with_column_tests" => nodes.count { |node| node["columns_with_tests"].positive? },
    "data_classification" => count_by(nodes.map { |node| present?(node["data_classification"]) ? node["data_classification"] : "(missing)" }).sort_by { |_, count| -count }.to_h,
    "data_classification_raw_quoted_nodes" => nodes.count { |node| node["data_classification_raw_quoted"] },
    "data_domain" => count_by(nodes.map { |node| present?(node["data_domain"]) ? node["data_domain"] : "(missing)" }).sort_by { |_, count| -count }.to_h,
    "nodes_with_column_tags" => nodes.count { |node| node["column_tag_items"].positive? },
    "nodes_with_masking_policy_tags" => nodes.count { |node| node["column_tag_type_counts"].any? },
    "masking_policy_tag_items" => nodes.sum { |node| node["column_tag_type_counts"].values.sum },
    "column_tag_items" => nodes.sum { |node| node["column_tag_items"] },
    "column_tag_references" => nodes.sum { |node| node["column_tag_references"] },
    "column_tag_named_references" => nodes.sum { |node| node["column_tag_named_references"] },
    "column_tag_types" => nodes.each_with_object(Hash.new(0)) { |node, counts| node["column_tag_type_counts"].each { |tag, count| counts[tag] += count } }.sort_by { |_, count| -count }.to_h,
    "masking_enabled_nodes" => nodes.count { |node| node["masking_enabled"] },
    "row_access_enabled_nodes" => nodes.count { |node| node["row_access_enabled"] },
    "retention_policy_nodes" => nodes.count { |node| present?(node["retention_policy"]) },
    "retention_policies" => count_by(nodes.map { |node| node["retention_policy"] }.reject(&:empty?)).sort_by { |_, count| -count }.to_h,
    "data_type_base" => count_by(column_rows.map { |column| column["data_type"].to_s.sub(/\(.*/, "").strip }).sort_by { |_, count| -count }.to_h,
    "top_nodes_by_columns" => node_rows.sort_by { |node| -node["column_count"] }.first(20).map { |node| { "node" => "#{node["location"]}.#{node["name"]}", "columns" => node["column_count"] } }
  },
  "lineage" => {
    "source_mapping_entries" => node_rows.sum { |node| node["source_mapping_count"] },
    "raw_dependency_references" => node_rows.sum { |node| node["raw_dependency_count"] },
    "repeated_dependency_references" => node_rows.sum { |node| node["raw_dependency_count"] } - dependency_rows.length,
    "dependency_references" => dependency_rows.length,
    "internal_edges" => internal_edges.length,
    "external_or_unmodeled_unique_references" => external_rows.length,
    "external_dependency_reference_count" => external_rows.sum { |row| row["consumer_count"] },
    "external_by_location" => count_by(external_rows.map { |row| row["location"] }).sort_by { |_, count| -count }.to_h,
    "same_name_elsewhere_count" => location_mismatches.length,
    "same_name_elsewhere_examples" => location_mismatches.first(30),
    "self_reference_count" => self_references.length,
    "self_references" => self_references.first(30).map { |upstream, downstream| "#{upstream.join(".")} -> #{downstream.join(".")}" },
    "weak_component_count" => components.length,
    "weak_component_size_distribution" => count_by(components.map(&:length)).sort_by { |size, _| size.to_i }.to_h,
    "largest_components" => components.sort_by { |component| -component.length }.first(15).map { |component| { "size" => component.length, "examples" => component.first(5).map { |key| key.join(".") } } },
    "cycle_node_count" => cyclic_nodes.length,
    "cycle_node_examples" => cyclic_nodes.first(30).map { |key| key.join(".") },
    "max_topological_level" => levels.values.max,
    "root_nodes_without_internal_upstream" => all_keys.count { |key| upstream_by_node[key].empty? },
    "leaf_nodes_without_internal_downstream" => all_keys.count { |key| downstream_by_node[key].empty? },
    "isolated_nodes" => all_keys.select { |key| upstream_by_node[key].empty? && downstream_by_node[key].empty? }.map { |key| key.join(".") },
    "top_fan_out" => all_keys.map { |key| { "node" => key.join("."), "downstream_count" => downstream_by_node[key].length } }.sort_by { |row| -row["downstream_count"] }.first(20),
    "top_fan_in" => all_keys.map { |key| { "node" => key.join("."), "upstream_count" => upstream_by_node[key].length } }.sort_by { |row| -row["upstream_count"] }.first(20),
    "top_external_references" => external_rows.first(30)
  },
"sql_text_reference_audit" => {
  "macro_reference_occurrences" => macro_ref_occurrences.length,
  "distinct_macro_targets" => macro_reference_rows.length,
  "unresolved_ref_target_count" => macro_reference_rows.count { |row| row["reference_kind"] == "ref" && row["status"] == "unresolved_in_export" },
  "unresolved_ref_occurrence_count" => macro_ref_occurrences.count { |row| row["reference_kind"] == "ref" && !node_by_key.key?([row["target_location"], row["target_name"]]) },
  "unresolved_ref_targets" => macro_reference_rows.select { |row| row["reference_kind"] == "ref" && row["status"] == "unresolved_in_export" },
  "unresolved_ref_no_link_targets" => macro_reference_rows.select { |row| row["reference_kind"] == "ref_no_link" && row["status"] == "unresolved_in_export" },
  "structured_no_link_reference_count" => no_link_reference_rows.length,
  "structured_no_link_unique_target_count" => no_link_target_rows.length,
  "structured_no_link_unique_consumer_target_pairs" => no_link_reference_rows.map { |row| [row["consumer_location"], row["consumer_node"], row["target_location"], row["target_name"]] }.uniq.length,
  "structured_no_link_not_modeled_target_count" => no_link_target_rows.count { |row| row["target_status"] == "not_modeled_in_export" },
  "structured_no_link_not_modeled_consumer_target_pair_count" => no_link_reference_rows.select { |row| row["target_status"] == "not_modeled_in_export" }.map { |row| [row["consumer_location"], row["consumer_node"], row["target_location"], row["target_name"]] }.uniq.length,
  "structured_no_link_not_modeled_targets" => no_link_target_rows.select { |row| row["target_status"] == "not_modeled_in_export" }
},
  "subgraphs" => {
    "unique_nodes_covered" => covered_by_subgraphs.length,
    "nodes_not_covered" => nodes.length - covered_by_subgraphs.length,
    "unknown_step_count" => unknown_subgraph_steps.length,
    "unknown_step_examples" => unknown_subgraph_steps.first(50).map { |subgraph, step| { "subgraph" => subgraph, "step" => step } },
    "largest" => subgraph_rows.sort_by { |row| -row["resolved_node_count"] }.first(20).map { |row| { "name" => row["name"], "resolved_nodes" => row["resolved_node_count"], "unknown_steps" => row["unknown_step_count"] } },
    "empty" => subgraph_rows.select { |row| row["resolved_node_count"].zero? }.map { |row| row["name"] },
    "duplicate_memberships" => nodes.count { |node| subgraph_rows.count { |subgraph| subgraph["node_ids"].split(";").include?(node["id"]) } > 1 }
  },
  "jobs" => {
    "with_subgraph_references" => job_rows.count { |job| present?(job["subgraph_references"]) },
    "with_exclude_selector" => job_rows.count { |job| job["exclude_selector_count"].positive? },
    "with_wildcards" => job_rows.count { |job| job["include_selector"].include?("*") },
    "selector_issue_count" => job_selector_issues.length,
    "selector_issues" => job_selector_issues,
    "with_possible_trailing_boolean_operator" => job_rows.select { |job| job["possible_trailing_boolean_operator"] }.map { |job| job["name"] },
    "with_unbalanced_braces" => job_rows.select { |job| job["unbalanced_braces"] }.map { |job| job["name"] },
    "missing_subgraph_references" => missing_subgraph_refs,
    "estimated_unique_nodes_covered" => covered_by_jobs_estimate.length,
    "estimated_nodes_not_covered" => nodes.length - covered_by_jobs_estimate.length,
    "largest_estimated_direct_selections" => job_rows.sort_by { |job| -job["estimated_direct_node_count_before_operators"] }.first(15).map { |job| { "name" => job["name"], "estimated_nodes" => job["estimated_direct_node_count_before_operators"], "subgraphs" => job["subgraph_references"] } }
  },
  "environments" => {
    "names" => environment_rows.map { |row| row["name"] },
    "location_mappings" => environment_rows.map { |row| row.slice("name", "mapping_count", "databases", "missing_declared_locations", "undeclared_mappings") },
    "target_databases" => environment_maps.transform_values { |mappings| mappings.values.map { |mapping| mapping["database"] }.compact.uniq.sort }
  },
  "packages" => package_rows,
  "node_types" => node_type_rows,
  "workflows" => workflow_rows,
  "secret_scan" => {
    "finding_count" => secret_findings.length,
    "findings" => secret_findings
  }
}

# Add per-node graph, subgraph, and estimated job coverage to the summary and CSV.
node_public_keys = node_rows.first.keys - [
  "raw", "custom_sql", "column_tag_type_counts",
  "columns_with_nonempty_test_hashes", "active_column_test_assertions",
  "raw_dependency_count", "data_classification_raw_quoted"
]
node_public_keys += ["internal_upstream_count", "internal_downstream_count", "topological_level", "subgraph_count", "subgraphs", "estimated_job_count", "estimated_jobs"]
node_rows.each do |node|
  key = [node["location"], node["name"]]
  memberships = subgraph_rows.select { |subgraph| subgraph["node_ids"].split(";").include?(node["id"]) }
  jobs = job_rows.select { |job| job_node_coverage[job["id"].to_s].include?(node["id"]) }
  node["internal_upstream_count"] = upstream_by_node[key].length
  node["internal_downstream_count"] = downstream_by_node[key].length
  node["topological_level"] = levels[key]
  node["subgraph_count"] = memberships.length
  node["subgraphs"] = memberships.map { |subgraph| subgraph["name"] }.join("; ")
  node["estimated_job_count"] = jobs.length
  node["estimated_jobs"] = jobs.map { |job| job["name"] }.join("; ")
end
write_csv("nodes.csv", node_public_keys, node_rows)

File.write(File.join(OUT, "analysis_summary.json"), JSON.generate(summary))
File.write(File.join(OUT, "analysis_summary.pretty.json"), JSON.pretty_generate(summary))
run_summary = {
  "files" => summary["archive"].slice("file_count", "directory_count", "archive_entry_count", "bytes", "zip_bytes", "zip_sha256"),
  "project" => summary["project"].slice("node_count", "job_count", "subgraph_count", "environment_count", "storage_location_count", "workflow_count", "macro_count"),
  "nodes" => summary["nodes"].slice("by_operation_type", "by_node_type", "by_materialization", "deploy_disabled", "missing_description", "total_columns", "columns_with_descriptions", "columns_with_source_refs", "nodes_with_tests_enabled", "nodes_with_applied_node_tests", "nodes_with_column_tests", "data_classification", "nodes_with_column_tags", "masking_enabled_nodes", "row_access_enabled_nodes", "retention_policy_nodes"),
  "lineage" => summary["lineage"].slice("internal_edges", "external_or_unmodeled_unique_references", "same_name_elsewhere_count", "self_reference_count", "weak_component_count", "cycle_node_count", "max_topological_level", "isolated_nodes"),
  "subgraphs" => summary["subgraphs"].slice("unique_nodes_covered", "nodes_not_covered", "unknown_step_count", "empty"),
  "jobs" => summary["jobs"],
  "secret_scan" => summary["secret_scan"],
  "sql_text_reference_audit" => summary["sql_text_reference_audit"].slice("unresolved_ref_target_count", "unresolved_ref_occurrence_count", "structured_no_link_reference_count", "structured_no_link_unique_target_count", "structured_no_link_not_modeled_target_count")
}
File.write(File.join(OUT, "run_summary.json"), JSON.pretty_generate(run_summary))
puts JSON.pretty_generate(run_summary)