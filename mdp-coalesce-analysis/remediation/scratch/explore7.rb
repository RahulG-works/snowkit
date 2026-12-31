require_relative "../lib"
nodes = load_nodes; ix = col_index(nodes)
fm = CSV.read("../methodology-review/fact_mappings.csv", headers: true)
dims = nodes.values.select { |n| dimlike?(n) }
keyname = Hash.new { |h, k| h[k] = [] }
dims.select(&:dim?).each { |d| (d.sk.empty? ? d.colnames.grep(/KEY\z/i).first(1) : d.sk).each { |k| keyname[norm(k)] << [d, k] } }
stats = Hash.new(0); out = []
fm.each do |r|
  f = nodes[r["fact"]]; hits = trace_to_dim(f, r["column"], ix).select { |d, c, _| keycol?(d, c) }
  nm = keyname[norm(r["column"])]
  res = if !hits.empty? then h = hits.min_by { |x| x[2] }; ["lineage", h[0].key, h[1], hits.map { |x| "#{x[0].key}.#{x[1]}" }.uniq]
        elsif nm.length == 1 then ["name_match", nm[0][0].key, nm[0][1], []]
        else p0 = nodes[r["inferred_parent"]]; ["prior_mapping", p0.key, (p0.sk.first || p0.colnames.grep(/KEY\z/i).first), []] end
  agree = res[1] == r["inferred_parent"]
  stats[[res[0], agree]] += 1
  out << [r["fact"], r["column"], r["inferred_parent"], *res[0, 3], res[3].length] unless agree
end
p stats; out.each { |o| puts o.join(" | ") }
