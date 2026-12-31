require "yaml"; require "json"
ROOT = File.expand_path("../extracted/mdp-coalesce-repo-main/nodes", __dir__)
ops = Dir.glob(File.join(ROOT, "*.yml")).map { |f| YAML.load_file(f)["operation"] }
cur = ops.select { |o| o["locationName"].to_s.start_with?("CURATED_") }
puts "curated dataDomain nonblank: #{cur.count { |o| !(o["config"] || {})["dataDomain"].to_s.empty? }} / #{cur.length}"
dims = cur.select { |o| o["sqlType"].to_s == "25" }
zk = dims.map { |o| (o["config"] || {})["insertZeroKey"] }
puts "zero key: #{zk.group_by { |x| x.inspect }.map { |k, v| [k, v.length] }.inspect}"
enr = ops.select { |o| o["locationName"].to_s.start_with?("ENRICHED_") }
cdc = enr.select { |o| o["name"] =~ /_CDC_/ }
%w[SOURCE_CHANGE_TIME IS_DELETED_FLAG IS_LATEST_FLAG SOURCE_CHANGE_OPERATION_NAME].each { |c| puts "cdc nodes with #{c}: #{cdc.count { |o| (o.dig("metadata", "columns") || []).any? { |x| x["name"] == c } }}" }
legacy = ops.select { |o| o["locationName"] == "CURATED_SMARTMETER" && o["sqlType"].to_s == "25" && (o.dig("metadata", "sourceMapping") || []).any? { |m| (m["dependencies"] || []).any? { |d| d["locationName"] == "LEGACY_NDS" } } }
puts "smartmeter dims reading LEGACY_NDS: #{legacy.map { |o| o["name"] }.inspect}"
tr = ops.select { |o| o["locationName"].to_s.start_with?("TRANSFORM_") && o["sqlType"].to_s == "31" }
puts "transform 31: #{tr.length}, truncate true: #{tr.count { |o| (o["config"] || {})["truncateBefore"] == true }}"
md = File.read(File.expand_path("mdp-methodology-assessment.md", __dir__))
bad = md.lines.each_with_index.select { |l, _| l.start_with?("|") }.group_by { |l, i| l.count("|") }
puts "table pipe counts: #{bad.map { |k, v| [k, v.length] }.inspect}"
puts "italics? #{md.scan(/(?<![*\w])\*[^*\s][^*]*\*(?!\*)/).first(3).inspect}; exclam: #{md.count("!")}; lines: #{md.lines.length}"
[["Kimball", 3], ["Inmon", 3], ["Data Vault", 3]].each do |name, _|
  sec = md.split(/^## /).find { |s| s.start_with?("#{name} scorecard") }
  rows = sec.lines.select { |l| l =~ /^\| \d+ \|/ }
  puts "#{name}: rows #{rows.length}, sum #{rows.map { |l| l.split("|")[3].strip.to_i }.inject(:+)}"
end
