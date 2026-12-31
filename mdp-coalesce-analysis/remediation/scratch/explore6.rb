require_relative "../lib"
nodes = load_nodes
d = nodes["CURATED_DEFAULT.DIM_ICP"]; puts d.cfg.reject { |k, _| k =~ /Tagging/ }.inspect[0, 700]
puts d.cols.first.reject { |k, _| k =~ /sourceColumnReferences|appliedColumnTests/ }.inspect[0, 600]
# zero key config
keys = Hash.new(0); nodes.values.select { |n| n.layer == "Curated" && n.dim? }.each { |n| n.cfg.each { |k, v| keys["#{k}=#{v.inspect[0, 30]}"] += 1 if k =~ /zero|default|unknown/i } }; p keys
# history column datatypes
%w[CURATED_CUSTOMER.DIM_ELECTRICITY_CONNECTION CURATED_DEFAULT.DIM_FIBRE_BOX CURATED_DEFAULT.DIM_ICP_VECTOR_HISTORY CURATED_DEFAULT.DIM_ICP_REGISTRY_HISTORY CURATED_DEFAULT.DIM_NETWORK_ASSET_CHARACTERISTICS CURATED_SMARTMETER.DIMICPREGISTRY CURATED_SMARTMETER.DIMNETWORKICP].each do |k|
  n = nodes[k]; puts k; n.cols.select { |c| c["name"] =~ /SYSTEM_(VERSION|CURRENT|START|END)|EFFECTIVE_(START|END)|IS_CURRENT_FLAG|ROWVALID|NDSROWVALID|ROWISCURRENT|NDSROWVERSION|KEY\z|\AICP\z|ICP_?NUMBER\z/i }.each { |c| puts "   #{c["name"]} #{c["dataType"]} null=#{c["nullable"]} default=#{c["defaultValue"].inspect}" }
end
# fact mappings parents w/o SK
fm = CSV.read("../methodology-review/fact_mappings.csv", headers: true)
par = fm.map { |r| r["inferred_parent"] }.uniq
puts "parents=#{par.length} missing=#{par.reject { |p| nodes[p] }.inspect}"
par.each { |p| n = nodes[p]; next unless n; puts "noSK parent #{p} [#{n.sql}/#{n.mat}] bk=#{n.bk.inspect} keycols=#{n.colnames.grep(/KEY\z/i).first(6).inspect} deps=#{n.deps.first(2).inspect}" if n.sk.empty? }
p freq(fm.map { |r| [r["original_basis"], r["revised"]] })
mr = CSV.read("../data-model/model_relationships.csv", headers: true); cur = mr.select { |r| r["child_layer"] == "Curated" && r["child_entity_type"] == "Fact" }
puts "model rel curated fact rows=#{cur.length}"
h = {}; cur.each { |r| h[["#{r["child_location"]}.#{r["child_entity"]}", r["child_column"]]] = ["#{r["parent_location"]}.#{r["parent_dimension"]}", r["parent_key_column"]] }
diff = fm.select { |r| x = h[[r["fact"], r["column"]]]; x.nil? || x[0] != r["inferred_parent"] }
puts "fm rows not matching model rel: #{diff.length}"; diff.first(12).each { |r| puts "  #{r.to_h.values.join(' | ')} :: model=#{h[[r["fact"], r["column"]]].inspect}" }
p freq(cur.map { |r| r["parent_key_column"] == r["child_column"] ? "same-name" : "diff" })
