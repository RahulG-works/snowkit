require_relative "../lib"
nodes = load_nodes; ix = col_index(nodes)
%w[FACT_HALF_HOURLY_ESTIMATED_USAGE FACT_HALF_HOURLY_USAGE].each do |fn|
  f = nodes["CURATED_SMARTMETER.#{fn}"]
  puts fn, "deps=#{f.deps.inspect} bk=#{f.bk.inspect}"
  f.colnames.grep(/KEY/i).each do |c|
    h = trace_to_dim(f, c, ix); puts "  #{c}: #{h.map { |d, k, n| "#{d.key}.#{k}@#{n}" }.uniq.join(', ')}  | transform=#{f.transforms(c).join(';')[0, 80]}"
  end
end
# duplicate column ids across nodes
cnt = Hash.new(0); nodes.each_value { |n| n.cols.each { |c| r = c["columnReference"] || {}; cnt[[r["stepCounter"], r["columnCounter"]]] += 1 } }
puts "dup (node,col) ids: #{cnt.count { |_, v| v > 1 }}"
u = nodes["TRANSFORM_SMARTMETER.TRANSFORM_FACT_HALF_HOURLY_ESTIMATED_USAGE"]; puts u.colnames.grep(/KEY/i).map { |c| "#{c} <= #{u.transforms(c).join(';')[0, 90]}" }
