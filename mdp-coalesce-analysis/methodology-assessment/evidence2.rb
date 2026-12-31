#!/usr/bin/env ruby
require "csv"; require "json"; require "yaml"; require "set"
BASE = File.expand_path("..", __dir__); ROOT = File.join(BASE, "extracted/mdp-coalesce-repo-main")
def layer(loc) case loc when /\ARAW_|\ALEGACY_/ then "Raw" when /\AENRICHED_/ then "Enriched" when /\ATRANSFORM_/ then "Transform" when /\ACURATED_/ then "Curated" when /\ADP_/ then "DataProduct" else "Other" end end
nodes = {}
Dir.glob(File.join(ROOT, "nodes", "*.yml")).sort.each do |f|
  op = YAML.load_file(f)["operation"]; sm = (op.dig("metadata", "sourceMapping") || [])
  n = { key: "#{op["locationName"]}.#{op["name"]}", loc: op["locationName"].to_s, name: op["name"].to_s, layer: layer(op["locationName"].to_s),
        sql: op["type"] == "sourceInput" ? "Source" : op["sqlType"].to_s, mat: op["materializationType"].to_s, cfg: op["config"] || {},
        cols: (op.dig("metadata", "columns") || []).map { |c| c["name"].to_s },
        deps: sm.flat_map { |s| (s["dependencies"] || []).map { |d| "#{d["locationName"]}.#{d["nodeName"]}" } }.uniq }
  nodes[n[:key]] = n
end
ev = {}
tally = ->(a) { a.group_by { |x| x }.map { |k, v| [k.inspect, v.length] }.sort_by { |_, v| -v }.to_h }
sel = ->(l, t = nil) { nodes.values.select { |n| n[:layer] == l && (t.nil? || Array(t).include?(n[:sql])) } }
{ "enriched_persistent_stage" => sel.call("Enriched", "30"), "curated_dimension" => sel.call("Curated", "25"), "curated_fact" => sel.call("Curated", %w[26 56]),
  "transform_31" => sel.call("Transform", "31"), "raw_copy_into" => sel.call("Raw", "76"), "curated_persistent_stage" => sel.call("Curated", "30") }.each do |k, ns|
  ev[k] = { "count" => ns.length, "truncateBefore" => tally.call(ns.map { |n| n[:cfg]["truncateBefore"] }), "insertStrategy" => tally.call(ns.map { |n| n[:cfg]["insertStrategy"] }) }
end
enr = sel.call("Enriched")
ev["enriched_name_kind"] = tally.call(enr.map { |n| n[:name] =~ /_CDC_/ ? "CDC" : (n[:name] =~ /_CURRENT_/ ? "CURRENT" : "other") })
ev["enriched_kind_by_type"] = tally.call(enr.map { |n| "#{n[:name] =~ /_CDC_/ ? "CDC" : (n[:name] =~ /_CURRENT_/ ? "CURRENT" : "other")}:#{n[:sql]}/#{n[:mat]}" })
ev["enriched_with_hvr_change_cols"] = enr.count { |n| n[:cols].any? { |c| c =~ /\AHVR_CHANGE/ } }
ev["raw_with_hvr_change_cols"] = sel.call("Raw").count { |n| n[:cols].any? { |c| c =~ /\AHVR_CHANGE/ } }
ev["raw_total_sources"] = sel.call("Raw").length
# what do transform/curated read: CDC or CURRENT enriched nodes?
kind = ->(k) { k =~ /_CDC_/ ? "CDC" : (k =~ /_CURRENT_/ ? "CURRENT" : "other") }
ev["transform_reads_enriched_kind"] = tally.call(sel.call("Transform").flat_map { |n| n[:deps].select { |d| nodes[d] && nodes[d][:layer] == "Enriched" }.map { |d| kind.call(d) } })
ev["dp_reads_enriched_kind"] = tally.call(sel.call("DataProduct").flat_map { |n| n[:deps].select { |d| nodes[d] && nodes[d][:layer] == "Enriched" }.map { |d| kind.call(d) } })
ev["enriched_cdc_downstream_any"] = enr.select { |n| n[:name] =~ /_CDC_/ }.count { |n| nodes.values.any? { |m| m[:deps].include?(n[:key]) && m[:layer] != "Enriched" } }
# overlapping dimensions (same normalised name)
dims = sel.call("Curated", "25")
norm = ->(s) { s.upcase.gsub("_", "").sub(/\ADIM/, "") }
ev["overlapping_dimension_names"] = dims.group_by { |d| norm.call(d[:name]) }.select { |_, v| v.length > 1 }.map { |_, v| v.map { |d| d[:key] } }
ev["icp_dimensions"] = dims.select { |d| d[:name] =~ /ICP/ }.map { |d| d[:key] }
ev["date_like_curated_objects"] = sel.call("Curated").select { |d| d[:name] =~ /DIM_?DATE|DIM_MONTH\z|V_NDS_DIM_DATE/ }.map { |d| "#{d[:name]} (#{d[:sql]}/#{d[:mat]})" }
ev["customer_dimensions"] = dims.select { |d| d[:name] =~ /\ADIM_CUSTOMER(_ACCOUNT)?\z/ }.map { |d| d[:key] }
ev["legacy_named_curated"] = sel.call("Curated").select { |d| d[:name] =~ /\A(DIM|FACT)[A-Z]/ && d[:name] !~ /\A(DIM|FACT)_/ }.map { |d| d[:name] }.length
# corrected fact->dimension relationships
rel = CSV.read(File.join(BASE, "data-model/model_relationships.csv"), headers: true).map(&:to_h)
conf = CSV.read(File.join(BASE, "independent-model-review/conflicts.csv"), headers: true).map(&:to_h)
fix = {}; conf.each { |c| fix[[c["child"], c["recorded_parent"]]] = c["alias_dimension"] }
rel.each do |r|
  k = ["#{r["child_location"]}.#{r["child_entity"]}.#{r["child_column"]}", "#{r["parent_location"]}.#{r["parent_dimension"]}"]
  if fix[k] then r["parent_location"], r["parent_dimension"] = fix[k].split(".", 2); r["corrected"] = "true" end
end
ev["corrections_applied"] = rel.count { |r| r["corrected"] }
cf = rel.select { |r| r["child_layer"] == "Curated" && r["child_entity_type"].start_with?("Fact") }
facts = sel.call("Curated", %w[26 56])
pairs = cf.map { |r| ["#{r["child_location"]}.#{r["child_entity"]}", "#{r["parent_location"]}.#{r["parent_dimension"]}"] }.uniq
ev["corrected_fact_dim_pairs"] = pairs.length
bydim = pairs.group_by { |_, d| d }
ev["dims_referenced_by_facts"] = bydim.length
ev["dims_shared_by_2plus_facts"] = bydim.count { |_, v| v.length >= 2 }
ev["dims_shared_across_2plus_curated_locations"] = bydim.select { |_, v| v.map { |f, _| f.split(".").first }.uniq.length >= 2 }.map { |d, v| "#{d.split(".").last} (#{v.map { |f, _| f.split(".").first }.uniq.length} locations, #{v.length} facts)" }
ev["dims_cross_location_reference"] = pairs.count { |f, d| f.split(".").first != d.split(".").first }
datefacts = cf.select { |r| r["parent_dimension"] =~ /\ADIM_DATE\z|\ADIM_MONTH\z|\ADIM_FISCAL_PERIOD\z/ }.map { |r| "#{r["child_location"]}.#{r["child_entity"]}" }.uniq
ev["facts_with_calendar_dimension"] = datefacts.length
ev["facts_without_calendar_dimension"] = facts.map { |f| f[:key] } - datefacts
ev["fact_dim_count_distribution"] = pairs.group_by { |f, _| f }.map { |_, v| v.length }.sort
ev["fact_rel_evidence"] = tally.call(cf.map { |r| r["evidence"] })
ev["top_shared_dims"] = bydim.map { |d, v| [d.split(".").last, v.length] }.sort_by { |_, v| -v }.first(12).to_h
# data products
dp = sel.call("DataProduct")
src_layers = ->(n) { n[:deps].map { |d| nodes[d] ? nodes[d][:layer] : "missing" }.uniq }
ev["dp_objects_only_curated_or_dp"] = dp.count { |n| (src_layers.call(n) - %w[Curated DataProduct]).empty? && !n[:deps].empty? }
ev["dp_objects_reading_enriched_directly"] = dp.count { |n| src_layers.call(n).include?("Enriched") }
ev["dp_objects_no_deps"] = dp.count { |n| n[:deps].empty? }
ev["dp_enriched_direct_by_product"] = tally.call(dp.select { |n| src_layers.call(n).include?("Enriched") }.map { |n| n[:loc] })
# backward edges detail
back = Hash.new(0)
nodes.each_value { |n| n[:deps].each { |d| u = nodes[d]; next unless u; back["#{u[:layer]}(#{u[:sql]})->#{n[:layer]}"] += 1 if u[:layer] == "Curated" && n[:layer] == "Transform" } }
ev["curated_to_transform_by_upstream_type"] = back
ev["legacy_nds_consumers"] = nodes.values.select { |n| n[:deps].any? { |d| d.start_with?("LEGACY_NDS.") } }.map { |n| n[:key] }.first(20)
File.write(File.join(BASE, "methodology-assessment/evidence2.json"), JSON.pretty_generate(ev)); puts JSON.pretty_generate(ev)
