require_relative "../lib"
nodes = load_nodes; v = nodes.values
edges = v.flat_map { |n| n.deps.map { |d| [d, n.key] } }.reject { |a, b| a == b }.uniq
puts "self graph deps: #{v.count { |n| n.deps.include?(n.key) }}"
puts "dim25 -> transform #{edges.count { |a, b| nodes[a].dim? && nodes[a].layer == 'Curated' && nodes[b].layer == 'Transform' }}; dim25 table only #{edges.count { |a, b| nodes[a].dim? && nodes[a].mat == 'table' && nodes[b].layer == 'Transform' }}; into fact-transform (TRANSFORM_FACT*) #{edges.count { |a, b| dimlike?(nodes[a]) && nodes[b].name =~ /FACT/ && nodes[b].layer == 'Transform' }}"
hidden = v.flat_map { |n| n.joins.join("\n").scan(/ref_no_link\(\s*['"]([^'"]+)['"]\s*,\s*['"]([^'"]+)['"]/).map { |l, nm| ["#{l}.#{nm}", n.key] } }.uniq
selfh = hidden.select { |a, b| a == b }; hid = hidden.reject { |a, b| a == b }
puts "hidden total #{hidden.length} self #{selfh.length} nonself #{hid.length} new #{hid.count { |e| !edges.include?(e) }} missing #{hid.count { |a, _| !nodes[a] }}"
puts "missing targets: #{hid.select { |a, _| !nodes[a] }.map(&:first).uniq.inspect}"
def scc(keys, adj)
  idx = {}; low = {}; st = []; on = {}; out = []; i = 0
  keys.each do |s|
    next if idx[s]
    stack = [[s, 0]]; idx[s] = low[s] = i; i += 1; st << s; on[s] = true
    until stack.empty?
      n, pi = stack.last; ch = adj[n] || []
      if pi < ch.length
        stack.last[1] += 1; c = ch[pi]
        if !idx[c] then idx[c] = low[c] = i; i += 1; st << c; on[c] = true; stack << [c, 0]
        elsif on[c] then low[n] = [low[n], idx[c]].min end
      else
        stack.pop; (p = stack.last) && (low[p[0]] = [low[p[0]], low[n]].min)
        if low[n] == idx[n] then comp = []; loop { w = st.pop; on[w] = false; comp << w; break if w == n }; out << comp if comp.length > 1 end
      end
    end
  end
  out
end
adj = Hash.new { |h, k| h[k] = [] }; edges.each { |a, b| adj[a] << b }
c1 = scc(nodes.keys, adj); puts "graph cycles (SCC>1): #{c1.length} #{c1.map(&:length).inspect}"; c1.first(5).each { |c| puts "  " + c.join(" <-> ") }
adj2 = Hash.new { |h, k| h[k] = [] }; (edges + hid.select { |a, _| nodes[a] }).uniq.each { |a, b| adj2[a] << b }
c2 = scc(nodes.keys, adj2); puts "graph+hidden cycles: #{c2.length} #{c2.map(&:length).inspect}"; c2.first(12).each { |c| puts "  " + c.first(8).join(" <-> ") + (c.length > 8 ? " ... (#{c.length})" : "") }
strip = lambda { |s| s.to_s.gsub(/\/\*.*?\*\//m, "").lines.map { |l| l.sub(/--.*$/, "") }.join.strip }
pre = v.select { |n| strip.(n.cfg['preSQL']) != '' }; post = v.select { |n| strip.(n.cfg['postSQL']) != '' }
verbs = lambda { |s| strip.(s).split(";").map { |x| x.strip.split(/\s+/).first.to_s.upcase }.reject(&:empty?).uniq.sort.join("+") }
puts "pre with statements #{pre.length}: #{freq(pre.map { |n| verbs.(n.cfg['preSQL']) }).inspect}"
puts "post with statements #{post.length}: #{freq(post.map { |n| verbs.(n.cfg['postSQL']) }).inspect}"
puts "pre by layer #{freq(pre.map(&:layer)).inspect} post by layer #{freq(post.map(&:layer)).inspect}"
puts "roots (no deps, not source): #{v.count { |n| n.sql != 'Source' && n.deps.empty? }}; leaves #{(nodes.keys - edges.map(&:first)).length}; sources unused #{v.count { |n| n.sql == 'Source' && !edges.any? { |a, _| a == n.key } }}"
sg = Dir.glob(File.join(ROOT, "subgraphs", "*.yml")).map { |f| YAML.load_file(f) }; puts "subgraph keys #{sg.first.keys.inspect}"; puts sg.first.to_yaml[0, 500]
ids = v.map(&:id); puts "node id sample #{ids.first(2).inspect}"
