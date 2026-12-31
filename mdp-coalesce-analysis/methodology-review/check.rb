require 'csv'
require 'json'
Dir.chdir(__dir__)
stats=JSON.parse(File.read('results.json'))
report=File.read('MDP-Methodology-Independent-Verification.md')
stats['sha256'].each{|h|raise h unless report.include?(h)}
tables=report.scan(/(?:^\|.*\|\n?)+/)
tables.each{|table|raise 'bad table' unless table.lines.map{|l|l.count('|')}.uniq.size==1}
rows=report.lines.grep(/^\| [KIV]\d+ \|/).map{|l|l.strip.split('|').drop(1).map(&:strip)}
raise 'score rows' unless rows.size==30 && rows.all?{|r|r.size==5}
CSV.open('score_review.csv','w'){|w|w<<%w[id criterion original review reason];rows.each{|r|w<<r}}
%w[K I V].each_with_index do |code,i|
 part=rows.select{|r|r[0].start_with?(code)}
 raise code unless part.map{|r|r[0]}==(1..10).map{|n|code+n.to_s}
 raise code unless part.map{|r|r[2].to_i}==stats['score'][i][1]
 sums=[2,3].map{|n|part.sum{|r|r[n].to_i}}
 raise code unless sums==[[13,13],[8,7],[6,4]][i]
 puts "#{code}: #{sums.join(' -> ')}"
end
{'current'=>394,'fact_review'=>43,'fact_mappings'=>298,'retention'=>238,'score_review'=>30}.each do |file,n|
 data=CSV.read(file+'.csv',headers:true)
 raise file unless data.size==n && data.headers.uniq.size==data.headers.size
 puts "#{file}: #{n}"
end
ret=CSV.read('retention.csv',headers:true)
raise 'retention groups' unless ret.group_by{|r|[r[8],r[-1].to_s.split(';').size]}.values.map(&:size).sort==[2,3,10,42,181]
raise 'reviews' unless rows.select{|r|r[2]!=r[3]}.map(&:first)==%w[I5 V6 V9]
puts "Tables: #{tables.size}; citations: #{report.scan(/\]\(https:/).size}"
