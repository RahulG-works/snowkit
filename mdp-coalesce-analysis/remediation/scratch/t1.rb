require_relative "../checks"
nodes = load_nodes; cs = build_checks(nodes, env_map)
p freq(cs.map { |c| [c.pack, c.type, c.severity] }); puts cs.length
%w[DIM-0001 RI-0001 GRN-0001 HIS-0002 CNF-0001 RET-0001].each { |i| c = cs.find { |x| x.id == i }; puts "#{c.id} #{c.type} #{c.object}\n  #{c.sql}" }
d = nodes.values.select { |n| n.layer == "Curated" && n.dim? }; puts "dims without key col: #{d.select { |x| dim_keycol(x).nil? }.map(&:name).inspect}"
puts "unflagged with key: #{d.select { |x| x.sk.empty? && dim_keycol(x) }.map { |x| "#{x.name}:#{dim_keycol(x)}" }.inspect}"
%w[CURATED_SMARTMETER.DIMTRANSFORMER CURATED_DEFAULT.DIM_TRANSFORMER].each { |k| puts "#{k}: #{nodes[k].colnames.grep(/CODE|ASSET|_ID\z|ID\z/i).first(8).inspect}" }
ENVS.each { |e, f| begin; m = env_map(f); miss = nodes.values.select { |n| n.layer == "Curated" }.map(&:loc).uniq.reject { |l| m[l] }; puts "#{e}: missing=#{miss.inspect} cur=#{m["CURATED_DEFAULT"].inspect}"; rescue => x; puts "#{e}: #{x.message}"; end }
