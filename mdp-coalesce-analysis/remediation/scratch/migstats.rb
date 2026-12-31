require_relative "../lib"
nodes = load_nodes; v = nodes.values
puts "nodes #{v.length} sql=#{v.count { |n| n.op['type'] != 'sourceInput' }} source=#{v.count { |n| n.op['type'] == 'sourceInput' }}"
puts "by layer: #{freq(v.map(&:layer)).inspect}"
puts "by layer/sql/mat:"; freq(v.map { |n| [n.layer, n.sql, n.mat] }).each { |k, c| puts "  #{k.join(' / ')} = #{c}" }
puts "nodeTypes: #{Dir.children(File.join(ROOT, 'nodeTypes')).sort.join(', ')}"
edges = v.flat_map { |n| n.deps.map { |d| [d, n.key] } }.reject { |a, b| a == b }
puts "edges #{edges.length} missing-parents #{edges.count { |a, _| !nodes[a] }}"
puts "layer edges: #{freq(edges.select { |a, _| nodes[a] }.map { |a, b| [nodes[a].layer, nodes[b].layer] }).inspect}"
de = edges.select { |a, b| nodes[a] && dimlike?(nodes[a]) && nodes[b].layer == "Transform" }
puts "curated dim -> transform edges #{de.length}; distinct dims #{de.map(&:first).uniq.length}; distinct transforms #{de.map(&:last).uniq.length}"
cur_to_tr = edges.select { |a, b| nodes[a] && nodes[a].layer == "Curated" && nodes[b].layer == "Transform" }
puts "any curated -> transform edges #{cur_to_tr.length}"
rnl = v.select { |n| (n.joins.join("\n") + n.cols.flat_map { |c| (c['sourceColumnReferences'] || []).map { |s| s['transform'].to_s } }.join("\n")) =~ /ref_no_link/ }
rnlj = v.select { |n| n.joins.join("\n") =~ /ref_no_link/ }
selfr = rnlj.select { |n| n.joins.join("\n") =~ /ref_no_link\(\s*['"]#{n.loc}['"]\s*,\s*['"]#{n.name}['"]/ }
puts "ref_no_link nodes (join) #{rnlj.length} (join or transform) #{rnl.length}; self #{selfr.length}; by layer #{freq(rnlj.map(&:layer)).inspect}"
hidden = rnlj.flat_map { |n| n.joins.join("\n").scan(/ref_no_link\(\s*['"]([^'"]+)['"]\s*,\s*['"]([^'"]+)['"]/).map { |l, nm| ["#{l}.#{nm}", n.key] } }.uniq.reject { |a, b| a == b }
puts "hidden edges (distinct, non-self) #{hidden.length}; not already in graph #{hidden.count { |e| !edges.include?(e) }}; target missing from export #{hidden.count { |a, _| !nodes[a] }}"
pre = v.select { |n| n.cfg['preSQL'].to_s.strip != '' }; post = v.select { |n| n.cfg['postSQL'].to_s.strip != '' }
puts "preSQL #{pre.length} postSQL #{post.length}"
puts "preSQL verbs: #{freq(pre.map { |n| n.cfg['preSQL'].to_s.strip.split(/\s+/).first.to_s.upcase }).inspect}"
puts "postSQL verbs: #{freq(post.map { |n| n.cfg['postSQL'].to_s.strip.split(/\s+/).first.to_s.upcase }).inspect}"
dp = v.select { |n| n.layer == "DataProduct" }
puts "DP nodes #{dp.length}; reading Enriched directly #{dp.count { |n| n.deps.any? { |d| nodes[d] && nodes[d].layer == 'Enriched' } }}; reading Transform #{dp.count { |n| n.deps.any? { |d| nodes[d] && nodes[d].layer == 'Transform' } }}; reading Raw #{dp.count { |n| n.deps.any? { |d| nodes[d] && nodes[d].layer == 'Raw' } }}"
puts "type2 dims (ct>0) #{v.count { |n| n.dim? && n.ct.length > 0 }}; truncateBefore true #{v.count { |n| n.cfg['truncateBefore'] == true }}; testsEnabled #{v.count { |n| n.cfg['testsEnabled'] == true }}"
puts "dynamic tables: #{freq(v.select { |n| n.mat =~ /dynamic/i || n.sql.to_s =~ /\A(80|81|82)\z/ }.map { |n| [n.layer, n.sql, n.mat] }).inspect}"
puts "config keys top: #{freq(v.flat_map { |n| n.cfg.keys }).first(45).inspect}"
jobs = Dir.glob(File.join(ROOT, "jobs", "*.yml")).sort.map { |f| YAML.load_file(f) }
puts "jobs #{jobs.length}; keys #{jobs.first.keys.inspect} / #{(jobs.first['operation'] || {}).keys.inspect rescue ''}"
sel = jobs.map { |j| o = j['operation'] || j; [o['name'], o['includeSelector'].to_s, o['excludeSelector'].to_s] }
puts "with exclude #{sel.count { |s| s[2].strip != '' }}; subgraph sel #{sel.count { |s| s[1] =~ /subgraph/i }}; location sel #{sel.count { |s| s[1] =~ /location/i }}; plus op #{sel.count { |s| (s[1] + s[2]) =~ /\+/ }}; wildcard #{sel.count { |s| (s[1] + s[2]) =~ /\*/ }}; OR #{sel.count { |s| s[1] =~ /\bOR\b/ }}; AND #{sel.count { |s| s[1] =~ /\bAND\b/ }}"
sel.first(6).each { |s| puts "  #{s[0]} | #{s[1][0, 230]} | EXCL #{s[2][0, 120]}" }
locs = sel.flat_map { |s| (s[1] + " " + s[2]).scan(/location:\s*([A-Za-z0-9_]+)/).flatten }.uniq; known = v.map(&:loc).uniq
puts "selector locations not in nodes: #{(locs - known).inspect}"
puts "subgraphs #{Dir.glob(File.join(ROOT, 'subgraphs', '*.yml')).length}; envs #{Dir.children(File.join(ROOT, 'environments')).sort.inspect}; packages #{Dir.children(File.join(ROOT, 'packages')).sort.inspect}"
puts "locations #{v.map(&:loc).uniq.length}: #{freq(v.map(&:loc)).first(40).map { |k, c| "#{k}=#{c}" }.join(', ')}"
