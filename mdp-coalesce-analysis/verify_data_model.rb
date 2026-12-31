#!/usr/bin/env ruby
# Cross-verifies the data-model outputs against (a) the inventory CSVs and (b) a fresh extraction of the original ZIP.
require "csv"; require "json"; require "yaml"; require "set"; require "digest"
BASE = ENV.fetch("MDP_ANALYSIS_BASE", File.expand_path(__dir__))
ROOT = ENV.fetch("MDP_MODEL_ROOT", File.join(BASE, "extracted/mdp-coalesce-repo-main"))
ZIP  = File.join(BASE, "mdp-coalesce-repo-main.zip")
DM = File.join(BASE, "data-model"); INV = File.join(BASE, "inventory")
checks = []
chk = ->(name, a, b) { checks << { "check" => name, "expected" => a, "actual" => b, "status" => a == b ? "PASS" : "FAIL" } }
ents = CSV.read(File.join(DM, "model_entities.csv"), headers: true)
rels = CSV.read(File.join(DM, "model_relationships.csv"), headers: true)
mcols = CSV.read(File.join(DM, "model_columns.csv"), headers: true)
inodes = CSV.read(File.join(INV, "nodes.csv"), headers: true)
icols = CSV.read(File.join(INV, "columns.csv"), headers: true)
ideps = CSV.read(File.join(INV, "dependencies.csv"), headers: true)
sum = JSON.parse(File.read(File.join(DM, "model_summary.json")))
chk.call("zip sha256", "279d4ea801b87d8b30dcc006c49277c4eb019997aea78961e92053c2a9e51797", Digest::SHA256.file(ZIP).hexdigest)
chk.call("node count vs inventory", inodes.length, sum["nodes"])
chk.call("column count vs inventory", icols.length, sum["columns"])
chk.call("unique dependency edges vs inventory", ideps.length, sum["total_edges"])
cur = inodes.select { |n| n["location"].start_with?("CURATED_") }
chk.call("curated entity count vs inventory", cur.length, ents.length)
chk.call("curated entity names vs inventory", cur.map { |n| "#{n["location"]}.#{n["name"]}" }.sort, ents.map { |e| "#{e["location"]}.#{e["entity"]}" }.sort)
inv_cc = cur.map { |n| ["#{n["location"]}.#{n["name"]}", n["column_count"].to_i] }.to_h
chk.call("curated column counts vs inventory", inv_cc, ents.map { |e| ["#{e["location"]}.#{e["entity"]}", e["column_count"].to_i] }.to_h)
chk.call("model column rows = sum of curated column counts", inv_cc.values.sum, mcols.length)
curset = inv_cc.keys.to_set
inv_sk = icols.select { |c| c["surrogate_key"] == "true" && curset.include?("#{c["location"]}.#{c["node_name"] || c["name"]}") }
sk_key = icols.headers.find { |h| h =~ /\Anode_?name\z|\Anode\z/ } || "node_name"
inv_sk_set = icols.select { |c| c["surrogate_key"] == "true" }.map { |c| "#{c["location"] || c["node_location"]}.#{c[sk_key]}.#{c["column_name"]}" }.to_set
mod_sk_set = mcols.select { |c| c["role"] == "surrogate_key" }.map { |c| "#{c["location"]}.#{c["entity"]}.#{c["column"]}" }.to_set
chk.call("curated surrogate-key columns are a subset of inventory surrogate keys", true, mod_sk_set.subset?(inv_sk_set))
chk.call("flagged surrogate keys on curated Dimension nodes", 109, mcols.count { |c| c["role"] == "surrogate_key" && c["entity_type"] == "Dimension" })
chk.call("inventory surrogate-key total", 141, inv_sk_set.length)
chk.call("inventory business-key total", 687, icols.count { |c| c["business_key"] == "true" })
chk.call("dimension count", 128, ents.count { |e| e["entity_type"] == "Dimension" })
chk.call("fact count (Fact + Fact - Looped Load)", 43, ents.count { |e| e["entity_type"].start_with?("Fact") })
# Every relationship endpoint exists; every parent key is a declared model key.
ekeys = ents.map { |e| ["#{e["location"]}.#{e["entity"]}", e] }.to_h
colset = mcols.map { |c| "#{c["location"]}.#{c["entity"]}.#{c["column"]}" }.to_set
bad = rels.reject { |r| e = ekeys["#{r["parent_location"]}.#{r["parent_dimension"]}"]; e && e["entity_type"] == "Dimension" && e["model_key"].split("; ").include?(r["parent_key_column"]) }
chk.call("relationship parents are dimensions with that model key", 0, bad.length)
badc = rels.select { |r| r["child_layer"] == "Curated" }.reject { |r| colset.include?("#{r["child_location"]}.#{r["child_entity"]}.#{r["child_column"]}") }
chk.call("curated relationship child columns exist", 0, badc.length)
chk.call("no self-references", 0, rels.count { |r| r["child_location"] == r["parent_location"] && r["child_entity"] == r["parent_dimension"] })
# Independent re-trace of every column_lineage relationship straight from YAML (different traversal: recursive DFS).
cols = {}; node_of = {}
Dir.glob(File.join(ROOT, "nodes", "*.yml")).each do |f|
  op = YAML.load_file(f)["operation"]; key = "#{op["locationName"]}.#{op["name"]}"
  (op.dig("metadata", "columns") || []).each do |c|
    id = [c.dig("columnReference", "stepCounter").to_s, c.dig("columnReference", "columnCounter").to_s]
    cols[id] = (c["sourceColumnReferences"] || []).flat_map { |s| (s["columnReferences"] || []).map { |r| [r["stepCounter"].to_s, r["columnCounter"].to_s] } }
    node_of["#{key}.#{c["name"]}"] ||= []; node_of["#{key}.#{c["name"]}"] << id
  end
end
reach = lambda do |from, target, seen|
  return true if from == target
  return false if seen.include?(from) || !cols[from]
  seen << from
  cols[from].any? { |s| reach.call(s, target, seen) }
end
lin = rels.select { |r| r["evidence"] == "column_lineage" }
fail_lin = lin.reject do |r|
  cs = node_of["#{r["child_location"]}.#{r["child_entity"]}.#{r["child_column"]}"] || []
  ps = node_of["#{r["parent_location"]}.#{r["parent_dimension"]}.#{r["parent_key_column"]}"] || []
  cs.any? { |c| ps.any? { |p| c != p && reach.call(c, p, Set.new) } }
end
chk.call("column_lineage relationships independently re-traced from YAML", 0, fail_lin.length)
chk.call("relationship rows match summary", sum["relationship_rows"], rels.length)
File.write(File.join(DM, "model_validation.json"), JSON.pretty_generate(checks))
checks.each { |c| puts "#{c["status"]}  #{c["check"]}#{c["status"] == "FAIL" ? "  expected=#{c["expected"].to_s[0, 120]} actual=#{c["actual"].to_s[0, 120]}" : ""}" }
puts "#{checks.count { |c| c["status"] == "PASS" }}/#{checks.length} PASS"
exit(checks.all? { |c| c["status"] == "PASS" } ? 0 : 1)
