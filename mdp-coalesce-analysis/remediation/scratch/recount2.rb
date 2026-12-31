require "csv"; Dir.chdir(File.expand_path("..", __dir__))
def t(a); h = Hash.new(0); a.each { |x| h[x] += 1 }; h.sort_by { |k, v| [-v, k.to_s] }; end
r = CSV.read("01-retention/retention_policy_inventory.csv", headers: true)
puts "policy present #{r.count { |x| x['policy'].to_s.strip != '' }} none #{r.count { |x| x['policy'].to_s.strip == '' }}"
puts "ref status #{t(r.map { |x| x['date_column_reference_status'] }).inspect}"
puts "tag applied #{t(r.map { |x| x['tag_applied_by_template'] }).inspect}"
puts "name stored #{t(r.map { |x| x['column_name_stored_in_policy'] }).inspect}"
puts "resolved col top #{t(r.map { |x| x['resolved_date_column'] }).first(5).inspect}"
puts "policy sample #{r.map { |x| x['policy'] }.reject { |p| p.to_s.empty? }.first(3).inspect}"
x = CSV.read("01-retention/retention_exceptions.csv", headers: true)
puts "exc #{t(x.map { |q| [q['exception_type'], q['priority']] }).inspect}"
g = CSV.read("02-fact-grain/fact_grain_register.csv", headers: true)
puts "dimkey grain facts #{g.count { |q| q['risks'].to_s =~ /grain columns are dimension keys/ || q['finding'].to_s =~ /grain columns are dimension keys/ }}"
puts "append: #{g.select { |q| (q['risks'].to_s + q['finding'].to_s) =~ /appends on every run/ }.map { |q| q['fact'] }.inspect}"
puts "status lists:"; g.group_by { |q| q['status'] }.each { |s, a| puts "  #{s}: #{a.length}#{a.length <= 5 ? ' ' + a.map { |q| q['fact'].split('.').last }.join(', ') : ''}" }
h = CSV.read("06-dagster-migration/hidden_dependencies.csv", headers: true); puts "hidden #{h.length} #{t(h.map { |q| q['classification'] }).inspect}"
h.select { |q| q['classification'] == 'hidden upstream dependency' }.each { |q| puts "  #{q['reader']} <- #{q['referenced_object']}" }
j = CSV.read("06-dagster-migration/job_selector_inventory.csv", headers: true); puts "jobs #{j.length} to_confirm #{j.count { |q| q['to_confirm'].to_s != '' }} unmatched-term jobs #{j.count { |q| q['to_confirm'].to_s =~ /no node matches|subgraph not found/ }} exclude #{j.count { |q| q['selector_features'].to_s =~ /exclude/ }} subgraph #{j.count { |q| q['selector_features'].to_s =~ /subgraph/ }} updown #{j.count { |q| q['selector_features'].to_s =~ /upstream/ }} wildcard #{j.count { |q| q['selector_features'].to_s =~ /wildcard/ }} AND #{j.count { |q| q['selector_features'].to_s =~ /AND/ }}"
puts "unmatched terms total #{j.flat_map { |q| q['to_confirm'].to_s.scan(/no node matches [^;|]+|subgraph not found: [^;|]+/) }.length}"
puts j.find { |q| q['coalesce_job'] == 'Process Chorus ONT' }['dagster_selection_sketch'][0, 400]
puts j.find { |q| q['coalesce_job'] == 'Process LV Restoration' }['dagster_selection_sketch'][0, 400]
m = CSV.read("06-dagster-migration/job_node_membership.csv", headers: true); puts "membership rows #{m.length}"
n = CSV.read("06-dagster-migration/node_migration_inventory.csv", headers: true); puts "inv #{n.length}"
puts "curated tables in no job: #{n.select { |q| q['layer'] == 'Curated' && q['materialisation'] == 'table' && q['coalesce_jobs'] == '0' }.map { |q| q['node'].split('.').last }.inspect}"
puts "facts in >1 job: #{n.select { |q| q['node_type'] =~ /\AFact/ && q['coalesce_jobs'].to_i > 1 }.map { |q| q['node'].split('.').last + '=' + q['coalesce_jobs'] }.inspect}"
puts "dims in >1 job: #{n.count { |q| q['node_type'] == 'Dimension' && q['coalesce_jobs'].to_i > 1 }}; materialised in >1 job #{n.count { |q| q['dagster_treatment'] =~ /Materialised/ && q['coalesce_jobs'].to_i > 1 }}"
puts "review among materialised: #{n.count { |q| q['dagster_treatment'] =~ /Materialised/ && q['rerun_review_needed'] == 'yes' }} of #{n.count { |q| q['dagster_treatment'] =~ /Materialised/ }}"
