require_relative "../checks"
nodes = load_nodes
%w[CURATED_DEFAULT.FACT_DISTRIBUTED_GENERATION_EVENT CURATED_DEFAULT.FACT_MATERIAL_DOCUMENTS CURATED_SAFETY.FACT_HSE_STATISTICS].each do |k|
  f = nodes[k]; puts "== #{k} deps=#{f.deps.inspect}\n  join: #{f.joins.join(' | ').gsub(/\s+/, ' ')[0, 300]}"
  f.deps.each { |d| u = nodes[d]; puts "  UP #{u.key} sql=#{u.sql} mat=#{u.mat} truncateBefore=#{u.cfg["truncateBefore"].inspect} insertStrategy=#{u.cfg["insertStrategy"].inspect} pre=#{u.cfg["preSQL"].to_s[0, 80].inspect} selfref=#{u.joins.join =~ /#{f.name}/ ? "YES" : "no"} join=#{u.joins.join(' ').gsub(/\s+/, ' ')[0, 260]}" }
end
