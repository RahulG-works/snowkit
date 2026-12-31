require_relative "../lib"
nodes = load_nodes
hist = %w[CURATED_CUSTOMER.DIM_ELECTRICITY_CONNECTION CURATED_DEFAULT.DIM_FIBRE_BOX CURATED_DEFAULT.DIM_ICP_VECTOR_HISTORY CURATED_DEFAULT.DIM_ICP_REGISTRY_HISTORY CURATED_DEFAULT.DIM_NETWORK_ASSET_CHARACTERISTICS CURATED_SMARTMETER.DIMICPREGISTRY CURATED_SMARTMETER.DIMNETWORKICP]
raw = {}; nodes.each_value { |n| raw[n.key] = File.read(File.join(ROOT, "nodes", n.file)) }
hist.each do |h|
  loc, nm = h.split(".")
  puts "\n######## #{h}"
  users = nodes.values.select { |n| n.key != h && raw[n.key] =~ /['"]#{loc}['"]\s*,\s*['"]#{nm}['"]/ }
  users.each do |u|
    js = u.joins.join("\n")
    # find join clause for this dim
    seg = js.split(/(?=\b(?:LEFT|INNER|RIGHT|FULL|CROSS)?\s*(?:OUTER\s+)?JOIN\b)|(?=\bFROM\b)|(?=\bWHERE\b)|(?=\bQUALIFY\b)/i).select { |s| s =~ /'#{nm}'/ }
    inref = raw[u.key] =~ /ref_no_link\(\s*['"]#{loc}['"]\s*,\s*['"]#{nm}['"]/ ? " [ref_no_link]" : ""
    puts "- #{u.key} [#{u.sql}]#{inref} graphdep=#{u.deps.include?(h)}"
    seg.first(3).each { |s| puts "    #{s.gsub(/\s+/, ' ').strip[0, 520]}" }
    w = js[/\bWHERE\b.*\z/im]; puts "    WHERE: #{w.gsub(/\s+/, ' ')[0, 260]}" if w && w =~ /CURRENT|START_DATE|END_DATE|VALID|EFFECTIVE/i
  end
end
