require_relative "../checks"
nodes = load_nodes; cs = build_checks(nodes, env_map)
HIST.each { |h| d = nodes[h[:key]]; puts "#{d.key} BK=#{d.bk.inspect} SK=#{d.sk.inspect} mat=#{d.mat}"; cs.select { |c| c.object == d.key && c.type =~ /\ADIM_/ }.each { |c| puts "   #{c.id} #{c.type} #{c.severity}: #{c.sql[0, 200]}" } }
nodes.values.select { |n| n.layer == "Curated" && n.dim? && !HIST.map { |h| h[:key] }.include?(n.key) }.each { |d| v = d.colnames.grep(/SYSTEM_VERSION|SYSTEM_CURRENT_FLAG|VALID_?FROM|VALID_?TO|EFFECTIVE_(START|END)|ROWISCURRENT/i); puts "OTHER #{d.key} ct=#{d.ct.size} #{v.inspect}" unless v.empty? && d.ct.empty? }
%w[CURATED_DEFAULT.FACT_MATERIAL_DOCUMENTS CURATED_SAFETY.FACT_HSE_STATISTICS CURATED_DEFAULT.FACT_DISTRIBUTED_GENERATION_EVENT CURATED_CUSTOMER.FACT_CUSTOMER_PROJECT_VARIATION CURATED_SMARTMETER.FACT_HALF_HOURLY_USAGE CURATED_SMARTMETER.FACT_HALF_HOURLY_ESTIMATED_USAGE].each { |k| puts "#{k}: #{nodes[k].colnames.join(', ')}" }
