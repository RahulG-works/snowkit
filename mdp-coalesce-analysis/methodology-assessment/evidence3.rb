require "yaml"; require "json"
ROOT = File.expand_path("../extracted/mdp-coalesce-repo-main/nodes", __dir__)
ev = {}
enr = Dir.glob(File.join(ROOT, "ENRICHED_*.yml")).map { |f| YAML.load_file(f)["operation"] }
cdc = enr.select { |o| o["name"] =~ /_CDC_/ }; cur = enr.select { |o| o["name"] =~ /_CURRENT_/ }
cols = ->(o) { (o.dig("metadata", "columns") || []).map { |c| c["name"].to_s } }
cnt = ->(set) { h = Hash.new(0); set.each { |o| cols.call(o).select { |c| c =~ /HVR|DELET|VALID|EFFECTIVE|SYSTEM_|LOAD|RECORD_SOURCE|SOURCE_SYSTEM|CHANGE|CURRENT|VERSION|_OP\z/i }.each { |c| h[c] += 1 } }; h.sort_by { |_, v| -v }.first(14).to_h }
ev["cdc_nodes"] = cdc.length; ev["cdc_technical_cols"] = cnt.call(cdc)
ev["current_nodes"] = cur.length; ev["current_technical_cols"] = cnt.call(cur)
s = cdc.find { |o| o["name"] == "ENRICHED_SAP_CDC_LFB1" } || cdc.first
ev["sample_cdc"] = { "name" => s["name"], "sqlType" => s["sqlType"], "mat" => s["materializationType"], "cols_tail" => cols.call(s).last(8), "cfg" => (s["config"] || {}).select { |k, _| k =~ /truncate|insert|lag|refresh|record|where|filter/i } }
jt = s.dig("metadata", "sourceMapping", 0, "join", "joinCondition").to_s; ev["sample_cdc_join"] = jt[0, 500]
c2 = cur.find { |o| o["name"] == "ENRICHED_SAP_CURRENT_LFB1" } || cur.first
ev["sample_current"] = { "name" => c2["name"], "sqlType" => c2["sqlType"], "mat" => c2["materializationType"], "deps" => (c2.dig("metadata", "sourceMapping") || []).flat_map { |m| (m["dependencies"] || []).map { |d| d["nodeName"] } }, "join" => c2.dig("metadata", "sourceMapping", 0, "join", "joinCondition").to_s[0, 500] }
ev["current_reads_cdc"] = cur.count { |o| (o.dig("metadata", "sourceMapping") || []).any? { |m| (m["dependencies"] || []).any? { |d| d["nodeName"].to_s =~ /_CDC_/ } } }
ev["cdc_reads_raw"] = cdc.count { |o| (o.dig("metadata", "sourceMapping") || []).any? { |m| (m["dependencies"] || []).any? { |d| d["locationName"].to_s =~ /\ARAW_/ } } }
# curated facts: incremental config, and fact key nullability
cur_nodes = Dir.glob(File.join(ROOT, "CURATED_*.yml")).map { |f| YAML.load_file(f)["operation"] }
facts = cur_nodes.select { |o| %w[26 56].include?(o["sqlType"].to_s) }
dimkey = facts.map { |o| (o.dig("metadata", "columns") || []).select { |c| c["name"].to_s =~ /\ADIM_.*_KEY\z|_KEY\z/ } }
allk = dimkey.flatten; ev["fact_key_columns"] = allk.length; ev["fact_key_columns_not_null"] = allk.count { |c| c["nullable"] == false }
ev["fact_degenerate_like_cols"] = facts.map { |o| (o.dig("metadata", "columns") || []).count { |c| c["name"].to_s =~ /(_NUMBER|_ID|_CODE)\z/ } }.sort
dims = cur_nodes.select { |o| o["sqlType"].to_s == "25" }
ev["dim_column_count_stats"] = dims.map { |o| (o.dig("metadata", "columns") || []).length }.sort.values_at(0, dims.length / 2, -1)
ev["fact_column_count_stats"] = facts.map { |o| (o.dig("metadata", "columns") || []).length }.sort.values_at(0, facts.length / 2, -1)
ev["curated_data_domains"] = cur_nodes.map { |o| (o["config"] || {})["dataDomain"].to_s }.group_by { |x| x }.map { |k, v| [k, v.length] }.sort_by { |_, v| -v }.first(12).to_h
ev["curated_locations"] = cur_nodes.group_by { |o| o["locationName"] }.map { |k, v| [k, v.length] }.sort_by { |_, v| -v }.to_h
puts JSON.pretty_generate(ev); File.write(File.join(File.dirname(__FILE__), "evidence3.json"), JSON.pretty_generate(ev))
