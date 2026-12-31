require "csv"
Dir.chdir(File.expand_path("..", __dir__))
inv = CSV.read("06-dagster-migration/node_migration_inventory.csv", headers: true)
c = Hash.new(0); inv.each { |r| c[[r["node_type"], r["layer"], r["materialisation"]]] += 1 if r["node_type"].start_with?("Package") }; p c
c = Hash.new(0); inv.each { |r| c[[r["node_type"], r["materialisation"]]] += 1 if r["materialisation"] == "view" }; p c
puts "DT in jobs: #{inv.count { |r| r["materialisation"] == "dynamic table" && r["coalesce_jobs"].to_i > 0 }}"
puts "keys uniq #{inv.map { |r| r["suggested_asset_key"] }.uniq.size}"
puts inv.select { |r| r["prod_object"].include?("#") }.map { |r| [r["prod_object"], r["suggested_asset_key"]] }.inspect
puts "blocking sum #{inv.map { |r| r["blocking_checks"].to_i }.inject(:+)} warn #{inv.map { |r| r["warning_checks"].to_i }.inject(:+)} assets #{inv.count { |r| r["blocking_checks"].to_i + r["warning_checks"].to_i > 0 }}"
par = CSV.read("06-dagster-migration/job_selection_parity.csv", headers: true); p par.headers; c = Hash.new(0); par.each { |r| c[r[par.headers.last]] += 1 }; p c
hd = CSV.read("06-dagster-migration/hidden_dependencies.csv", headers: true); p hd.headers; c = Hash.new(0); hd.each { |r| c[r["class"] || r[hd.headers[3]]] += 1 }; p c
