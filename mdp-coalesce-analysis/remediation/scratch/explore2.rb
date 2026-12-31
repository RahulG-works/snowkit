require_relative "../lib"
nodes = load_nodes
rev = Hash.new { |h, k| h[k] = [] }; nodes.each_value { |n| n.deps.each { |d| rev[d] << n.key } }
puts "=== no-BK facts load config"
%w[CURATED_DEFAULT.FACT_DISTRIBUTED_GENERATION_EVENT CURATED_DEFAULT.FACT_MATERIAL_DOCUMENTS CURATED_SAFETY.FACT_HSE_STATISTICS].each do |k|
  n = nodes[k]; puts k, "  cfg=#{n.cfg.reject { |kk, _| kk =~ /Tagging|Classification|Domain|Retention/ }.inspect[0, 400]}", "  deps=#{n.deps.inspect}", "  join=#{n.joins.join(' | ')[0, 300]}", "  cols=#{n.colnames.join(', ')[0, 500]}"
  up = nodes[n.deps.first]; puts "  upstream #{up.key} sql=#{up.sql} trunc=#{up.cfg["truncateBefore"].inspect} bk=#{up.bk.inspect} join=#{up.joins.join(' | ').gsub(/\s+/, ' ')[0, 400]}" if up
end
puts "=== fact template insert branch"
t = File.read(File.join(ROOT, "nodeTypes/Fact-26/run.sql.j2")); i = t.index("has_business_key"); puts t[i, 300]; j = t.index("Insert ' + source.name"); puts t[j - 100, 700]
puts "=== history candidates (curated)"
vers = /\ASYSTEM_(VERSION|CURRENT_FLAG|START_DATE|END_DATE)\z|EFFECTIVE_(START|END|FROM|TO)|VALID_?(FROM|TO)|IS_CURRENT|CURRENT_FLAG|ROW_(START|END)|EXPIR/i
nodes.values.select { |n| n.layer == "Curated" }.each do |n|
  v = n.colnames.grep(vers); next if v.empty? && n.ct.empty?
  puts "#{n.key} [#{n.sql}/#{n.mat}] bk=#{n.bk.join(',')} sk=#{n.sk.join(',')} ct=#{n.ct.length} ver=#{v.join(',')} consumers=#{rev[n.key].length}"
end
