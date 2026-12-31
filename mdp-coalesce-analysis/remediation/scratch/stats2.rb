require_relative "../checks"
nodes = load_nodes; ret = retention_rows(nodes)
p freq(ret.map { |r| r[:status] }); p freq(ret.map { |r| r[:tag_applied] }); p freq(ret.select { |r| r[:policy] }.map { |r| r[:local_col] }).first(12)
p freq(ret.select { |r| r[:policy] }.map { |r| [r[:node].sql, r[:node].mat, r[:template_has_retention]] })
ret.select { |r| r[:policy] && r[:status] != "local ID match" }.each { |r| n = r[:node]; puts "#{n.key} [#{n.sql}/#{n.mat}] #{r[:disposal]}:#{r[:duration]}:#{r[:period]} status=#{r[:status]} col=#{r[:resolved_col].inspect} stored=#{r[:name_stored].inspect} datecols=#{n.cols.select { |c| c["dataType"].to_s =~ /DATE|TIME/i }.map { |c| c["name"] }.first(6).inspect}" }
p freq(ret.select { |r| r[:policy] }.map { |r| r[:name_stored].empty? ? "blank" : "stored" })
ret.select { |r| r[:policy] && !r[:name_stored].empty? && r[:local_col] && r[:name_stored] != r[:local_col] }.each { |r| puts "NAME DIFF #{r[:node].key} stored=#{r[:name_stored]} resolved=#{r[:local_col]}" }
ENVS.each { |e, f| m = env_map(f); puts e + " " + %w[CURATED_CALLCENTRE CURATED_CUSTOMER CURATED_DEFAULT CURATED_SAFETY CURATED_SMARTMETER TAG].map { |l| "#{m[l]["database"]}.#{m[l]["schema"]}" }.join(" ") }
facts = nodes.values.select { |n| n.layer == "Curated" && n.fact? }.sort_by(&:key)
facts.each { |f| g = grain_sentence(f.desc); puts "#{f.name} | BK=#{f.bk.join("+")} | #{load_pattern(f)} | #{g ? g[0, 170] : "-"}" }
