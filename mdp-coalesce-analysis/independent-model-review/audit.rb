require 'yaml'
require 'csv'
require 'set'
require 'digest'
require 'json'
Dir.chdir(__dir__)
root='source/mdp-coalesce-repo-main/'
dm='bundle/data-model/'
def rows(f)
 CSV.read(f+'.csv',headers:true).map(&:to_h)
end
def hist(a)
 a.group_by(&:itself).transform_values(&:length)
end
def layer(n)
 %w[RAW ENRICHED TRANSFORM CURATED DP].index(n.split('_').first)||0
end
def check(name,a,b)
 puts "#{a==b ? 'PASS' : 'FAIL'} #{name} #{a.respond_to?(:size) ? a.size : a}"
 if a!=b && a.is_a?(Array)
  p [(a-b).first(2),(b-a).first(2)]
 end
end
puts Digest::SHA256.file('../mdp-coalesce-repo-main.zip')
files=Dir.glob(root+'**/*',File::FNM_DOTMATCH).select{|f| File.file?(f)}
check('file hashes',files.map{|f| [f.delete_prefix(root),Digest::SHA256.file(f).hexdigest]}.sort,rows('../inventory/files').map{|r|r.values_at('path','sha256')}.sort)
ns={}; cols={}; refs=[]; deps=[]; ci={}; inv=[]; names={}; ids=[]; flags=[]; descriptions=[]
Dir[root+'nodes/*.yml'].sort.each do |f|
 y=YAML.safe_load(File.read(f),[],[],true); o=y['operation']; n=o['locationName']+'.'+o['name']; m=o['metadata']; cs=m['columns']||[]
 ns[n]=[o['sqlType'].to_s,o['materializationType'].to_s,cs.size,y['id'].to_s];names[n]=cs.map{|c|c['name']}
 @members||=Hash.new{|h,k|h[k]=[]};@tx||={};@aliases||={}
 @aliases[n]=(m['sourceMapping']||[]).flat_map{|s|(s['aliases']||{}).to_a}.to_h
 (m['sourceMapping']||[]).each{|s| (s['dependencies']||[]).each{|d|deps<<[d['locationName']+'.'+d['nodeName'],n]}}
 cs.each_with_index do |c,i|
  k=n+'.'+c['name']; id=c['columnReference'].values_at('stepCounter','columnCounter').map(&:to_s); ids<<id
  @members[id]<<k;@tx[id]=(c['sourceColumnReferences']||[]).map{|z|z['transform'].to_s}.join(' ').strip
  cols[id]=k; ci[k]=id
  b=c['isBusinessKey']==true; s=c['isSurrogateKey']==true; t=c['isChangeTracking']==true
  inv<<[n,i+1,c['name'],c['dataType'].to_s,b,s,t]
  flags<<[n,c['name'],b,s,t] if b||s||t
  descriptions<<[k,c['description']] if n.start_with?('CURATED_') && c['description'].to_s.match?(/foreign key/i)
  (c['sourceColumnReferences']||[]).each{|z| (z['columnReferences']||[]).each{|r|refs<<[r.values_at('stepCounter','columnCounter').map(&:to_s),id]}}
 end
end
puts "ids #{ids.size} distinct #{cols.size} names #{ci.size} refs #{refs.size} missing #{refs.count{|a,b|!cols.key?(a)}} distinct missing #{refs.map(&:first).uniq.count{|a|!cols.key?(a)}} flags #{[2,3,4].map{|i|flags.count{|r|r[i]}}}"
p refs.reject{|a,b|cols.key?(a)}.first(2)
check('inventory nodes',ns.map{|n,v|[n,v.last,v[2]]}.sort,rows('../inventory/nodes').map{|r|[r['location']+'.'+r['name'],r['id'],r['column_count'].to_i]}.sort)
check('inventory columns',inv.map{|r|r[0,6]}.sort,rows('../inventory/columns').map{|r|[r['location']+'.'+r['node_name'],r['ordinal'].to_i,r['column_name'],r['data_type'].to_s,r['business_key']=='true',r['surrogate_key']=='true']}.sort)
puts "raw deps #{deps.size}";deps.uniq!
check('edges',deps.sort,rows('../inventory/dependencies').map{|r|[r['resolved_upstream'],r['downstream_location']+'.'+r['downstream_node']]}.sort)
check('location flows',hist(deps.map{|e|e.map{|n|n.split('.').first}}),rows(dm+'location_lineage_edges').to_h{|r|[r.values.first(2),r['edge_count'].to_i]})
sum=JSON.parse(File.read(dm+'model_summary.json'))
check('layer flows',hist(deps.map{|e|e.map{|n|layer(n)}}),sum['layer_edges'].to_h{|r|[r.values.first(2).map{|v|v.to_i-1},r['edges']]})
p hist(ns.keys.map{|n|layer(n)});p hist(deps.select{|a,b|layer(a)==3&&layer(b)==2}.map{|a,b|ns[a][0]})
up=Hash.new{|h,k|h[k]=[]};dn=Hash.new{|h,k|h[k]=[]}
deps.each{|a,b|up[b]<<a;dn[a]<<b}
seq=ns.keys.select{|n|up[n].empty?};cnt=ns.keys.to_h{|n|[n,up[n].size]};anc={};des={};depth={}
seq.each do |n|
 anc[n]=up[n].flat_map{|u|anc[u]+[u]}.uniq
 depth[n]=(up[n].map{|u|depth[u]}.max||-1)+1
 dn[n].each{|v|cnt[v]-=1;seq<<v if cnt[v]==0}
end
seq.reverse_each{|n|des[n]=dn[n].flat_map{|u|des[u]+[u]}.uniq}
p [seq.size,depth.values.max,ns.keys.count{|n|up[n].empty?},ns.keys.count{|n|dn[n].empty?},ns.keys.count{|n|up[n].empty?&&dn[n].empty?}]
def fmt(arr)
 hist(arr.map{|x|x.split('.').first}).sort_by{|k,v|[-v,k]}.map{|k,v|"#{k} (#{v})"}.join('; ')
end
cu=ns.keys.select{|n|layer(n)==3};dims=cu.select{|n|ns[n][0]=='25'};facts=cu.select{|n|%w[26 56].include?(ns[n][0])}
puts "dimensions #{dims.size} facts #{facts.size}";p hist(dims.map{|n|[ns[n][1],flags.any?{|x|x[0]==n&&x[4]}]})
p facts.reject{|n|flags.any?{|x|x[0]==n&&x[2]}}
ents=rows(dm+'model_entities')
check('entities',cu.map{|n|[n,*ns[n][1,2],*[3,2].map{|j|flags.select{|x|x[0]==n&&x[j]}.map{|x|x[1]}.join('; ')},up[n].size,dn[n].size]}.sort,ents.map{|r|[r['location']+'.'+r['entity'],r['materialization'],r['column_count'].to_i,r['surrogate_key'].to_s,r['business_keys'].to_s,r['direct_upstream_nodes'].to_i,r['direct_downstream_nodes'].to_i]}.sort)
check('model columns',inv.select{|r|layer(r.first)==3}.map{|n,i,c,t,b,s,h|[n,i,c,t,b,s,h]}.sort,rows(dm+'model_columns').map{|r|[r['location']+'.'+r['entity'],r['ordinal'].to_i+1,r['column'],r['data_type'].to_s,r['business_key']=='true',r['role']=='surrogate_key',r['change_tracked']=='true']}.sort)
check('entity lineage',(dims+facts).map{|n|a=anc[n];d=des[n].select{|v|layer(v)==4};[n,up[n].sort.join('; '),a.size,*(0..3).map{|j|a.count{|v|layer(v)==j}},fmt(a.select{|v|layer(v)==0}),des[n].size,d.size,fmt(d)]}.sort,rows(dm+'entity_lineage').map{|r|[r['location']+'.'+r['entity'],r['direct_upstream'].to_s,*r.values[4,5].map(&:to_i),r['source_locations'].to_s,*r.values[10,2].map(&:to_i),r['downstream_data_products'].to_s]}.sort)
boundary={}
seq.each{|n|boundary[n]=layer(n)==4 ? up[n].flat_map{|u|boundary[u]}.uniq : [n]}
check('product inputs',ns.keys.select{|n|layer(n)==4}.map{|n|[n,*boundary[n].partition{|v|layer(v)==3}.map{|a|a.sort.join('; ')}]}.sort,rows(dm+'data_product_objects').map{|r|[r['location']+'.'+r['object'],r['curated_entities_consumed'].to_s,r['non_curated_sources'].to_s]}.sort)
sk=flags.select{|x|x[3]&&dims.include?(x[0])}.to_h{|x|x.first(2)}
keys=sk.dup
dims.each{|n|c=names[n].first;keys[n]||=c if c.end_with?('KEY')&&!sk.value?(c)}
check('dimension keys',keys,ents.select{|r|r['entity_type']=='Dimension'&&!r['model_key'].to_s.empty?}.to_h{|r|[r['location']+'.'+r['entity'],r['model_key']]})
fw=Hash.new{|h,k|h[k]=[]};refs.each{|a,b|fw[a]<<b}
paths=[];starts=keys.map{|n,c|ci[n+'.'+c]}.to_set
starts.each do |s|
 dist={s=>0};q=[s]
 q.each{|u|fw[u].each{|v|next if dist.key?(v)||starts.include?(v);dist[v]=dist[u]+1;q<<v;paths<<[cols[v],cols[s],dist[v]] if layer(cols[v])>=3 && cols[v].rpartition('.').first!=cols[s].rpartition('.').first}}
end
rs=rows(dm+'model_relationships')
check('forward column paths',paths.sort,rs.select{|r|r['evidence']=='column_lineage'}.map{|r|[r.values.values_at(1,2,4).join('.'),r.values[5,3].join('.'),r['lineage_hops'].to_i]}.sort)
cr=rs.select{|r|r['child_layer']=='Curated'}
puts "curated #{cr.size} unique columns #{cr.map{|r|r.values.values_at(1,2,4)}.uniq.size}"
p hist(cr.map{|r|[r['evidence'],r['parent_in_upstream_lineage']]})
puts "wrong ancestry #{rs.count{|r|anc[r.values[1,2].join('.')].include?(r.values[5,2].join('.'))!= (r['parent_in_upstream_lineage']=='true')}}"
p hist(cr.map{|r|[r.values[1,2].join('.'),r.values[5,2].join('.')]}.uniq.map{|n,p|dims.include?(n) ? 'dim' : facts.include?(n) ? 'fact' : 'other'})
puts "curated FK descriptions #{descriptions.size}"
CSV.open('evidence.csv','w'){|f|f<<%w[child target evidence hops upstream description];rs.each{|r|k=r.values.values_at(1,2,4).join('.');f<<[k,r.values[5,3].join('.'),r['evidence'],r['lineage_hops'],r['parent_in_upstream_lineage'],descriptions.to_h[k]]}}
puts "non key paths #{paths.count{|a,b,d|!a.end_with?('KEY')}}"
dups=@members.select{|id,m|m.size>1}
p [dups.size,dups.values.flatten.size,refs.count{|a,b|dups.key?(a)},refs.count{|a,b|a==['0','0']},refs.count{|a,b|!cols.key?(a)&&a!=['0','0']}]
p dups.values.first(2)
CSV.open('identifier_exceptions.csv','w'){|f|f<<%w[step column occurrences consumers];dups.each{|k,v|f<<[*k,v.join('; '),fw[k].size]}}
CSV.open('unresolved.csv','w'){|f|f<<%w[source_step source_column consumer];refs.each{|a,b|f<<[*a,cols[b]] unless cols.key?(a)}}
back=refs.group_by(&:last);byid=ns.to_h{|k,v|[v.last,k]}
CSV.open('mapping_review.csv','w') do |f|
 f<<%w[child recorded_parent evidence in_graph expression_node expression alias_dimension]
 @conflicts={}
 rs.each do |r|
  ch=r.values.values_at(1,2,4).join('.');parent=r.values[5,2].join('.');q=[ci[ch]];seen=Set.new
  q.each do |id|
   next unless seen.add?(id)&&cols[id]&&!starts.include?(id)
   n=cols[id].rpartition('.').first
   if !@tx[id].empty?
    targets=@tx[id].delete('"').scan(/(\w+)\.(\w*KEY)\b/i).map{|a,c|byid[@aliases[n][a].to_s]}.compact.select{|v|dims.include?(v)}.uniq
    f<<[ch,parent,r['evidence'],r['parent_in_upstream_lineage'],n,@tx[id],targets.join('; ')]
    if targets.any?&&!targets.include?(parent)
     puts "SQL mismatch #{ch} #{parent} #{targets}"
     @conflicts[ch]=targets.first if targets.size==1
    end
   else
    q.concat((back[id]||[]).map(&:first))
   end
  end
 end
end
puts "distinct pairs by evidence"
groups=cr.group_by{|r|r.values.values_at(1,2,5,6)}
p hist(groups.values.map{|g|g.any?{|r|r['evidence']=='column_lineage'}})
p hist(cr.select{|r|r['child_entity_type'].start_with?('Fact')}.group_by{|r|r.values.values_at(1,2,5,6)}.values.map{|g|g.any?{|r|r['evidence']=='column_lineage'}})
md=File.read(dm+'mdp-data-model.md')
er=md.scan(/^  (\w+) (\|\|[.\-]{2}o\{) (\w+) : "([^"]+)"/)
check('ER connectors',groups.select{|k,g|facts.include?(k.first(2).join('.'))}.map{|k,g|[k[3],g.all?{|r|r['evidence']=='column_lineage'} ? '||--o{' : '||..o{',k[1],g.size==1 ? g.first['child_column'] : "#{g.size} role columns"]}.sort,er.sort)
puts "exact errors #{rs.count{|r|r['evidence']=='exact_key_name_match'&& (r['child_column']!=r['parent_key_column']||keys.values.count(r['child_column'])!=1)}}"
puts "SK totals and no-key #{sk.size} #{dims-keys.keys}"
puts "widest #{facts.map{|n|[n,groups.keys.count{|k|k.first(2).join('.')==n}]}.sort_by{|n,v|-v}.first(3)}"
p cr.group_by{|r|r['parent_dimension']}.map{|n,v|[n,v.map{|r|r.values[1,2]}.uniq.size,v.select{|r|r['evidence']=='column_lineage'}.map{|r|r.values[1,2]}.uniq.size]}.sort_by{|r|-r[1]}.first(5)
puts "prod path nonancestor #{rs.count{|r|r['child_layer']!='Curated'&&r['parent_in_upstream_lineage']=='false'&&r['evidence']=='column_lineage'}}"
g=JSON.parse(File.read(dm+'lineage_sankey.json'))
grp=lambda{|n|k=n.split('.').first; next 'TRANSFORM_DEFAULT' if k=='TRANSFORM_CORE'; next k if g['nodes'].any?{|x|x['id']==k};layer(n)==0 ? 'RAW (12 other sources)' : 'DP (6 smaller products)'}
check('Sankey nodes',hist(ns.keys.map(&grp)),g['nodes'].to_h{|r|[r['id'],r['count']]})
check('Sankey flows',hist(deps.select{|a,b|layer(a)<layer(b)}.map{|e|e.map(&grp)}),g['links'].to_h{|r|[r.values.first(2),r['value']]})
puts "Sankey total #{g['links'].sum{|l|l['value']}} #{g['excluded']}"
puts "DP non-curated #{boundary.count{|n,v|layer(n)==4&&v.any?{|a|layer(a)!=3}}}"
puts "dimensions not referenced #{(dims-cr.map{|r|r.values[5,2].join('.')}).size}"
puts "actual raw #{ns.keys.count{|n|n.start_with?('RAW_')}}"
sim=cr.map{|r|[r.values[1,2].join('.'),@conflicts.fetch(r.values.values_at(1,2,4).join('.'),r.values[5,2].join('.'))]}.uniq
p ['provisional',sim.size,sim.count{|n,k|facts.include?(n)},hist(sim.map(&:last)).select{|k,v|k.end_with?('.DIM_ICP','.DIM_DATE','.DIMNETWORKICP','.DIMTRADINGPERIOD','.DIM_TRADING_PERIOD')}]
puts "mapping review #{rows('mapping_review').map{|r|r['child']}.uniq.size} with explicit target #{rows('mapping_review').select{|r|!r['alias_dimension'].to_s.empty?}.map{|r|r['child']}.uniq.size}"
puts "model checks #{JSON.parse(File.read(dm+'model_validation.json')).map{|x|x['status']}.inspect}"
puts "unresolved key list"
check('unmatched keys',(facts+dims).flat_map{|n|names[n].select{|c|c.end_with?('KEY')&&keys[n]!=c}.map{|c|n+'.'+c}}.reject{|k|cr.any?{|r|r.values.values_at(1,2,4).join('.')==k}}.sort,rows(dm+'unresolved_key_columns').map{|r|r.values.values_at(0,1,3).join('.')}.sort)
p hist(refs.reject{|a,b|cols.key?(a)}.map{|a,b|a==['0','0'] ? 'zero' : byid.key?(a.first) ? 'known node' : 'unknown node'})
puts "same-layer #{deps.count{|a,b|layer(a)==layer(b)}} backwards #{deps.count{|a,b|layer(a)>layer(b)}}"
puts "DP rows #{rs.size-cr.size} evidence #{hist(rs.map{|r|r['evidence']})}"
puts "duplicate source names #{hist(@members.values.flatten).select{|k,v|v>1}}"
puts "direct fanout #{dn.sort_by{|k,v|-v.size}.first(3).map{|k,v|[k,v.size,des[k].size]}}"
puts "within DP per product #{hist(boundary.select{|n,v|layer(n)==4&&v.any?{|a|layer(a)!=3}}.keys.map{|n|n.split('.').first})}"
