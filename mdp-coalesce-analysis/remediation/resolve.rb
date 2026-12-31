# Resolves every mapped fact key column to the object it is actually looked up against.
# Priority: (1) SQL expression alias in the upstream node, (2) column-ID lineage that agrees with the verified mapping,
# (3) the verified mapping from methodology-review/fact_mappings.csv.
require_relative "lib"
def aliases(n)
  h = {}
  n.joins.join("\n").scan(/ref(?:_no_link)?\(\s*['"]([^'"]+)['"]\s*,\s*['"]([^'"]+)['"]\s*\)\s*\}\}\s*(?:AS\s+)?"?([A-Za-z_][\w$]*)?"?/i) do |loc, nm, al|
    al = nm if al.nil? || al =~ /\A(ON|WHERE|LEFT|RIGHT|INNER|FULL|CROSS|JOIN|GROUP|ORDER|QUALIFY|UNION|LIMIT|HAVING)\z/i
    (h[al.upcase] ||= []) << "#{loc}.#{nm}"; (h[nm.upcase] ||= []) << "#{loc}.#{nm}"
  end
  h.each_value(&:uniq!); h
end
def base_of(n, nodes, depth = 0)
  return n if n.dim? || depth > 4
  b = nodes[n.deps.first]; b && dimlike?(b) ? base_of(b, nodes, depth + 1) : n
end
def resolve_all(nodes)
  ix = col_index(nodes); al = {}
  fm = CSV.read(File.join(BASE, "methodology-review/fact_mappings.csv"), headers: true)
  fm.map do |r|
    f = nodes[r["fact"]]; prior = nodes[r["inferred_parent"]]
    # walk upstream by column ids, collecting expression hits and id hits
    expr_hits = []; id_hits = []; consts = []; seen = Set.new
    frontier = [[f, f.cols.find { |c| c["name"] == r["column"] }, 0]]
    until frontier.empty?
      n, c, d = frontier.shift; next unless c
      a = (al[n.key] ||= aliases(n))
      (c["sourceColumnReferences"] || []).each do |s|
        t = s["transform"].to_s
        consts << t.strip if d <= 2 && t.strip =~ /\A-?\d+\z|\A'[^']*'\z/
        t.scan(/"?([A-Za-z_][\w$]*)"?\."?([A-Za-z_][\w$]*)"?/) do |x, y|
          (a[x.upcase] || []).each do |k|
            dn = nodes[k]; next unless dn && dimlike?(dn) && dn.key != f.key
            cn = dn.colnames.find { |z| z.upcase == y.upcase }; expr_hits << [dn, cn, d, t.strip] if cn && keycol?(dn, cn)
          end
        end
        (s["columnReferences"] || []).each do |cr|
          k = [cr["stepCounter"], cr["columnCounter"]]; next if seen.include?(k); seen << k
          tn, tc = ix[k]; next unless tn
          if dimlike?(tn) && tn.key != f.key then id_hits << [tn, tc["name"], d + 1] if keycol?(tn, tc["name"])
          elsif d < 8 then frontier << [tn, tc, d + 1] end
        end
      end
    end
    tgt = nil; basis = nil; expr = ""
    if (e = expr_hits.min_by { |h| h[2] })
      tgt = [e[0], e[1]]; basis = "sql_expression"; expr = e[3]
    elsif (i = id_hits.select { |h| h[0].key == prior.key || base_of(h[0], nodes).key == prior.key }.min_by { |h| h[2] })
      tgt = [i[0], i[1]]; basis = "column_id_lineage"
    else
      k = prior.sk.first || prior.colnames.find { |z| norm(z) == norm(r["column"]) } || prior.colnames.grep(/KEY\z/i).first
      tgt = [prior, k]; basis = "verified_mapping_#{r["original_basis"]}"
    end
    base = base_of(tgt[0], nodes)
    { fact: r["fact"], column: r["column"], target: tgt[0].key, target_key: tgt[1], target_kind: (tgt[0].dim? ? "dimension" : "role_view"),
      base_dimension: base.key, basis: basis, expression: expr.gsub(/\s+/, " ")[0, 160], constant_sources: consts.uniq.join(";"),
      prior_parent: prior.key, agrees_with_prior: (base.key == prior.key || tgt[0].key == prior.key), nullable: r["nullable"] }
  end
end
if __FILE__ == $0
  nodes = load_nodes; rows = resolve_all(nodes)
  CSV.open(File.join(OUT, "fk_map.csv"), "w") { |c| c << rows.first.keys; rows.each { |r| c << r.values } }
  p freq(rows.map { |r| [r[:basis].sub(/verified_mapping_.*/, "verified_mapping"), r[:target_kind], r[:agrees_with_prior]] })
  rows.reject { |r| r[:agrees_with_prior] }.each { |r| puts "DISAGREE #{r[:fact]}.#{r[:column]} prior=#{r[:prior_parent]} now=#{r[:target]}.#{r[:target_key]} [#{r[:basis]}] #{r[:expression]}" }
  rows.select { |r| r[:basis] =~ /verified/ }.each { |r| puts "PRIOR-ONLY #{r[:fact]}.#{r[:column]} -> #{r[:target]}.#{r[:target_key]} (#{r[:basis]}) const=#{r[:constant_sources]}" }
  puts "nil keys: #{rows.count { |r| r[:target_key].nil? }}"
end
