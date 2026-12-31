require "csv"
Dir.chdir(File.expand_path("..", __dir__))
par = CSV.read("06-dagster-migration/job_selection_parity.csv", headers: true)
c = Hash.new(0); par.each { |r| c[r["identical"]] += 1 }; puts "parity #{c.inspect} errors #{par.count { |r| r["error"].to_s != "" }}"
%w[EDW_PROD EDW_PREPROD EDW_TEST EDW_INTEGRATION].each do |e|
  m = CSV.read("05-integrity-checks/checks_manifest_#{e}.csv", headers: true)
  g = Hash.new { |h, k| h[k] = Hash.new(0) }
  m.each { |r| g[r["pack"]][r["severity"]] += 1 }
  puts "#{e} #{m.size} heavy #{m.count { |r| r["cost_class"].to_s =~ /heavy/i }} assets #{m.map { |r| r["asset"] }.reject { |x| x.to_s.empty? }.uniq.size} #{g.inspect}"
end
l = CSV.read("04-conformance/bus_matrix_long.csv", headers: true); c = Hash.new(0); l.each { |r| c[r[l.headers.last]] += 1 }; p l.headers.last, c
%w[01-retention/retention_policy_inventory.csv 01-retention/retention_exceptions.csv 02-fact-grain/fact_grain_register.csv 03-history/history_dimension_inventory.csv 03-history/history_join_review.csv 04-conformance/dimension_usage.csv 04-conformance/role_playing_views.csv 04-conformance/legacy_objects.csv].each { |f| puts "#{CSV.read(f, headers: true).size}\t#{f}" }
ex = CSV.read("01-retention/retention_exceptions.csv", headers: true); c = Hash.new(0); ex.each { |r| c[r["priority"]] += 1 }; p c
