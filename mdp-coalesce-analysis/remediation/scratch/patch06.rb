s = File.read(File.expand_path("../gen06.rb", __dir__))
s.sub!(%q|[k \|\| [], k ? nil : "subgraph not found: #{sg.strip}", %(tag:"coalesce_subgraph/#{sg.strip}")]|, %q|[k \|\| [], k ? nil : "subgraph not found: #{sg.strip}", %(tag:"#{sgtag.(sg.strip)}")]|) or abort "a"
s.sub!(%q|term = lambda do \|body\||, %q|sgtag = lambda { \|name\| "coalesce_subgraph/" + name.downcase.gsub(/[^a-z0-9_.-]+/, "_")[0, 63] }
term = lambda do \|body\||) or abort "b"
s.sub!(%q|# ---- per-node migration inventory ----|, %q|sgrows = []; Dir.glob(File.join(ROOT, "subgraphs", "*.yml")).sort.each { \|f\| y = YAML.load_file(f); (y["steps"] \|\| []).map { \|i\| byid[i] }.compact.sort_by(&:key).each { \|n\| sgrows << [y["name"], sgtag.(y["name"].to_s), n.key, akey.(n)] } }
write_csv(File.join(pdir("06"), "subgraph_membership.csv"), %w[subgraph dagster_tag_key node asset_key], sgrows)
deprows = edges.sort.map { \|a, b\| [akey.(nodes[a]), akey.(nodes[b]), a, b, "Coalesce graph"] } + hrows.select { \|r\| r[5] == "hidden upstream dependency" }.map { \|r\| [akey.(nodes[r[3]]), akey.(nodes[r[0]]), r[3], r[0], "ref_no_link (hidden upstream)"] }
write_csv(File.join(pdir("06"), "asset_dependencies.csv"), %w[upstream_asset_key downstream_asset_key upstream_node downstream_node basis], deprows)
puts "deps #{deprows.length}; subgraph rows #{sgrows.length}; subgraphs #{sgrows.map(&:first).uniq.length}; tag collisions #{sgrows.map { \|r\| [r[0], r[1]] }.uniq.group_by(&:last).count { \|_, a\| a.length > 1 }}; max subgraphs per node #{sgrows.group_by { \|r\| r[2] }.values.map(&:length).max}; nodes in a subgraph #{sgrows.map { \|r\| r[2] }.uniq.length}"
# ---- per-node migration inventory ----|) or abort "c"
File.write(File.expand_path("../gen06.rb", __dir__), s)
