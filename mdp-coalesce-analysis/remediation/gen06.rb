# Pack 06: Coalesce-to-Dagster migration inventories (jobs, hidden dependencies, per-node treatment).
require_relative "gen_common"
nodes = load_nodes; v = nodes.values
# The View template never reads materializationType: it only issues CREATE OR REPLACE VIEW, so report what is built.
v.each { |n| n.define_singleton_method(:mat) { "view" } if n.sql == "32" }
 pmap = env_map
byid = {}; v.each { |n| byid[n.id] = n }
edges = v.flat_map { |n| n.deps.map { |d| [d, n.key] } }.reject { |a, b| a == b }.uniq
up = Hash.new { |h, k| h[k] = [] }; down = Hash.new { |h, k| h[k] = [] }; edges.each { |a, b| up[b] << a; down[a] << b }
walk = lambda { |start, adj| seen = Set.new; st = start.dup; until st.empty?; x = st.pop; (adj[x] || []).each { |y| next if seen.include?(y); seen << y; st << y }; end; seen }
strip = lambda { |s| s.to_s.gsub(/\/\*.*?\*\//m, "").lines.map { |l| l.sub(/--.*$/, "") }.join.strip }
verbs = lambda { |s| strip.(s).split(";").map { |x| x.strip.sub(/\A(?:BEGIN\s+|IF\b.*?\bTHEN\s+)+/im, "").split(/\s+/).first.to_s.upcase }.select { |w| %w[DELETE UPDATE MERGE TRUNCATE INSERT SELECT EXECUTE CALL].include?(w) }.uniq.sort.join("+") }
TYPE = { "Source" => "Source", "25" => "Dimension", "26" => "Fact", "56" => "Fact (looped load)", "30" => "Persistent stage", "31" => "Transform", "32" => "View", "33" => "Transform (date)", "55" => "Transform (looped load)", "76" => "Copy Into", "80" => "Dynamic table" }
tname = lambda { |n| TYPE[n.sql] || "Package: #{n.sql.split(':::').first}" }
akey = lambda { |n| m = pmap[n.loc]; [m["database"].sub(/\AEDW_PROD_/, ""), m["schema"], n.name].map { |x| x.gsub(/[^A-Za-z0-9_]/, "_") }.join("/") }
odd = v.select { |n| n.name !~ /\A[A-Za-z0-9_]+\z/ }; puts "names outside [A-Za-z0-9_]: #{odd.length} #{freq(odd.map(&:layer)).inspect} e.g. #{odd.first(4).map(&:key).inspect}; chars #{odd.flat_map { |n| n.name.scan(/[^A-Za-z0-9_]/) }.uniq.inspect}"

# ---- hidden dependencies (ref_no_link) ----
hidden = v.flat_map { |n| n.joins.join("\n").scan(/ref_no_link\(\s*['"]([^'"]+)['"]\s*,\s*['"]([^'"]+)['"]/).map { |l, nm| ["#{l}.#{nm}", n.key] } }.uniq
anc = {}; hrows = hidden.map do |t, c|
  cls, act = if t == c then ["self-read", "Do not model as a dependency. The node reads its own previous contents; review rerun behaviour."]
             elsif !nodes[t] then ["target not in the export", "Declare as an external asset or resource after confirming the object exists; the export cannot order it."]
             elsif edges.include?([t, c]) then ["already a graph dependency", "No action; the linked reference already orders the two nodes."]
             elsif (anc[t] ||= walk.([t], up)).include?(c) then ["back-reference to a downstream object", "Do not model as a dependency (it would create a cycle). The node reads the previous load of an object it feeds; record it as a prior-state read."]
             else ["hidden upstream dependency", "Add as an explicit dependency; nothing in the Coalesce graph orders these two nodes."] end
  [c, nodes[c].layer, tname.(nodes[c]), t, (nodes[t] ? nodes[t].layer : ""), cls, act]
end.sort_by { |r| [r[5], r[0], r[3]] }
write_csv(File.join(pdir("06"), "hidden_dependencies.csv"), %w[reader reader_layer reader_node_type referenced_object referenced_layer classification migration_action], hrows)
hcls = {}; hrows.each { |r| (hcls[r[0]] ||= []) << r[5] }

# ---- job selectors ----
sgs = {}; Dir.glob(File.join(ROOT, "subgraphs", "*.yml")).each { |f| y = YAML.load_file(f); sgs[y["name"].to_s.downcase] = (y["steps"] || []).map { |i| byid[i] }.compact.map(&:key) }
sgtag = lambda { |name| "coalesce_subgraph/" + name.downcase.gsub(/[^a-z0-9_.-]+/, "_")[0, 63] }
term = lambda do |body|
  loc = body[/location:\s*"?([^"\s}]+)"?/i, 1]; nm = body[/name:\s*"?([^"\s}]+)"?/i, 1]; sg = body[/subgraph:\s*"?([^"}]+?)"?\s*\z/i, 1]
  if sg then k = sgs[sg.strip.downcase]; [k || [], k ? nil : "subgraph not found: #{sg.strip}", %(tag:"#{sgtag.(sg.strip)}"="true")]
  else
    nm ||= body.strip unless loc; rx = /\A#{Regexp.escape(nm.to_s).gsub('\*', '.*')}\z/i
    hit = v.select { |n| (loc.nil? || n.loc.casecmp(loc).zero?) && n.name =~ rx }.map(&:key)
    sel = hit.length == 1 ? %(key:"#{akey.(nodes[hit[0]])}") : (loc && pmap[loc] ? %(key:"#{pmap[loc]['database'].sub(/\AEDW_PROD_/, '')}/#{pmap[loc]['schema']}/#{nm.gsub(/[^A-Za-z0-9_*]/, '_')}") : %(key:"*/#{nm}"))
    [hit, hit.empty? ? "no node matches #{[loc, nm].compact.join('.')}" : nil, sel]
  end
end
evals = lambda do |s|
  return [Set.new, [], "", 0] if s.to_s.strip.empty?
  issues = []; ors = []; cur = nil; pieces = []; n = 0
  s.scan(/(\+?)\{([^}]*)\}(\+?)|\b(AND|OR)\b/i).each do |pre, body, suf, op|
    if op then pieces << op.downcase; (ors << cur; cur = nil) if op.upcase == "OR"; next end
    n += 1; keys, issue, sel = term.(body); issues << issue if issue
    set = Set.new(keys); set |= walk.(keys, up) if pre == "+"; set |= walk.(keys, down) if suf == "+"
    pieces << "#{pre}#{sel}#{suf}"; cur = cur ? (cur & set) : set
  end
  ors << cur
  dangling = false; (pieces.pop; dangling = true) while %w[and or].include?(pieces.last); (pieces.shift; dangling = true) while %w[and or].include?(pieces.first)
  issues << "selector has a dangling AND/OR, dropped in the translation" if dangling
  [ors.compact.reduce(Set.new) { |a, b| a | b }, issues, pieces.join(" "), n]
end
jobrows = []; jobsel = {}; njobs = Hash.new(0)
Dir.glob(File.join(ROOT, "jobs", "*.yml")).sort.each do |f|
  j = YAML.load_file(f); inc = j["includeSelector"].to_s.strip; exc = j["excludeSelector"].to_s.strip
  iset, iiss, isel, n = evals.(inc); eset, eiss, esel, = evals.(exc); fin = iset - eset; jobsel[j["name"]] = fin; fin.each { |k| njobs[k] += 1 }
  bare = inc.gsub(/\{[^}]*\}/, "")
  feats = [inc =~ /subgraph/i ? "subgraph" : nil, (inc + exc) =~ /(\+\{)|(\}\+)/ ? "upstream/downstream" : nil, (inc + exc) =~ /\*/ ? "wildcard" : nil, bare =~ /\bAND\b/i ? "AND" : nil, exc.empty? ? nil : "exclude"].compact
  lay = freq(fin.map { |k| nodes[k].layer }).map { |k, c| "#{k}=#{c}" }.join("; ")
  conf = [(bare =~ /\bAND\b/i && bare =~ /\bOR\b/i) ? "AND and OR are mixed without brackets; evaluated here with AND binding first" : nil, (iiss + eiss).uniq.join("; ")].compact.reject(&:empty?).join(" | ")
  jobrows << [j["name"], n, feats.join("; "), iset.length, eset.length, fin.length, fin.count { |k| nodes[k].sql == "Source" }, lay, conf, (esel.empty? ? isel : "(#{isel}) and not (#{esel})"), inc.gsub(/\s+/, " "), exc.gsub(/\s+/, " ")]
end
write_csv(File.join(pdir("06"), "job_selector_inventory.csv"), %w[coalesce_job selector_terms selector_features nodes_included nodes_excluded nodes_selected sources_selected selected_by_layer to_confirm dagster_selection_sketch include_selector exclude_selector], jobrows)
write_csv(File.join(pdir("06"), "job_node_membership.csv"), %w[coalesce_job node layer node_type], jobsel.flat_map { |j, s| s.sort.map { |k| [j, k, nodes[k].layer, tname.(nodes[k])] } })

sgrows = []; Dir.glob(File.join(ROOT, "subgraphs", "*.yml")).sort.each { |f| y = YAML.load_file(f); (y["steps"] || []).map { |i| byid[i] }.compact.sort_by(&:key).each { |n| sgrows << [y["name"], sgtag.(y["name"].to_s), n.key, akey.(n)] } }
write_csv(File.join(pdir("06"), "subgraph_membership.csv"), %w[subgraph dagster_tag_key node asset_key], sgrows)
deprows = edges.sort.map { |a, b| [akey.(nodes[a]), akey.(nodes[b]), a, b, "Coalesce graph"] } + hrows.select { |r| r[5] == "hidden upstream dependency" }.map { |r| [akey.(nodes[r[3]]), akey.(nodes[r[0]]), r[3], r[0], "ref_no_link (hidden upstream)"] }
write_csv(File.join(pdir("06"), "asset_dependencies.csv"), %w[upstream_asset_key downstream_asset_key upstream_node downstream_node basis], deprows)
puts "deps #{deprows.length}; subgraph rows #{sgrows.length}; subgraphs #{sgrows.map(&:first).uniq.length}; tag collisions #{sgrows.map { |r| [r[0], r[1]] }.uniq.group_by(&:last).count { |_, a| a.length > 1 }}; max subgraphs per node #{sgrows.group_by { |r| r[2] }.values.map(&:length).max}; nodes in a subgraph #{sgrows.map { |r| r[2] }.uniq.length}"
# ---- per-node migration inventory ----
man = CSV.read(File.join(pdir("05"), "checks_manifest_EDW_PROD.csv"), headers: true); cerr = Hash.new(0); cwarn = Hash.new(0)
man.each { |r| next if r["asset"].to_s.empty?; (r["severity"] == "ERROR" ? cerr : cwarn)[r["asset"]] += 1 }
sgcount = Hash.new(0); sgs.each_value { |ks| ks.each { |k| sgcount[k] += 1 } }
inv = v.sort_by(&:key).map do |n|
  po = physn(n, pmap).delete('"'); pre = verbs.(n.cfg["preSQL"]); post = verbs.(n.cfg["postSQL"]); hc = (hcls[n.key] || []).uniq
  treat = if n.sql == "Source" then "External asset (declared, never materialised by Dagster)"
          elsif n.mat == "view" then "Deploy-time object (view; nothing to run at refresh)"
          elsif n.mat == "dynamic table" then "Snowflake-refreshed object (dynamic table; observe or trigger a refresh)"
          elsif n.mat == "cortex search service" then "Snowflake-managed service (handle separately)"
          else "Materialised asset (Coalesce run in phase 1)" end
  why = []
  why << "pre-SQL #{pre}" unless pre.empty?; why << "post-SQL #{post}" unless post.empty?
  why << "reads itself through ref_no_link" if hc.include?("self-read"); why << "reads an object it feeds (prior state)" if hc.include?("back-reference to a downstream object")
  why << "Type 2 dimension" if n.dim? && n.mat == "table" && !n.ct.empty?; why << "persistent stage" if n.sql == "30"; why << "looped load" if %w[55 56].include?(n.sql)
  why << "fact loaded by INSERT with no business key" if n.sql == "26" && n.bk.empty?; why << "table loaded without truncate" if n.sql == "31" && n.mat == "table" && n.cfg["truncateBefore"] != true
  why << "file load (COPY INTO)" if n.sql == "76"; why << "uses run-time parameters" if n.op.to_s =~ /parameters\.[A-Za-z_]/
  [n.key, n.layer, tname.(n), n.mat, po, akey.(n), treat, up[n.key].length, down[n.key].length, (hcls[n.key] || []).length, hc.join("; "), pre, post, n.cfg["truncateBefore"].to_s, njobs[n.key], sgcount[n.key], cerr[po], cwarn[po], (why.empty? ? "no" : "yes"), why.join("; ")]
end
write_csv(File.join(pdir("06"), "node_migration_inventory.csv"), %w[node layer node_type materialisation prod_object suggested_asset_key dagster_treatment upstream_nodes downstream_nodes ref_no_link_references ref_no_link_classes pre_sql_statements post_sql_statements truncate_before coalesce_jobs subgraphs blocking_checks warning_checks rerun_review_needed rerun_review_reasons], inv)

puts "hidden refs: #{freq(hrows.map { |r| r[5] }).inspect}"
puts "hidden upstream by reader layer: #{freq(hrows.select { |r| r[5] == 'hidden upstream dependency' }.map { |r| [r[4], r[1]] }).inspect}"
puts "targets not in export: #{hrows.select { |r| r[5] == 'target not in the export' }.map { |r| r[3] }.uniq.sort.inspect}"
puts "treatment: #{freq(inv.map { |r| r[6] }).inspect}"
puts "rerun review yes #{inv.count { |r| r[18] == 'yes' }}; reasons #{freq(inv.flat_map { |r| r[19].split('; ').map { |x| x.sub(/(pre|post)-SQL .*/, '\1-SQL with statements') } }).inspect}"
nonsrc = v.reject { |n| n.sql == "Source" }
puts "jobs: nodes in >=1 job #{njobs.length} of #{v.length}; non-source in no job #{nonsrc.count { |n| njobs[n.key].zero? }} of #{nonsrc.length}; in >1 job #{njobs.count { |_, c| c > 1 }}; max #{njobs.values.max}"
puts "non-source not in any job by layer/mat: #{freq(nonsrc.select { |n| njobs[n.key].zero? }.map { |n| [n.layer, n.mat] }).inspect}"
puts "materialised (table) non-source not in any job: #{nonsrc.count { |n| njobs[n.key].zero? && n.mat == 'table' }}"
puts "most shared: #{njobs.sort_by { |k, c| [-c, k] }.first(6).inspect}"
puts mdt(%w[Job Terms Features Inc Exc Sel Src Confirm], jobrows.map { |r| [r[0], r[1], r[2], r[3], r[4], r[5], r[6], r[8][0, 110]] })
puts "asset key dupes: #{inv.map { |r| r[5] }.group_by { |x| x }.select { |_, a| a.length > 1 }.keys.first(5).inspect}; prod object dupes #{inv.map { |r| r[4].upcase }.group_by { |x| x }.count { |_, a| a.length > 1 }}"
puts "nodes with checks #{inv.count { |r| r[16] + r[17] > 0 }}; uses params #{inv.count { |r| r[19] =~ /run-time parameters/ }}"
