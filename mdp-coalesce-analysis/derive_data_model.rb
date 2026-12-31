#!/usr/bin/env ruby
# Derives the dimensional data model from the Coalesce export, reading the node YAML directly.
require "yaml"; require "json"; require "csv"; require "set"; require "fileutils"

BASE = ENV.fetch("MDP_ANALYSIS_BASE", File.expand_path(__dir__))
ROOT = ENV.fetch("MDP_MODEL_ROOT", File.join(BASE, "extracted/mdp-coalesce-repo-main"))
OUT  = File.join(BASE, "data-model")
FileUtils.mkdir_p(OUT)

TYPE_NAMES = { "25" => "Dimension", "26" => "Fact", "56" => "Fact - Looped Load", "30" => "Persistent Stage",
               "31" => "Transform", "32" => "View", "33" => "Transform - Date", "55" => "Transform - Looped Load",
               "76" => "Copy Into", "80" => "Dynamic Table Work", "Source" => "Source Input",
               "data-security-package:::455" => "Secured View (data-security 455)",
               "external-data-package-120:::302" => "External data (302)",
               "snowflake-cortex-300:::499" => "Cortex Search Service (499)",
               "base-node-types-134:::204" => "Base node type 204" }

def layer(loc)
  case loc
  when /\ARAW_|\ALEGACY_/ then "1 Raw/Source"
  when /\AENRICHED_/ then "2 Enriched"
  when /\ATRANSFORM_/ then "3 Transform"
  when /\ACURATED_/ then "4 Curated"
  when /\ADP_/ then "5 Data Product"
  else "Other"
  end
end
def clean(v) v.to_s.strip.sub(/\A"/, "").sub(/"\z/, "") end

nodes = {}; by_key = {}; cols = {}
Dir.glob(File.join(ROOT, "nodes", "*.yml")).sort.each do |f|
  y = YAML.load_file(f); op = y["operation"]; cfg = op["config"] || {}
  n = { id: y["id"].to_s, loc: op["locationName"].to_s, name: op["name"].to_s, op_type: op["type"].to_s,
        sql: op["type"] == "sourceInput" ? "Source" : op["sqlType"].to_s, mat: op["materializationType"].to_s,
        desc: op["description"].to_s.strip, domain: clean(cfg["dataDomain"]), cls: clean(cfg["dataClassification"]),
        file: File.basename(f), cols: [], deps: Set.new }
  n[:type] = TYPE_NAMES[n[:sql]] || n[:sql]
  n[:key] = "#{n[:loc]}.#{n[:name]}"; n[:layer] = layer(n[:loc])
  (op.dig("metadata", "sourceMapping") || []).each do |sm|
    (sm["dependencies"] || []).each { |d| n[:deps] << "#{d["locationName"]}.#{d["nodeName"]}" }
  end
  (op.dig("metadata", "columns") || []).each_with_index do |c, i|
    ref = c["columnReference"] || {}
    cid = [ref["stepCounter"].to_s, ref["columnCounter"].to_s]
    srcs = (c["sourceColumnReferences"] || []).flat_map { |s| (s["columnReferences"] || []).map { |r| [r["stepCounter"].to_s, r["columnCounter"].to_s] } }
    info = { id: cid, node: n[:id], name: c["name"].to_s, type: c["dataType"].to_s, ord: i,
             sk: c["isSurrogateKey"] == true, bk: c["isBusinessKey"] == true, ct: c["isChangeTracking"] == true,
             sysver: c["isSystemVersion"] == true, syscur: c["isSystemCurrentFlag"] == true,
             sysstart: c["isSystemStartDate"] == true, sysend: c["isSystemEndDate"] == true, srcs: srcs }
    cols[cid] = info; n[:cols] << info
  end
  nodes[n[:id]] = n; by_key[n[:key]] = n
end
downstream = Hash.new { |h, k| h[k] = Set.new }
nodes.each_value { |n| n[:deps].each { |d| downstream[d] << n[:key] } }

# ---- Entities: the curated dimensional layer ----
model_types = ["25", "26", "56"]
entities = nodes.values.select { |n| n[:layer] == "4 Curated" }
dims  = entities.select { |n| n[:sql] == "25" }
facts = entities.select { |n| %w[26 56].include?(n[:sql]) }
# Key columns: flagged surrogate keys, plus (for dimensions with no flagged surrogate key) a de facto key:
# the leading column when its name ends in KEY and is not the flagged surrogate key of another dimension.
flagged_names = dims.flat_map { |d| d[:cols].select { |c| c[:sk] }.map { |c| c[:name].upcase } }.to_set
dims.each do |d|
  d[:keycols] = d[:cols].select { |c| c[:sk] }
  d[:key_basis] = d[:keycols].empty? ? "none" : "flagged_surrogate_key"
  next unless d[:keycols].empty?
  first = d[:cols].first
  if first && first[:name] =~ /KEY\z/i && !flagged_names.include?(first[:name].upcase)
    d[:keycols] = [first]; d[:key_basis] = "unflagged_leading_key_column"
  end
end
sk_owner = {}
dims.each { |d| d[:keycols].each { |c| sk_owner[c[:id]] = d } }
sk_name_owner = Hash.new { |h, k| h[k] = [] }
dims.each { |d| d[:keycols].each { |c| sk_name_owner[c[:name].upcase] << d } }
norm = ->(s) { s.upcase.gsub("_", "").sub(/\ADIM/, "") }
norm_owner = Hash.new { |h, k| h[k] = [] }
dims.each { |d| d[:keycols].each { |c| norm_owner[norm.call(c[:name])] << d } }
anc_memo = {}
ancestors = lambda do |key|
  anc_memo[key] ||= begin
    seen = Set.new; stack = (by_key[key] ? by_key[key][:deps].to_a : [])
    until stack.empty?
      k = stack.pop; next if seen.include?(k); seen << k
      stack.concat(by_key[k][:deps].to_a) if by_key[k]
    end
    seen
  end
end

# ---- Relationships by column-level lineage ----
# Trace each column upstream through sourceColumnReferences until a curated dimension surrogate key is reached.
trace = lambda do |col|
  hits = {}; seen = Set.new([col[:id]]); queue = col[:srcs].map { |s| [s, 1] }; unresolved = 0
  until queue.empty?
    cid, depth = queue.shift
    next if seen.include?(cid)
    seen << cid
    src = cols[cid]
    if src.nil? then unresolved += 1; next end
    if sk_owner[cid] && sk_owner[cid][:id] != col[:node]
      hits[cid] ||= depth
      next
    end
    src[:srcs].each { |s| queue << [s, depth + 1] }
  end
  [hits, unresolved]
end

rels = []
rel_seen = Set.new
(entities + nodes.values.select { |n| n[:layer] == "5 Data Product" }).each do |n|
  n[:cols].each do |c|
    next if n[:keycols]&.include?(c)
    hits, _ = trace.call(c)
    hits.each do |cid, depth|
      parent = sk_owner[cid]; pc = cols[cid]
      rels << { child: n, child_col: c, parent: parent, parent_col: pc, hops: depth, evidence: "column_lineage" }
      rel_seen << [n[:id], c[:name].upcase, parent[:id]]
    end
  end
end
# Name-match fallback: a column named exactly like a uniquely named dimension surrogate key, with no lineage hit.
(entities + nodes.values.select { |n| n[:layer] == "5 Data Product" }).each do |n|
  n[:cols].each do |c|
    owners = sk_name_owner[c[:name].upcase]
    next unless owners.length == 1
    parent = owners.first
    next if parent[:id] == n[:id] || rel_seen.include?([n[:id], c[:name].upcase, parent[:id]])
    next if rels.any? { |r| r[:child][:id] == n[:id] && r[:child_col][:id] == c[:id] }
    pc = parent[:keycols].first
    rels << { child: n, child_col: c, parent: parent, parent_col: pc, hops: nil, evidence: "exact_key_name_match" }
  end
end
# Naming-convention fallback (curated entities only): key-like columns still unresolved.
CONVENTIONS = [[/TRADING_?PERIOD_?KEY\z/i, "CURATED_SMARTMETER.DIMTRADINGPERIOD"], [/MONTH_KEY\z/i, "CURATED_DEFAULT.DIM_MONTH"],
               [/DATE_KEY\z/i, "CURATED_DEFAULT.DIM_DATE"], [/TIME(_OF_DAY)?_KEY\z/i, "CURATED_DEFAULT.DIM_TIME_OF_DAY"],
               [/ACCOUNT_KEY\z/i, "CURATED_CUSTOMER.DIM_CUSTOMER_ACCOUNT"]]
unresolved_keys = []
entities.each do |n|
  n[:cols].each do |c|
    next unless c[:name] =~ /KEY\z/i
    next if n[:keycols]&.include?(c) || rels.any? { |r| r[:child][:id] == n[:id] && r[:child_col][:id] == c[:id] }
    owners = norm_owner[norm.call(c[:name])].reject { |d| d[:id] == n[:id] }
    parent = owners.length == 1 ? owners.first : nil
    parent ||= (hit = CONVENTIONS.find { |re, _| c[:name] =~ re }) && by_key[hit[1]]
    parent = nil if parent && parent[:id] == n[:id]
    if parent
      rels << { child: n, child_col: c, parent: parent, parent_col: parent[:keycols].first, hops: nil, evidence: "naming_convention" }
    elsif %w[25 26 56].include?(n[:sql])
      unresolved_keys << { "location" => n[:loc], "entity" => n[:name], "entity_type" => n[:type], "column" => c[:name], "data_type" => c[:type] }
    end
  end
end

scd = lambda do |d|
  if d[:cols].any? { |c| c[:sysver] || c[:syscur] || c[:sysstart] || c[:sysend] } then "Type 2 (versioned)"
  elsif d[:cols].any? { |c| c[:ct] } then "Type 2 (change-tracked columns)"
  else "Type 1"
  end
end

entity_rows = entities.sort_by { |n| [n[:loc], n[:type], n[:name]] }.map do |n|
  child_rels = rels.select { |r| r[:child][:id] == n[:id] }
  parent_rels = rels.select { |r| r[:parent][:id] == n[:id] }
  { "location" => n[:loc], "entity" => n[:name], "entity_type" => n[:type], "materialization" => n[:mat],
    "data_domain" => n[:domain], "classification" => n[:cls], "column_count" => n[:cols].length,
    "surrogate_key" => n[:cols].select { |c| c[:sk] }.map { |c| c[:name] }.join("; "),
    "model_key" => (n[:keycols] || []).map { |c| c[:name] }.join("; "), "model_key_basis" => n[:key_basis].to_s,
    "business_keys" => n[:cols].select { |c| c[:bk] }.map { |c| c[:name] }.join("; "),
    "scd_type" => n[:sql] == "25" ? scd.call(n) : "",
    "change_tracked_columns" => n[:cols].count { |c| c[:ct] },
    "references_dimension_count" => child_rels.map { |r| r[:parent][:id] }.uniq.length,
    "referenced_by_entity_count" => parent_rels.select { |r| r[:child][:layer] == "4 Curated" }.map { |r| r[:child][:id] }.uniq.length,
    "direct_upstream_nodes" => n[:deps].length, "direct_downstream_nodes" => downstream[n[:key]].length,
    "description" => n[:desc].gsub(/\s+/, " ")[0, 400], "source_file" => n[:file] }
end
rel_rows = rels.sort_by { |r| [r[:child][:key], r[:child_col][:ord], r[:parent][:key]] }.map do |r|
  { "child_layer" => r[:child][:layer].sub(/\A\d /, ""), "child_location" => r[:child][:loc], "child_entity" => r[:child][:name],
    "child_entity_type" => r[:child][:type], "child_column" => r[:child_col][:name],
    "parent_location" => r[:parent][:loc], "parent_dimension" => r[:parent][:name], "parent_key_column" => r[:parent_col][:name],
    "role_playing" => r[:child_col][:name].upcase != r[:parent_col][:name].upcase,
    "evidence" => r[:evidence], "lineage_hops" => r[:hops],
    "parent_is_direct_dependency" => r[:child][:deps].include?(r[:parent][:key]),
    "parent_in_upstream_lineage" => ancestors.call(r[:child][:key]).include?(r[:parent][:key]),
    "confidence" => (case r[:evidence]
                     when "column_lineage" then "high"
                     when "exact_key_name_match" then "medium"
                     else ancestors.call(r[:child][:key]).include?(r[:parent][:key]) ? "medium" : "low" end) }
end
col_rows = entities.sort_by { |n| n[:key] }.flat_map do |n|
  fk = rels.select { |r| r[:child][:id] == n[:id] }.group_by { |r| r[:child_col][:id] }
  n[:cols].map do |c|
    role = if c[:sk] then "surrogate_key" elsif n[:keycols]&.include?(c) then "unflagged_key" elsif fk[c[:id]] then "foreign_key" elsif c[:bk] then "business_key"
           elsif c[:sysver] || c[:syscur] || c[:sysstart] || c[:sysend] then "scd_system" else "attribute_or_measure" end
    { "location" => n[:loc], "entity" => n[:name], "entity_type" => n[:type], "ordinal" => c[:ord], "column" => c[:name],
      "data_type" => c[:type], "role" => role, "business_key" => c[:bk], "change_tracked" => c[:ct],
      "references" => (fk[c[:id]] || []).map { |r| "#{r[:parent][:key]}.#{r[:parent_col][:name]}" }.uniq.join("; ") }
  end
end
# Data products: which curated entities each data-product object consumes (transitively within the DP layer).
dp_rows = nodes.values.select { |n| n[:layer] == "5 Data Product" }.sort_by { |n| n[:key] }.map do |n|
  seen = Set.new; stack = n[:deps].to_a; curated = Set.new; other = Set.new
  until stack.empty?
    k = stack.pop; next if seen.include?(k); seen << k
    u = by_key[k]; next unless u
    if u[:layer] == "4 Curated" then curated << k
    elsif u[:layer] == "5 Data Product" then stack.concat(u[:deps].to_a)
    else other << k end
  end
  { "location" => n[:loc], "object" => n[:name], "object_type" => n[:type], "materialization" => n[:mat],
    "data_domain" => n[:domain], "column_count" => n[:cols].length,
    "curated_entities_consumed" => curated.to_a.sort.join("; "), "curated_entity_count" => curated.length,
    "non_curated_sources" => other.to_a.sort.join("; "), "non_curated_source_count" => other.length }
end
# Layer/location lineage aggregation.
loc_edges = Hash.new(0); layer_edges = Hash.new(0)
nodes.each_value do |n|
  n[:deps].each do |d|
    u = by_key[d]; next unless u
    loc_edges[[u[:loc], n[:loc]]] += 1; layer_edges[[u[:layer], n[:layer]]] += 1
  end
end

# Per-entity end-to-end lineage for curated dimensions and facts.
desc_memo = {}
descendants = lambda do |key|
  desc_memo[key] ||= begin
    seen = Set.new; stack = downstream[key].to_a
    until stack.empty?
      k = stack.pop; next if seen.include?(k); seen << k
      stack.concat(downstream[k].to_a)
    end
    seen
  end
end
lineage_rows = (dims + facts).sort_by { |n| n[:key] }.map do |n|
  anc = ancestors.call(n[:key]).map { |k| by_key[k] }.compact
  des = descendants.call(n[:key]).map { |k| by_key[k] }.compact
  bl = anc.group_by { |a| a[:layer] }
  { "location" => n[:loc], "entity" => n[:name], "entity_type" => n[:type],
    "direct_upstream" => n[:deps].to_a.sort.join("; "),
    "upstream_nodes_total" => anc.length,
    "upstream_raw" => (bl["1 Raw/Source"] || []).length, "upstream_enriched" => (bl["2 Enriched"] || []).length,
    "upstream_transform" => (bl["3 Transform"] || []).length, "upstream_curated" => (bl["4 Curated"] || []).length,
    "source_locations" => (bl["1 Raw/Source"] || []).map { |a| a[:loc] }.group_by { |x| x }.map { |k, v| [k, v.length] }.sort_by { |k, v| [-v, k] }.map { |k, v| "#{k} (#{v})" }.join("; "),
    "downstream_nodes_total" => des.length,
    "downstream_data_product_objects" => des.count { |d| d[:layer] == "5 Data Product" },
    "downstream_data_products" => des.select { |d| d[:layer] == "5 Data Product" }.map { |d| d[:loc] }.group_by { |x| x }.map { |k, v| [k, v.length] }.sort_by { |k, v| [-v, k] }.map { |k, v| "#{k} (#{v})" }.join("; ") }
end
# Sankey input: forward-only flows between grouped locations.
grp = lambda do |loc|
  case loc
  when "RAW_SAP", "RAW_SIEBEL", "RAW_SMARTMETER", "RAW_DEFAULT" then loc
  when /\ARAW_/ then "RAW (12 other sources)"
  when "LEGACY_NDS" then "LEGACY_NDS"
  when "TRANSFORM_CORE" then "TRANSFORM_DEFAULT"
  when "DP_004", "DP_006", "DP_007", "DP_009", "DP_012_NETWORK_PERFORMANCE", "DP_TRANSFORMER_CAPACITY" then "DP (6 smaller products)"
  else loc end
end
rank = ->(l) { l[0].to_i }
fwd = Hash.new(0); non_fwd = Hash.new(0)
nodes.each_value do |n|
  n[:deps].each do |d|
    u = by_key[d]; next unless u
    if rank.call(u[:layer]) < rank.call(n[:layer]) then fwd[[grp.call(u[:loc]), grp.call(n[:loc])]] += 1
    else non_fwd[rank.call(u[:layer]) == rank.call(n[:layer]) ? "within_layer" : "backward"] += 1 end
  end
end
gcount = Hash.new(0); glayer = {}
nodes.each_value { |n| g = grp.call(n[:loc]); gcount[g] += 1; glayer[g] = rank.call(n[:layer]) }
File.write(File.join(OUT, "lineage_sankey.json"), JSON.generate(
  "nodes" => gcount.sort_by { |g, c| [glayer[g], -c] }.map { |g, c| { "id" => g, "layer" => glayer[g], "count" => c } },
  "links" => fwd.sort_by { |k, v| -v }.map { |(a, b), v| { "source" => a, "target" => b, "value" => v } },
  "excluded" => non_fwd))

def write(name, rows)
  CSV.open(File.join(OUT, name), "w") { |csv| csv << rows.first.keys; rows.each { |r| csv << r.values } }
end
write("model_entities.csv", entity_rows)
write("model_relationships.csv", rel_rows)
write("model_columns.csv", col_rows)
write("data_product_objects.csv", dp_rows)
write("entity_lineage.csv", lineage_rows)
write("unresolved_key_columns.csv", unresolved_keys) unless unresolved_keys.empty?
write("location_lineage_edges.csv", loc_edges.sort_by { |k, v| [-v, k] }.map { |(a, b), v| { "upstream_location" => a, "downstream_location" => b, "edge_count" => v } })

cur_rels = rels.select { |r| r[:child][:layer] == "4 Curated" }
pairs = cur_rels.map { |r| [r[:child][:key], r[:parent][:key]] }.uniq
summary = {
  "nodes" => nodes.length, "columns" => nodes.values.sum { |n| n[:cols].length },
  "curated_entities" => entities.length, "curated_by_type" => entities.group_by { |n| n[:type] }.transform_values(&:length),
  "dimensions" => dims.length, "facts" => facts.length,
  "dimension_key_basis" => dims.group_by { |d| d[:key_basis] }.transform_values(&:length),
  "unresolved_key_like_columns" => unresolved_keys.length,
  "curated_relationship_rows_by_evidence" => cur_rels.group_by { |r| r[:evidence] }.transform_values(&:length),
  "dimensions_with_surrogate_key" => dims.count { |d| d[:cols].any? { |c| c[:sk] } },
  "dimensions_without_surrogate_key" => dims.reject { |d| d[:cols].any? { |c| c[:sk] } }.map { |d| d[:key] },
  "dimensions_without_business_key" => dims.reject { |d| d[:cols].any? { |c| c[:bk] } }.map { |d| d[:key] },
  "facts_without_business_key" => facts.reject { |d| d[:cols].any? { |c| c[:bk] } }.map { |d| d[:key] },
  "scd" => dims.group_by { |d| scd.call(d) }.transform_values(&:length),
  "relationship_rows" => rels.length,
  "relationship_rows_by_evidence" => rels.group_by { |r| r[:evidence] }.transform_values(&:length),
  "relationship_rows_by_child_layer" => rels.group_by { |r| r[:child][:layer] }.transform_values(&:length),
  "curated_relationship_rows" => cur_rels.length, "curated_entity_pairs" => pairs.length,
  "curated_pairs_fact_to_dim" => pairs.count { |c, _| %w[26 56].include?(by_key[c][:sql]) },
  "curated_pairs_dim_to_dim" => pairs.count { |c, _| by_key[c][:sql] == "25" },
  "curated_pairs_other_to_dim" => pairs.count { |c, _| !%w[25 26 56].include?(by_key[c][:sql]) },
  "facts_with_no_dimension_reference" => facts.reject { |f| cur_rels.any? { |r| r[:child][:id] == f[:id] } }.map { |f| f[:key] },
  "dimensions_not_referenced_by_curated_entity" => dims.reject { |d| cur_rels.any? { |r| r[:parent][:id] == d[:id] } }.map { |d| d[:key] },
  "top_referenced_dimensions" => cur_rels.group_by { |r| r[:parent][:key] }.map { |k, v| [k, v.map { |r| r[:child][:key] }.uniq.length] }.sort_by { |k, v| [-v, k] }.first(20).to_h,
  "facts_by_dimension_count" => facts.map { |f| [f[:key], cur_rels.select { |r| r[:child][:id] == f[:id] }.map { |r| r[:parent][:key] }.uniq.length] }.sort_by { |k, v| [-v, k] }.to_h,
  "layer_edges" => layer_edges.sort_by { |k, v| -v }.map { |(a, b), v| { "from" => a, "to" => b, "edges" => v } },
  "nodes_by_layer" => nodes.values.group_by { |n| n[:layer] }.transform_values(&:length).sort.to_h,
  "forward_edges" => fwd.values.sum, "non_forward_edges" => non_fwd,
  "location_edge_pairs" => loc_edges.length, "total_edges" => loc_edges.values.sum,
  "data_product_objects" => dp_rows.length,
  "data_product_objects_by_location" => dp_rows.group_by { |r| r["location"] }.transform_values(&:length)
}
File.write(File.join(OUT, "model_summary.json"), JSON.pretty_generate(summary))
puts JSON.pretty_generate(summary)
