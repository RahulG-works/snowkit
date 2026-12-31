require "yaml"; require "json"; require "csv"
BASE = File.expand_path("..", __dir__); ROOT = File.join(BASE, "extracted/mdp-coalesce-repo-main/nodes")
cur = Dir.glob(File.join(ROOT, "CURATED_*.yml")).map { |f| YAML.load_file(f)["operation"] }
dims = cur.select { |o| o["sqlType"].to_s == "25" }
ev = {}
ev["widest_dims"] = dims.map { |o| [o["name"], (o.dig("metadata", "columns") || []).length] }.sort_by { |_, v| -v }.first(5)
ev["dims_over_100_cols"] = dims.count { |o| (o.dig("metadata", "columns") || []).length > 100 }
facts = cur.select { |o| %w[26 56].include?(o["sqlType"].to_s) }
ev["facts_without_flagged_bk"] = facts.reject { |o| (o.dig("metadata", "columns") || []).any? { |c| c["isBusinessKey"] } }.map { |o| o["name"] }
ev["facts_total"] = facts.length
ev["fact_grain_in_description"] = facts.count { |o| o["description"].to_s =~ /grain|one row per|each row|per\s/i }
ev["smartmeter_legacy_dims"] = dims.select { |o| o["locationName"] == "CURATED_SMARTMETER" }.map { |o| o["name"] }
ev["curated_views_named_legacy"] = cur.select { |o| o["materializationType"] == "view" && o["name"] =~ /\A(DIM|FACT)[A-Z]/ && o["name"] !~ /\A(DIM|FACT)_/ }.map { |o| o["name"] }
# node type reuse (pattern-based automation)
all = Dir.glob(File.join(ROOT, "*.yml")).map { |f| o = YAML.load_file(f)["operation"]; o["type"] == "sourceInput" ? "Source" : o["sqlType"].to_s }
ev["node_types_total"] = all.uniq.length; ev["node_types_top"] = all.group_by { |x| x }.map { |k, v| [k, v.length] }.sort_by { |_, v| -v }.first(8)
puts JSON.pretty_generate(ev); File.write(File.join(BASE, "methodology-assessment/evidence4.json"), JSON.pretty_generate(ev))
