require "csv"
Dir.chdir(File.expand_path("..", __dir__))
def t(a); h = Hash.new(0); a.each { |x| h[x] += 1 }; h.sort_by { |k, v| [-v, k.to_s] }; end
m = CSV.read("05-integrity-checks/checks_manifest_EDW_PROD.csv", headers: true)
puts "manifest rows #{m.length}"; puts "cols #{m.headers.join(',')}"
puts "pack: #{t(m.map { |r| r['pack'] }).inspect}"
puts "sev: #{t(m.map { |r| r['severity'] }).inspect}"
puts "block: #{t(m.map { |r| r['suggested_blocking'] }).inspect}"
puts "cost: #{t(m.map { |r| r['cost_class'] }).inspect}"
puts "type: #{t(m.map { |r| [r['pack'], r['check_type'], r['severity']] }).map { |k, v| k.join('/') + '=' + v.to_s }.join('; ')}"
puts "assets distinct #{m.map { |r| r['asset'] }.uniq.length} blank asset #{m.count { |r| r['asset'].to_s.empty? }}"
%w[EDW_PREPROD EDW_TEST EDW_INTEGRATION].each { |e| puts "#{e} #{CSV.read("05-integrity-checks/checks_manifest_#{e}.csv", headers: true).length}" }
r = CSV.read("01-retention/retention_policy_inventory.csv", headers: true); puts "ret inv #{r.length} cols #{r.headers.join(',')}"
x = CSV.read("01-retention/retention_exceptions.csv", headers: true); puts "ret exc #{x.length} #{x.headers.join(',')}"; puts t(x.map { |q| q[x.headers[2]] }).inspect rescue nil
g = CSV.read("02-fact-grain/fact_grain_register.csv", headers: true); puts "grain #{g.length} #{g.headers.join(',')}"
h = CSV.read("03-history/history_dimension_inventory.csv", headers: true); puts "hist #{h.length} #{h.headers.join(',')}"
j = CSV.read("03-history/history_join_review.csv", headers: true); puts "join #{j.length} #{j.headers.join(',')}"
%w[bus_matrix bus_matrix_long dimension_usage role_playing_views legacy_objects].each { |f| c = CSV.read("04-conformance/#{f}.csv", headers: true); puts "#{f} #{c.length} x #{c.headers.length}" }
rv = CSV.read("04-conformance/role_playing_views.csv", headers: true); puts t(rv.map { |q| q['classification'] }).inspect; puts rv.select { |q| q['classification'] != 'plain projection' || q['base_object'].to_s.empty? }.map { |q| [q['view'], q['base_object'], q['computed_columns'], q['clause']].join(' | ') }
bl = CSV.read("04-conformance/bus_matrix_long.csv", headers: true); puts t(bl.map { |q| q['lookup_kind'] }).inspect; puts "distinct lookup objs #{bl.map { |q| q['lookup_object'] }.uniq.length} pairs #{bl.map { |q| [q['fact'], q['base_dimension']] }.uniq.length}"; puts t(bl.map { |q| q['basis'] }).inspect
