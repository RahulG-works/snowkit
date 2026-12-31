require_relative "../lib"
nodes = load_nodes
cur = nodes.values.select { |n| n.layer == "Curated" }
named = 0; tot = 0; samples = []
cur.each do |n|
  it = (n.cfg.dig("dataRetentionPolicy", "items") || [])[0]; next unless it
  tot += 1; rc = it["retentionDateColumn"]; named += 1 if rc.is_a?(Hash) && rc["name"].to_s != ""
  samples << [n.key, it] if samples.length < 3
end
puts "policies=#{tot} with name=#{named}"; samples.each { |s| p s }
puts "domain/classification missing among curated with policy:"
miss = cur.select { |n| (n.cfg.dig("dataRetentionPolicy", "items") || [])[0] && (n.cfg["dataDomain"].to_s.empty? || n.cfg["dataClassification"].to_s.empty?) }
puts miss.length; p cur.first.cfg.keys
p freq(cur.map { |n| [n.cfg["dataDomain"].class, n.cfg["dataClassification"].class] })
t = File.read(File.join(ROOT, "nodeTypes/Dimension-25/run.sql.j2")); i = t.index("RETENTION_POLICY"); puts t[[i - 900, 0].max, 1400]
puts "jobs:"; Dir.glob(File.join(ROOT, "jobs/*.yml")).first(60).each { |f| d = YAML.load_file(f); puts "#{File.basename(f)} keys=#{d.keys.join(',')} #{d.to_s[0, 160]}" }
