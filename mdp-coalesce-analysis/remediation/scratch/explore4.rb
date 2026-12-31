require_relative "../lib"
nodes = load_nodes
rev = Hash.new { |h, k| h[k] = [] }; nodes.each_value { |n| n.deps.each { |d| rev[d] << n.key } }
%w[TRANSFORM_SMARTMETER.TRANSFORM_EIEP3_DEFAULT_PROFILES_01 TRANSFORM_SMARTMETER.STAGE_EIEP3_DETAIL_PRE_DATA_QUALITY_01 TRANSFORM_SMARTMETER.TRANSFORM_EXPECTED_HALF_HOURLY_ICP_COUNT_010].each do |k|
  puts "== #{k}", nodes[k].joins.join(" || ").gsub(/\s+/, " ")[0, 1100]
end
puts "\n== legacy / overlapping dimension candidates"
pairs = { "CURATED_SMARTMETER.DIMTRADINGPERIOD" => "CURATED_DEFAULT.DIM_TRADING_PERIOD", "CURATED_SMARTMETER.DIMTRANSFORMER" => "CURATED_DEFAULT.DIM_TRANSFORMER",
          "CURATED_SMARTMETER.DIMNETWORKICP" => "CURATED_DEFAULT.DIM_ICP", "CURATED_SMARTMETER.DIMICPREGISTRY" => "CURATED_DEFAULT.DIM_ICP_REGISTRY_HISTORY",
          "CURATED_SMARTMETER.DIMMETERDATAPROVIDER" => nil, "CURATED_SMARTMETER.DIMENERGYFLOWDIRECTION" => nil, "CURATED_SMARTMETER.DIMMETSERVICEELEMENT" => nil,
          "CURATED_SMARTMETER.DIMMETSERVICELOCATION" => nil, "CURATED_SMARTMETER.DIMDDACONTRACT" => nil, "CURATED_SMARTMETER.DIMDDAFILE" => nil }
norm = ->(s) { s.upcase.gsub(/[^A-Z0-9]/, "") }
pairs.each do |a, b|
  x = nodes[a]; y = b && nodes[b]
  puts "#{a} [#{x.sql}/#{x.mat}] cols=#{x.cols.length} bk=#{x.bk.join(',')} deps=#{x.deps.join(', ')[0, 160]} consumers=#{rev[a].length} (#{rev[a].map { |c| nodes[c].layer }.group_by { |l| l }.map { |l, v| "#{l}:#{v.length}" }.join(' ')})"
  next unless y
  common = x.colnames.map(&norm) & y.colnames.map(&norm)
  puts "   vs #{b} cols=#{y.cols.length} bk=#{y.bk.join(',')} sk=#{y.sk.join(',')} deps=#{y.deps.join(', ')[0, 120]} consumers=#{rev[b].length}; same-name columns after normalising=#{common.length} e.g. #{common.first(6).join(',')}"
end
puts "\n== other name-similar dims across curated locations"
dims = nodes.values.select { |n| n.layer == "Curated" && n.name =~ /\ADIM/ }
dims.group_by { |d| norm.call(d.name.sub(/\ADIM_?/, "")) }.select { |_, v| v.length > 1 }.each { |k, v| puts "#{k}: #{v.map { |d| "#{d.key}[#{d.sql}/#{d.mat}]" }.join(' | ')}" }
puts "\n== role-playing views: pure projection?"
nodes.values.select { |n| n.layer == "Curated" && n.sql == "32" && n.name =~ /\ADIM/ }.each do |v|
  base = nodes[v.deps.first]; next puts("#{v.key}: no base") unless base
  nontrivial = v.cols.count { |c| t = (c["sourceColumnReferences"] || []).map { |s| s["transform"].to_s.strip }.reject(&:empty?); !t.empty? && t.any? { |e| e !~ /\A"?[\w$]+"?\."?[\w$]+"?\z/ } }
  w = v.joins.join(" ")[/\b(WHERE|JOIN|QUALIFY|GROUP BY)\b/i]
  puts "#{v.key} -> #{v.deps.join(',')} cols #{v.cols.length}/#{base.cols.length} computed=#{nontrivial} clause=#{w.inspect} mat=#{v.mat}"
end
