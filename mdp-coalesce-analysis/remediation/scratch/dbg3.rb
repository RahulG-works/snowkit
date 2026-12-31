require_relative "../lib"
nodes = load_nodes
ft = File.read(File.join(ROOT, "nodeTypes/Fact-26/run.sql.j2"))
puts "== Fact-26 run: truncate/delete mentions"; ft.each_line.with_index { |l, i| puts "#{i}: #{l.strip[0, 170]}" if l =~ /truncate|DELETE|config\.\w+|stage\(/i }
lt = File.read(File.join(ROOT, "nodeTypes/Fact-LoopedLoad-56/run.sql.j2"))
puts "== Looped-56 run"; lt.each_line.with_index { |l, i| puts "#{i}: #{l.strip[0, 170]}" if l =~ /truncate|DELETE|config\.\w+|stage\(|get_source_transform|MERGE|INSERT/i }
dt = File.read(File.join(ROOT, "nodeTypes/Dimension-25/run.sql.j2"))
puts "== Dim-25 SYSTEM_END_DATE"; dt.each_line.with_index { |l, i| puts "#{i}: #{l.strip[0, 170]}" if l =~ /SYSTEM_END_DATE|SYSTEM_START_DATE|2999|9999|SYSTEM_CURRENT_FLAG/i }
puts "== ROWISCURRENT"
n = nodes["TRANSFORM_SMARTMETER.TRANSFORM_EXPECTED_HALF_HOURLY_ICP_COUNT_010"]; puts n.joins.join("\n")[0, 900]
puts nodes["CURATED_SMARTMETER.DIMNETWORKICP"].colnames.grep(/CURRENT/i).inspect
puts "== no-BK fact columns"
%w[CURATED_CUSTOMER.FACT_CUSTOMER_PROJECT_VARIATION CURATED_DEFAULT.FACT_DISTRIBUTED_GENERATION_RESERVATION CURATED_DEFAULT.FACT_ELECTRICITY_NETWORK_SECTION CURATED_SMARTMETER.FACT_HALF_HOURLY_USAGE CURATED_SMARTMETER.FACT_HALF_HOURLY_ESTIMATED_USAGE CURATED_DEFAULT.FACT_MATERIAL_DOCUMENTS].each do |k|
  f = nodes[k]; puts "#{k} [#{f.sql}] cfg=#{f.cfg.reject { |kk, _| kk =~ /Tagging|Classification|Domain|Retention/ }.inspect[0, 330]}"; puts "   " + f.colnames.join(", ")[0, 900]
end
