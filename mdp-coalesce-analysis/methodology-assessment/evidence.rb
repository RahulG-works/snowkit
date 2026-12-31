#!/usr/bin/env ruby
# Read-only evidence gathering for the Inmon / Kimball / Data Vault assessment.
require "csv"; require "json"; require "yaml"; require "set"
BASE = File.expand_path("..", __dir__)
ROOT = File.join(BASE, "extracted/mdp-coalesce-repo-main")
def layer(loc)
  case loc when /\ARAW_|\ALEGACY_/ then "Raw" when /\AENRICHED_/ then "Enriched" when /\ATRANSFORM_/ then "Transform"
  when /\ACURATED_/ then "Curated" when /\ADP_/ then "DataProduct" else "Other" end
end
ev = {}
nodes = {}
Dir.glob(File.join(ROOT, "nodes", "*.yml")).sort.each do |f|
  y = YAML.load_file(f); op = y["operation"]; cfg = op["config"] || {}
  cols = (op.dig("metadata", "columns") || [])
  sm = (op.dig("metadata", "sourceMapping") || [])
  n = { key: "#{op["locationName"]}.#{op["name"]}", loc: op["locationName"].to_s, name: op["name"].to_s, layer: layer(op["locationName"].to_s),
        sql: op["type"] == "sourceInput" ? "Source" : op["sqlType"].to_s, mat: op["materializationType"].to_s, desc: op["description"].to_s.strip,
        cfg: cfg, cols: cols, deps: sm.flat_map { |s| (s["dependencies"] || []).map { |d| "#{d["locationName"]}.#{d["nodeName"]}" } }.uniq,
        joins: sm.map { |s| s["join"].to_s + s["customSQL"].to_s }.join("\n") }
  nodes[n[:key]] = n
end
L = %w[Raw Enriched Transform Curated DataProduct]
by = ->(l) { nodes.values.select { |n| n[:layer] == l } }
pct = ->(a, b) { b.zero? ? 0 : (100.0 * a / b).round(1) }
colname = ->(n, re) { n[:cols].any? { |c| c["name"].to_s =~ re } }

ev["nodes_by_layer"] = L.map { |l| [l, by.call(l).length] }.to_h
ev["types_by_layer"] = L.map { |l| [l, by.call(l).group_by { |n| "#{n[:sql]}/#{n[:mat]}" }.map { |k, v| [k, v.length] }.sort_by { |_, v| -v }.to_h] }.to_h
# Data Vault structural signals
ev["dv_named_nodes"] = nodes.values.count { |n| n[:name] =~ /\A(HUB|LNK|LINK|SAT|PIT|BRIDGE)_/i }
ev["dv_named_list"] = nodes.values.select { |n| n[:name] =~ /\A(HUB|LNK|LINK|SAT|PIT|BRIDGE)_/i }.map { |n| n[:key] }
ev["hash_columns"] = nodes.values.sum { |n| n[:cols].count { |c| c["name"].to_s =~ /HASH|_HK\z|_HASHKEY|HASHDIFF/i } }
ev["hash_column_nodes"] = nodes.values.select { |n| colname.call(n, /HASH|_HK\z|_HASHKEY|HASHDIFF/i) }.map { |n| n[:key] }.first(12)
ev["hashdetails_columns"] = nodes.values.sum { |n| n[:cols].count { |c| c["hashDetails"] || c["hashedColumns"] } }
# audit / record-source columns by layer
rs = /RECORD_SOURCE|SOURCE_SYSTEM|SOURCE_NAME|SRC_SYSTEM|SOURCE_FILE|FILE_NAME|SYS_FL_NM/i
ld = /LOAD_DATE|LOAD_TS|LOAD_TIME|SYSTEM_CREATE_DATE|ROW_CREATE|SYS_LD_TS|INSERT_DATE|_LOADED_AT|HVR_CHANGE_TIME|HVR_CAP_TIME|INGEST/i
ev["record_source_col_nodes_pct"] = L.map { |l| ns = by.call(l); [l, pct.call(ns.count { |n| colname.call(n, rs) }, ns.length)] }.to_h
ev["load_date_col_nodes_pct"] = L.map { |l| ns = by.call(l); [l, pct.call(ns.count { |n| colname.call(n, ld) || n[:cols].any? { |c| c["isSystemCreateDate"] == true } }, ns.length)] }.to_h
ev["hvr_cdc_nodes"] = L.map { |l| [l, by.call(l).count { |n| n[:name] =~ /CDC/i || colname.call(n, /\AHVR_/i) }] }.to_h
ev["hvr_columns_sample"] = nodes.values.flat_map { |n| n[:cols].map { |c| c["name"].to_s }.select { |x| x =~ /\AHVR_/i } }.group_by { |x| x }.map { |k, v| [k, v.length] }.sort_by { |_, v| -v }.first(8).to_h
ev["soft_delete_col_nodes"] = L.map { |l| [l, by.call(l).count { |n| colname.call(n, /IS_DELETED|DELETED_FLAG|DELETE_FLAG|_DELETED\z|HVR_OP|OP_TYPE|IS_ACTIVE_FLAG|IS_CURRENT/i) }] }.to_h
# history
ev["change_tracking_nodes"] = L.map { |l| [l, by.call(l).count { |n| n[:cols].any? { |c| c["isChangeTracking"] == true } }] }.to_h
ev["system_version_nodes"] = L.map { |l| [l, by.call(l).count { |n| n[:cols].any? { |c| c["isSystemVersion"] == true || c["isSystemCurrentFlag"] == true } }] }.to_h
ev["effective_date_col_nodes"] = L.map { |l| [l, by.call(l).count { |n| colname.call(n, /EFFECTIVE_(START|END|FROM|TO)|VALID_(FROM|TO)|SYSTEM_START_DATE|SYSTEM_END_DATE/i) }] }.to_h
ev["bk_flagged_nodes"] = L.map { |l| [l, by.call(l).count { |n| n[:cols].any? { |c| c["isBusinessKey"] == true } }] }.to_h
# enriched layer character
enr = by.call("Enriched")
ev["enriched_persistent_stage"] = enr.count { |n| n[:sql] == "30" }
ev["enriched_ps_with_bk"] = enr.count { |n| n[:sql] == "30" && n[:cols].any? { |c| c["isBusinessKey"] == true } }
ev["enriched_ps_with_change_tracking"] = enr.count { |n| n[:sql] == "30" && n[:cols].any? { |c| c["isChangeTracking"] == true } }
ev["enriched_single_source_pct"] = pct.call(enr.count { |n| n[:deps].length <= 1 }, enr.length)
ev["enriched_name_prefixes"] = enr.map { |n| n[:name].split("_")[0, 2].join("_") }.group_by { |x| x }.map { |k, v| [k, v.length] }.sort_by { |_, v| -v }.first(12).to_h
ev["config_keys_enriched_ps"] = enr.select { |n| n[:sql] == "30" }.flat_map { |n| n[:cfg].keys }.group_by { |x| x }.map { |k, v| [k, v.length] }.sort_by { |_, v| -v }.first(25).to_h
# transform layer naming
tr = by.call("Transform")
ev["transform_named_for_dim"] = tr.count { |n| n[:name] =~ /\ATRANSFORM_DIM/i }
ev["transform_named_for_fact"] = tr.count { |n| n[:name] =~ /\ATRANSFORM_FACT/i }
ev["transform_other"] = tr.length - ev["transform_named_for_dim"] - ev["transform_named_for_fact"]
ev["transform_types"] = tr.group_by { |n| "#{n[:sql]}/#{n[:mat]}" }.map { |k, v| [k, v.length] }.to_h
# curated
cur = by.call("Curated"); dims = cur.select { |n| n[:sql] == "25" }; facts = cur.select { |n| %w[26 56].include?(n[:sql]) }
ev["dim_mat"] = dims.group_by { |n| n[:mat] }.map { |k, v| [k, v.length] }.to_h
ev["fact_mat"] = facts.group_by { |n| n[:mat] }.map { |k, v| [k, v.length] }.to_h
ev["dims_with_flagged_sk"] = dims.count { |n| n[:cols].any? { |c| c["isSurrogateKey"] == true } }
ev["dims_with_bk"] = dims.count { |n| n[:cols].any? { |c| c["isBusinessKey"] == true } }
ev["dims_with_change_tracking"] = dims.select { |n| n[:cols].any? { |c| c["isChangeTracking"] == true } }.map { |n| n[:name] }
ev["dims_with_system_version_cols"] = dims.select { |n| n[:cols].any? { |c| c["isSystemVersion"] == true } }.map { |n| n[:name] }
ev["dims_with_create_update_audit"] = dims.count { |n| n[:cols].any? { |c| c["isSystemCreateDate"] == true } && n[:cols].any? { |c| c["isSystemUpdateDate"] == true } }
ev["facts_with_create_audit"] = facts.count { |n| n[:cols].any? { |c| c["isSystemCreateDate"] == true } || colname.call(n, /SYSTEM_CREATE_DATE|ROW_CREATE/i) }
ev["dim_config_zero_key"] = dims.group_by { |n| n[:cfg]["insertZeroKey"].inspect }.map { |k, v| [k, v.length] }.to_h
ev["dim_cfg_keys"] = dims.flat_map { |n| n[:cfg].keys }.group_by { |x| x }.map { |k, v| [k, v.length] }.sort_by { |_, v| -v }.first(30).to_h
ev["fact_cfg_keys"] = facts.flat_map { |n| n[:cfg].keys }.group_by { |x| x }.map { |k, v| [k, v.length] }.sort_by { |_, v| -v }.first(30).to_h
ev["dims_with_description"] = dims.count { |n| !n[:desc].empty? }; ev["facts_with_description"] = facts.count { |n| !n[:desc].empty? }
dc = dims.flat_map { |n| n[:cols] }; fc = facts.flat_map { |n| n[:cols] }
ev["dim_cols_described_pct"] = pct.call(dc.count { |c| !c["description"].to_s.strip.empty? }, dc.length)
ev["fact_cols_described_pct"] = pct.call(fc.count { |c| !c["description"].to_s.strip.empty? }, fc.length)
ev["fact_desc_mentions_grain"] = facts.count { |n| n[:desc] =~ /grain|one row per|each row/i }
ev["curated_dim_named_views"] = cur.select { |n| n[:sql] == "32" && n[:name] =~ /\ADIM/i }.map { |n| n[:name] }
ev["curated_fact_named_views"] = cur.select { |n| n[:sql] == "32" && n[:name] =~ /\AFACT/i }.map { |n| n[:name] }
ev["curated_other_nonstar"] = cur.reject { |n| %w[25 26 56].include?(n[:sql]) || n[:name] =~ /\A(DIM|FACT)/i }.map { |n| n[:name] }.length
ev["curated_report_named"] = cur.count { |n| n[:name] =~ /REPORT|_OUTPUT|ANALYTICAL|SUMMARY/i }
factkeys = facts.map { |n| n[:key] }.to_set; dimkeys = dims.map { |n| n[:key] }.to_set
ev["facts_reading_facts_directly"] = facts.select { |n| n[:deps].any? { |d| factkeys.include?(d) } }.map { |n| n[:name] }
ev["dims_reading_facts_directly"] = dims.select { |n| n[:deps].any? { |d| factkeys.include?(d) } }.map { |n| n[:name] }
ev["dims_reading_dims_directly"] = dims.select { |n| n[:deps].any? { |d| dimkeys.include?(d) } }.map { |n| n[:name] }
# measures in facts
numre = /\A(NUMBER|DECIMAL|NUMERIC|FLOAT|DOUBLE|INT|INTEGER|BIGINT|REAL)/i
ev["facts_measure_stats"] = facts.map { |n| n[:cols].count { |c| c["dataType"].to_s =~ numre && c["name"].to_s !~ /KEY\z|_ID\z|NUMBER\z|_CODE\z|YEAR\z|FLAG\z/i } }.sort
ev["facts_without_numeric_measure"] = facts.select { |n| n[:cols].none? { |c| c["dataType"].to_s =~ numre && c["name"].to_s !~ /KEY\z|_ID\z|_CODE\z|YEAR\z|FLAG\z|_NUMBER\z/i } }.map { |n| n[:name] }
ev["fact_names_snapshot_summary"] = facts.select { |n| n[:name] =~ /SUMMARY|SNAPSHOT|DAILY|MONTH|BALANCE|STOCK/i }.map { |n| n[:name] }
# unknown-member handling in transform layer
ev["coalesce_zero_key_transforms"] = nodes.values.sum { |n| n[:cols].count { |c| c["name"].to_s =~ /KEY\z/i && (c["sourceColumnReferences"] || []).any? { |s| s["transform"].to_s =~ /(COALESCE|IFNULL|NVL)\s*\(.*,\s*(0|-1|'0'|'-1')\s*\)/im } } }
ev["ref_no_link_nodes"] = nodes.values.count { |n| n[:joins] =~ /ref_no_link/ }
# tests
ev["nodes_with_active_column_tests"] = L.map { |l| [l, by.call(l).count { |n| n[:cols].any? { |c| (c["appliedColumnTests"] || {}).values.any? { |v| v == true } } }] }.to_h
ev["nodes_with_node_tests"] = L.map { |l| [l, by.call(l).count { |n| (nodes[n[:key]][:cfg]["testsEnabled"] == true) }] }.to_h
ev["nullable_false_cols_pct"] = L.map { |l| cs = by.call(l).flat_map { |n| n[:cols] }; [l, pct.call(cs.count { |c| c["nullable"] == false }, cs.length)] }.to_h
ev["dim_sk_not_null"] = dims.count { |n| n[:cols].any? { |c| c["isSurrogateKey"] == true && c["nullable"] == false } }
# data products
dp = by.call("DataProduct")
ev["dp_named_dim"] = dp.count { |n| n[:name] =~ /\ADIM/i }; ev["dp_named_fact"] = dp.count { |n| n[:name] =~ /\AFACT/i }
ev["dp_other"] = dp.length - ev["dp_named_dim"] - ev["dp_named_fact"]
ev["dp_direct_from_layer"] = dp.flat_map { |n| n[:deps].map { |d| nodes[d] ? nodes[d][:layer] : "missing" } }.group_by { |x| x }.map { |k, v| [k, v.length] }.to_h
ev["dp_mat"] = dp.group_by { |n| n[:mat] }.map { |k, v| [k, v.length] }.to_h
# governance
ev["classification_pct"] = L.map { |l| ns = by.call(l); [l, pct.call(ns.count { |n| !n[:cfg]["dataClassification"].to_s.strip.empty? }, ns.length)] }.to_h
ev["domain_values_curated"] = cur.group_by { |n| n[:cfg]["dataDomain"].to_s.delete('"') }.map { |k, v| [k, v.length] }.to_h
ev["retention_values_curated"] = cur.group_by { |n| n[:cfg]["retentionPolicy"].to_s.delete('"') }.map { |k, v| [k, v.length] }.sort_by { |_, v| -v }.first(8).to_h
ev["node_desc_pct"] = L.map { |l| ns = by.call(l); [l, pct.call(ns.count { |n| !n[:desc].empty? }, ns.length)] }.to_h
# multi-source integration and conformance (from data-model outputs)
lin = CSV.read(File.join(BASE, "data-model/entity_lineage.csv"), headers: true)
ev["dims_multi_source"] = lin.count { |r| r["entity_type"] == "Dimension" && r["source_locations"].to_s.split("; ").length >= 2 }
ev["facts_multi_source"] = lin.count { |r| r["entity_type"] != "Dimension" && r["source_locations"].to_s.split("; ").length >= 2 }
rel = CSV.read(File.join(BASE, "data-model/model_relationships.csv"), headers: true).select { |r| r["child_layer"] == "Curated" && r["child_entity_type"].start_with?("Fact") }
xloc = rel.group_by { |r| "#{r["parent_location"]}.#{r["parent_dimension"]}" }.map { |k, v| [k, v.map { |r| r["child_location"] }.uniq.length, v.map { |r| r["child_entity"] }.uniq.length] }
ev["dims_used_by_facts_in_2plus_locations"] = xloc.select { |_, l, _| l >= 2 }.map { |k, l, f| "#{k.split(".").last} (#{l} locations, #{f} facts)" }
ev["dims_used_by_2plus_facts"] = xloc.count { |_, _, f| f >= 2 }
ev["dims_used_by_exactly_1_fact"] = xloc.count { |_, _, f| f == 1 }
ev["facts_with_date_or_month_dim"] = rel.select { |r| r["parent_dimension"] =~ /DIM_DATE|DIM_MONTH|DIM_FISCAL_PERIOD/ }.map { |r| r["child_entity"] }.uniq.length
File.write(File.join(BASE, "methodology-assessment/evidence.json"), JSON.pretty_generate(ev))
puts JSON.pretty_generate(ev)
