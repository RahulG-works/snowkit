require_relative "../lib"
nodes = load_nodes
f = nodes["CURATED_SMARTMETER.FACT_HALF_HOURLY_ESTIMATED_USAGE"]; u = nodes["TRANSFORM_SMARTMETER.TRANSFORM_FACT_HALF_HOURLY_ESTIMATED_USAGE"]
puts "fact id=#{f.id} sql=#{f.sql} overrideSQL=#{f.op["overrideSQL"].inspect} upstream id=#{u.id}"
f.cols.each { |c| s = (c["sourceColumnReferences"] || []).flat_map { |x| (x["columnReferences"] || []).map { |r| r["columnCounter"] } }; puts "FACT #{c["name"]} <- #{s.inspect} t=#{f.transforms(c["name"]).inspect}" if c["name"] =~ /KEY/ }
u.cols.each { |c| puts "TRF  #{c["name"]} id=#{c.dig("columnReference", "columnCounter")} step=#{c.dig("columnReference", "stepCounter")}" if c["name"] =~ /KEY/ }
# general scan: fact columns whose source column (by id) has a different name, across all curated facts
ix = col_index(nodes); n = 0
nodes.values.select { |x| x.layer == "Curated" && x.fact? }.each do |x|
  x.cols.each do |c|
    refs = (c["sourceColumnReferences"] || []); next unless refs.length == 1 && refs[0]["transform"].to_s.strip.empty?
    crs = refs[0]["columnReferences"] || []; next unless crs.length == 1
    tn, tc = ix[[crs[0]["stepCounter"], crs[0]["columnCounter"]]]; next unless tn
    if norm(tc["name"]) != norm(c["name"]) then n += 1; puts "MISMATCH #{x.key}.#{c["name"]} <- #{tn.key}.#{tc["name"]}" end
  end
end
puts "mismatches=#{n}"
