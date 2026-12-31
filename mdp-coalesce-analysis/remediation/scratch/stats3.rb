require_relative "../checks"
nodes = load_nodes
%w[CURATED_CUSTOMER.FACT_CUSTOMER_COMMUNICATION CURATED_DEFAULT.FACT_CORRECTIVE_MAINTENANCE_BUDGET CURATED_SAFETY.FACT_CONTRACTOR_SURVEY CURATED_SMARTMETER.FACT_NETWORK_CONSUMPTION CURATED_DEFAULT.FACT_HALF_HOURLY_USAGE_SUMMARY_MONTH CURATED_DEFAULT.FACT_MEASUREMENT_READING].each do |k|
  f = nodes[k]; puts "== #{k}\n  DESC: #{f.desc[0, 420].gsub(/\s+/, ' ')}\n  KEYCOLS: #{f.colnames.grep(/KEY\z|_ID\z|CODE\z|NUMBER\z/).first(25).join(', ')}"
end
# consumers of history dims
HIST.each do |h|
  d = nodes[h[:key]]
  g = nodes.values.select { |n| n.deps.include?(d.key) }.map(&:key)
  r = nodes.values.select { |n| n.joins.join =~ /ref_no_link\(\s*['"]#{d.loc}['"]\s*,\s*['"]#{d.name}['"]/ }.map(&:key)
  puts "#{d.key}: ct=#{d.ct.size} graph=#{g.size} #{g.first(14).inspect} rnl=#{r.inspect}"
end
