require_relative "../lib"
nodes = load_nodes
puts "nodes=#{nodes.size}"
p freq(nodes.values.map { |n| [n.layer, n.sql, n.mat] })
p freq(nodes.values.map { |n| n.op["type"].to_s })
p "deployEnabled false: #{nodes.values.count { |n| n.op["deployEnabled"] == false }}"
p "presql: #{nodes.values.count { |n| !n.cfg["preSQL"].to_s.strip.empty? }} postsql: #{nodes.values.count { |n| !n.cfg["postSQL"].to_s.strip.empty? }}"
rnl = nodes.values.select { |n| n.joins.join =~ /ref_no_link/ }
p "ref_no_link nodes: #{rnl.size}"; p freq(rnl.map(&:layer))
selfref = rnl.select { |n| n.joins.join.scan(/ref_no_link\(\s*['"]([^'"]+)['"]\s*,\s*['"]([^'"]+)['"]/).any? { |l, m| "#{l}.#{m}" == n.key } }
p "self ref_no_link: #{selfref.size}", selfref.map(&:key).first(12)
p "cfg keys:", freq(nodes.values.flat_map { |n| n.cfg.keys }).first(40)
p "tests:", nodes.values.count { |n| (n.cfg["testsEnabled"] == true) }
p Dir.children(ROOT)
p Dir.children(File.join(ROOT, "macros")).first(10), Dir.children(File.join(ROOT, "packages")).first(10), Dir.children(File.join(ROOT, "environments"))
puts Dir.glob(File.join(ROOT, "jobs", "*.yml")).map { |f| y = YAML.load_file(f); "#{y["name"]} | #{y["includeSelector"].to_s[0, 150]} | EXC #{y["excludeSelector"].to_s[0, 60]}" }
