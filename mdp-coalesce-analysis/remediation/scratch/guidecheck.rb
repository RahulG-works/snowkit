require "csv"
Dir.chdir(File.expand_path("..", __dir__))
inv = CSV.read("06-dagster-migration/node_migration_inventory.csv", headers: true)
layer = {}; inv.each { |r| layer[r["node"]] = r["layer"] }
puts "nodes #{inv.size}"
c = Hash.new(0); inv.each { |r| c[r["dagster_treatment"]] += 1 }; p c
c = Hash.new(0); inv.each { |r| c[r["node_type"]] += 1 }; p c.sort_by { |k, v| -v }
deps = CSV.read("06-dagster-migration/asset_dependencies.csv", headers: true)
c = Hash.new(0); deps.each { |r| c[[r["basis"], layer[r["upstream_node"]], layer[r["downstream_node"]]]] += 1 }
c.sort_by { |k, v| -v }.each { |k, v| puts "#{v}\t#{k.inspect}" }
jobs = CSV.read("06-dagster-migration/job_selector_inventory.csv", headers: true)
puts jobs.map { |r| [r["nodes_selected"].to_i, r["sources_selected"].to_i, r["coalesce_job"]] }.sort.reverse.first(4).inspect
puts "max sel len #{jobs.map { |r| r["include_selector"].to_s.size }.max}"
sg = CSV.read("06-dagster-migration/subgraph_membership.csv", headers: true)
p sg.headers
puts "nodes in subgraph: #{sg.map { |r| r["node"] }.uniq.size}"
puts "rerun yes #{inv.count { |r| r["rerun_review_needed"] == "yes" }}"
c = Hash.new(0); inv.each { |r| r["rerun_review_reasons"].to_s.split(/;\s*/).each { |x| c[x] += 1 } }; p c
puts "no job nonsource: #{inv.count { |r| r["coalesce_jobs"].to_i == 0 && r["layer"] != "Raw" }}"
c = Hash.new(0); inv.each { |r| c[[r["materialisation"]]] += 1 if r["coalesce_jobs"].to_i == 0 }; p c
puts "multi job #{inv.count { |r| r["coalesce_jobs"].to_i > 1 }}"
