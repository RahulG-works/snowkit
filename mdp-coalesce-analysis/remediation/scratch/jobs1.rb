require_relative "../lib"
jobs = Dir.glob(File.join(ROOT, "jobs", "*.yml")).sort.map { |f| YAML.load_file(f) }
forms = Hash.new(0)
jobs.each do |j|
  [j["includeSelector"].to_s, j["excludeSelector"].to_s].each do |s|
    t = s.gsub(/\{[^}]*\}/) { |m| m =~ /subgraph/ ? "{SG}" : (m =~ /\*/ ? "{LOCNAME*}" : (m =~ /location/ && m =~ /name/ ? "{LOCNAME}" : (m =~ /location/ ? "{LOC}" : (m =~ /name/ ? "{NAME}" : "{?#{m}}")))) }
    t.scan(/\d*\+?\{[A-Z*?][^}]*\}\+?\d*|\bAND\b|\bOR\b|[()]|\S+/).each { |tok| forms[tok] += 1 }
  end
end
p forms
jobs.each { |j| s = j["includeSelector"].to_s; puts "#{j['name']} :: #{s[0, 160].gsub(/\s+/, ' ')}" if s =~ /\*|AND|\(/ || s !~ /\{/ }
puts jobs.map { |j| j["name"] }.join(" | ")
