require_relative "../lib"
nodes = load_nodes
facts = nodes.values.select(&:fact?)
facts.sort_by(&:key).each do |f|
  keys = f.colnames.select { |c| c =~ /_KEY\z|KEY\z/ }
  puts "## #{f.key} [#{f.sql}] bk=#{f.bk.join(',')} trunc=#{f.cfg["truncateBefore"].inspect} pre=#{f.cfg["preSQL"].to_s.strip.gsub(/\s+/, ' ')[0, 90]}"
  puts "   desc: #{f.desc[0, 330]}"
  puts "   keys(#{keys.length}): #{keys.join(', ')[0, 420]}"
end
puts env_map["TAG"].inspect
