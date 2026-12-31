require 'yaml'
require 'csv'
require 'json'
require 'tmpdir'
require 'digest'
require 'set'
base=File.expand_path(ARGV[0] || '..',__dir__)
Dir.chdir(__dir__)
zip=File.join(base,'mdp-coalesce-repo-main.zip')
report=File.join(base,'methodology-assessment/mdp-methodology-assessment.md')
res={}
res[:sha256]=[zip,report].map{|p| Digest::SHA256.file(p).hexdigest}
abort 'Unexpected ZIP' unless res[:sha256][0]=='279d4ea801b87d8b30dcc006c49277c4eb019997aea78961e92053c2a9e51797'
def freq(xs)
 xs.group_by(&:itself).transform_values(&:length)
end
def layer(k)
 %w[RAW ENRICHED TRANSFORM CURATED DP].index(k.split('_').first) || (k.start_with?('LEGACY_') ? 0 : raise(k))
end
def cols(o);o.dig('metadata','columns')||[];end
def names(o);cols(o).map{|c|c['name'].to_s};end
def cfg(o);o['config']||{};end
def maps(o);o.dig('metadata','sourceMapping')||[];end
def sql(o);maps(o).map{|m|m.dig('join','joinCondition')}.join(" ");end
def tab(o);o['materializationType']=='table';end
def bk(o);cols(o).select{|c|c['isBusinessKey']}.map{|c|c['name']};end
def kind(o);o['type']=='sourceInput' ? 'Source' : o['sqlType'].to_s;end
def key(o);o.values_at('locationName','name').join('.');end
def policy(o); Array(cfg(o).dig('dataRetentionPolicy','items')).first||{};end
def rec(o);names(o).any?{|n|n=~/RECORD_SOURCE|SOURCE_SYSTEM|SOURCE_NAME|SRC_SYSTEM|SOURCE_FILE|FILE_NAME|SYS_FL_NM/i};end
def loadlike(o);cols(o).any?{|c|c['isSystemCreateDate']||c['name']=~/LOAD_DATE|LOAD_TS|LOAD_TIME|SYSTEM_CREATE_DATE|ROW_CREATE|SYS_LD_TS|INSERT_DATE|_LOADED_AT|HVR_CHANGE_TIME|HVR_CAP_TIME|INGEST/i};end
def up(k,edges,skip=false)
 seen=Set.new; q=edges.fetch(k).dup
 until q.empty?
  p=q.pop
  next if (skip && layer(p)==3) || !seen.add?(p)
  q.concat(edges.fetch(p))
 end
 seen
end
all={}
Dir.mktmpdir('mdp_audit') do |t|
 abort unless system('unzip','-q',zip,'-d',t)
 root=File.join(t,'mdp-coalesce-repo-main')
 res[:file_count]=Dir.glob(root+'/**/*',File::FNM_DOTMATCH).count{|p|File.file?(p)}
 Dir.glob(root+'/nodes/*.yml').sort.each do |p|
  o=YAML.safe_load(File.read(p))['operation']
  raise p if all.key?(key(o))
  all[key(o)]=o
 end
 res[:templates]=Dir.glob(root+'/nodeTypes/*/run.sql.j2').map{|p|File.basename(File.dirname(p))}
 res[:bus_files]=Dir.glob(root+'/**/*').select{|p|File.file?(p) && (File.basename(p)=~/bus[ _-]?matrix/i || File.read(p).scrub.match?(/\bbus[ _-]?matrix\b/i))}.map{|p|File.basename(p)}
 res[:template_checks]=%w[Dimension-25 Transform-31 Fact-26 Fact-LoopedLoad-56].map{|n|[n,File.readlines(root+'/nodeTypes/'+n+'/run.sql.j2').each_with_index.map{|l,i|[i+1,l.strip] if l=~/is_type_2|node.materializationType|config.truncateBefore|RETENTION_POLICY|SCD-Type 1 Dimension|^\s*MERGE INTO|^\s*TRUNCATE IF EXISTS/i}.compact]}.to_h
end
a=all.values
edges=all.transform_values{|o|maps(o).flat_map{|m|Array(m['dependencies']).map{|d|d.values_at('locationName','nodeName').join('.')}}.uniq}
arcs=edges.flat_map{|k,v|v.map{|p|[p,k]}}
groups=(0..4).map{|i|a.select{|o|layer(key(o))==i}}
r,e,t,c,p=groups
d=c.select{|o|kind(o)=='25'}; f=c.select{|o|%w[26 56].include?(kind(o))}
res[:counts]=[a.size,a.sum{|o|cols(o).size},groups.map(&:length),freq(a.map{|o|kind(o)}),arcs.size,arcs.count{|i,j|layer(i)>layer(j)}]
res[:types]=freq(c.map{|o|[kind(o),o['materializationType']].join('/')})
res[:governance]=groups.map{|g|[g.count{|o|!cfg(o)['dataClassification'].to_s.strip.empty?},g.count{|o|!o['description'].to_s.strip.empty?},g.count{|o|rec(o)},g.count{|o|loadlike(o)},g.count{|o|names(o).any?{|n|n=~/RECORDSOURCENAME/i}},g.count{|o|!policy(o).empty?}]}
res[:domains]=freq(c.map{|o|cfg(o)['dataDomain'].to_s})
res[:retention]=[c,d,f].map{|g|[g.size,g.count{|o|!policy(o).empty?},g.count{|o|cfg(o).key?('retentionPolicy')},freq(g.map{|o|policy(o).values_at('retentionDisposalType','retentionDuration','retentionPeriodType').join(':')})]}
ids=%w[stepCounter columnCounter]
global=Hash.new{|h,k|h[k]=[]}
a.each{|o|cols(o).each{|col|global[col.fetch('columnReference').values_at(*ids)] << key(o)+'.'+col['name'].to_s}}
CSV.open('retention.csv','w') do |w|
 w<<%w[node type materialisation disposal duration period column_reference_matches column reference_status step_id column_id global_matches]
 c.each do |o|
  h=policy(o);ref=h['retentionDateColumn']
  found=cols(o).select{|col|ref && col['columnReference'].values_at(*ids)==ref.values_at(*ids)}
  status=if h.empty? then 'no policy'
  elsif !ref then 'no reference'
  elsif found.size==1 then 'local ID match'
  elsif cols(o).any?{|col|col.dig('columnReference','columnCounter')==ref['columnCounter']} then 'column ID only'
  else 'not matched locally' end
  pair=(ref||{}).values_at(*ids)
  w<<[key(o),kind(o),o['materializationType'],*h.values_at('retentionDisposalType','retentionDuration','retentionPeriodType'),found.size,found.map{|col|col['name']}.join(';'),status,*pair,global[pair].join(';')]
 end
end
res[:retention_resolution]=freq(CSV.read('retention.csv',headers:true).map{|row|[row['disposal'],row['column_reference_matches']].join(':')})
res[:retention_status]=freq(CSV.read('retention.csv',headers:true).map{|row|row['reference_status']})
res[:policy_sizes]=freq(c.map{|o|Array(cfg(o).dig('dataRetentionPolicy','items')).size})
res[:unflagged]=d.reject{|o|cols(o).any?{|x|x['isSurrogateKey']}}.map{|o|[o['name'],names(o).first,bk(o).first]}
res[:bkeys]=[d.count{|o|!bk(o).empty?},f.select{|o|bk(o).empty?}.map{|o|o['name']},e.count{|o|!bk(o).empty?},c.count{|o|!bk(o).empty?}]
res[:surrogates]=[d.count{|o|cols(o).any?{|x|x['isSurrogateKey']}},d.count{|o|cols(o).any?{|x|x['isSurrogateKey'] && x['nullable']==false}},freq(d.map{|o|cfg(o)['insertZeroKey'].inspect}),freq(d.select{|o|cfg(o)['insertZeroKey']}.map{|o|cfg(o)['insertZeroKeySurrogateKey'].inspect})]
res[:history]=d.group_by{|o|!tab(o) ? 'view' : (cols(o).any?{|x|x['isChangeTracking']} ? 'type2' : 'type1')}.transform_values{|g|g.size>5 ? g.size : g.map{|o|o['name']}}
res[:facts_desc]=[f.count{|o|o['description']=~/grain|one row per|each row/i},f.count{|o|o['description']=~/grain|one row per|each row|per\s/i}]
res[:width]=d.sort_by{|o|-cols(o).size}.first(3).map{|o|[o['name'],cols(o).size]}
res[:keynames]=freq(f.flat_map{|o|cols(o)}.select{|x|x['name']=~/_KEY$/}.map{|x|x['nullable'].inspect})
res[:coltests]=groups.map{|g|g.count{|o|cols(o).any?{|x|(x['appliedColumnTests']||{}).value?(true)}}}
res[:tests_enabled]=groups.map{|g|g.count{|o|cfg(o)['testsEnabled']}}
res[:zerofallback]=freq(a.flat_map{|o|cols(o).map{|x|next unless x['name']=~/KEY$/i; m=Array(x['sourceColumnReferences']).map{|s|s['transform'].to_s.match(/(COALESCE|IFNULL|NVL)\s*\(.*,\s*(0|-1|'0'|'-1')\s*\)/im)}.compact.first; [m[1].upcase,m[2]].join(':') if m}}.compact)
res[:hash]=freq(a.flat_map{|o|names(o).grep(/HASH|_HK$|_HASHKEY|HASHDIFF/i)})
res[:vault]=a.map{|o|o['name']}.grep(/^(HUB|LNK|LINK|SAT|PIT|BRIDGE|SATELLITE)_/i)
res[:hvr]=%w[HVR_CHANGE_TIME HVR_CHANGE_OP HVR_CHANGE_SEQUENCE].map{|n|r.count{|o|names(o).include?(n)}}+[r.count{|o|(%w[HVR_CHANGE_TIME HVR_CHANGE_OP HVR_CHANGE_SEQUENCE]-names(o)).empty?}]
cdc=e.select{|o|o['name'].include?('_CDC_')};curr=e.select{|o|o['name'].include?('_CURRENT_')}
cs=cdc.map{|o|key(o)}.to_set; us=curr.map{|o|key(o)}.to_set
res[:cdc]=[cdc.length,curr.length,cdc.count{|o|(%w[SOURCE_CHANGE_TIME SOURCE_CHANGE_OPERATION_NAME SOURCE_CHANGE_SEQUENCE IS_DELETED_FLAG]-names(o)).empty?},cdc.count{|o|names(o).include?('IS_LATEST_FLAG')},freq(cdc.map{|o|o['materializationType']}),e.count{|o|edges[key(o)].size<=1},freq(e.map{|o|o['name'].split('_')[1]}).sort_by{|k,v|-v}.first(4)]
res[:cdc_edges]=[arcs.count{|i,j|us.include?(i)&&layer(j)==2},arcs.count{|i,j|cs.include?(i)&&layer(j)==2},arcs.select{|i,j|cs.include?(i)&&layer(j)!=1}.map(&:first).uniq.size]
res[:cdc_detail]=[cdc.count{|o|!policy(o).empty?},cdc.count{|o|edges[key(o)].any?{|k|layer(k)==0}},%w[SOURCE_CHANGE_TIME SOURCE_CHANGE_OPERATION_NAME SOURCE_CHANGE_SEQUENCE IS_DELETED_FLAG].map{|n|cdc.count{|o|names(o).include?(n)}}]
res[:fact_load]=f.select{|o|bk(o).empty?}.map{|o|[key(o),kind(o),cfg(o)['preSQL'].to_s.strip[0,42],cfg(o)['truncateBefore']]}
res[:fact_fact]=f.select{|o|edges[key(o)].any?{|k|f.include?(all[k])}}.map{|o|o['name']}
res[:dp_paths]=p.select{|o|up(key(o),edges,true).any?{|k|layer(k)==1}}.size
res[:cycle]=a.any?{|o|up(key(o),edges).include?(key(o))}
res[:type32views]=c.count{|o|kind(o)=='32'&&o['name']=~/^DIM/&&o['materializationType']=='view'}
res[:review_examples]=%w[CURATED_DEFAULT.DIM_ICP_REGISTRY_HISTORY CURATED_SMARTMETER.DIMTRADINGPERIOD TRANSFORM_DEFAULT.TRANSFORM_DIM_ICP_REGISTRY_HISTORY_010 TRANSFORM_CUSTOMER.TRANSFORM_FACT_ELECTRICITY_CONNECTION_UNIT TRANSFORM_SMARTMETER.TRANSFORM_FACT_POWER_QUALITY_010].map{|k|o=all.fetch(k);[k,{description:o['description'],business_keys:bk(o),parents:edges[k],expressions:cols(o).select{|col|col['name']=~/^(EFFECTIVE_START_DATE|EFFECTIVE_END_DATE|DIM_EXPECTED_LIVENING_DATE_KEY|DIM_READING_DATE_KEY|DIM_TRADING_PERIOD_KEY|DIM_READING_UTC_TIME_KEY|DIM_READING_TIME_KEY|PRICINGPEAK)$/}.map{|col|[col['name'],col['description'],Array(col['sourceColumnReferences']).map{|s|s['transform']}]}}]}.to_h
CSV.open('current.csv','w') do |w|
 w<<%w[current parents cdc_parents mentions_latest mentions_deleted join_sql]
 curr.each{|o|deps=edges[key(o)];w<<[key(o),deps.size,deps.count{|k|cs.include?(k)},!!(sql(o)=~/IS_LATEST_FLAG/i),!!(sql(o)=~/IS_DELETED_FLAG/i),sql(o)]}
end
res[:current]=freq(CSV.read('current.csv',headers:true).map{|row|row.fields[1..4].join(':')})
res[:transform]=[freq(t.select{|o|kind(o)=='31'}.map{|o|[o['materializationType'],cfg(o)['truncateBefore']].join(':')}),t.count{|o|o['name'].start_with?('TRANSFORM_DIM')},t.count{|o|o['name'].start_with?('TRANSFORM_FACT')}]
res[:back]=freq(arcs.select{|i,j|layer(i)==3 && layer(j)==2}.map{|i,j|kind(all[i])})
res[:dim_t]=freq(arcs.select{|i,j|d.include?(all[i])&&layer(j)==2}.map{|i,j|j.split('.')[1].start_with?('TRANSFORM_FACT')})
res[:products]=[p.count{|o|o['materializationType']=='view'},p.count{|o|o['name']=~/^(FACT|DIM)/},p.count{|o|edges[key(o)].any? && edges[key(o)].all?{|k|layer(k)>=3}},freq(p.select{|o|edges[key(o)].any?{|k|layer(k)==1}}.map{|o|o['locationName']}),p.count{|o|edges[key(o)].empty?},arcs.count{|i,j|layer(i)==1&&layer(j)==4},arcs.count{|i,j|layer(i)==0&&layer(j)==4}]
res[:ancestry]=[d,f].map{|g|[false,true].map{|skip|g.count{|o|up(key(o),edges,skip).select{|k|layer(k)==0}.map{|k|k.split('.')[0]}.uniq.size>=2}}}
res[:legacy]=d.select{|o|edges[key(o)].any?{|k|k.start_with?('LEGACY_')}}.map{|o|o['name']}
res[:legacy_names]=c.count{|o|o['name']=~/^(DIM|FACT)[A-Z]/}
res[:views]=c.select{|o|kind(o)=='32'&&o['name']=~/^DIM/}.map{|o|[o['name'],edges[key(o)]]}
res[:report]=freq(c.select{|o|o['name']=~/REPORT|_OUTPUT|ANALYTICAL|SUMMARY/i}.map{|o|kind(o)})
res[:other]=c.reject{|o|%w[25 26 56].include?(kind(o))||o['name']=~/^(DIM|FACT)/i}.size
res[:nonlink]=a.count{|o|sql(o).include?('ref_no_link')}
res[:score]=File.read(report).split(/^## /).select{|b|b.lines.first.include?('scorecard:')}.map{|b|v=b.scan(/^\| \d+ \|[^|]+\| (\d+) \|/).flatten.map(&:to_i);[b.lines.first.strip,v,v.sum]}
fix=CSV.read(File.join(base,'independent-model-review/conflicts.csv'),headers:true)
rels=CSV.read(File.join(base,'data-model/model_relationships.csv'),headers:true)
patches={}
fix.each do |row|
 node=all.fetch(row['expression_node'])
 raise row.to_s unless cols(node).any?{|x|Array(x['sourceColumnReferences']).any?{|s|s['transform'].to_s.strip==row['expression'].strip}}
 raise row.to_s unless edges[key(node)].include?(row['alias_dimension'])
 patches[[row['child'],row['recorded_parent']]]=row['alias_dimension']
end
hits=0
rr=rels.map do |row|
 child=row['child_location']+'.'+row['child_entity'];col=row['child_column'];old=row['parent_location']+'.'+row['parent_dimension']
 newp=patches[[child+'.'+col,old]];hits+=1 if newp
 raise child unless names(all.fetch(child)).include?(col)&&all.key?(newp||old)
 [child,col,newp||old,row['evidence'],newp ? 'yes' : 'no']
end
fr=rr.select{|ch,*_|f.include?(all[ch])}
pairs=fr.map{|ch,_,par|[ch,par]}.uniq
parents=pairs.group_by(&:last)
res[:mapping]=[hits,rr.map{|ch,_,par|[ch,par]}.uniq.size,fr.size,fr.map{|ch,col,*_|[ch,col]}.uniq.size,freq(fr.map{|row|row[3]}),pairs.size,parents.size,parents.count{|k,v|v.size>=2},parents.select{|k,v|v.map{|ch,_|ch.split('.')[0]}.uniq.size>=2}.transform_values(&:size),pairs.count{|ch,par|!up(ch,edges).include?(par)},rr.select{|ch,*_|d.include?(all[ch])}.map{|ch,_,par|[ch,par]}.uniq.size]
res[:corrected_fact_pairs_by_location]=parents.transform_values{|v|v.map(&:first)}
res[:revisions]=patches.map{|(child,old),newpar|[child,old,newpar]}
CSV.open('fact_mappings.csv','w') do |w|
 w<<%w[fact column inferred_parent original_basis revised upstream nullable]
 fr.each{|ch,col,par,basis,rev|w<<[ch,col,par,basis,rev,up(ch,edges).include?(par),cols(all[ch]).find{|x|x['name']==col}['nullable']]}
end
res[:mapped_nullable]=freq(CSV.read('fact_mappings.csv',headers:true).map{|row|row['nullable']})
CSV.open('fact_review.csv','w') do |w|
 w<<%w[fact flagged_business_keys date_dimension broader_calendar date_like_columns description]
 f.each do |o|
  ps=pairs.select{|ch,_|ch==key(o)}.map{|_,par|par.split('.').last}
  w<<[key(o),bk(o).join(';'),ps.include?('DIM_DATE'),!(ps&%w[DIM_DATE DIM_MONTH DIM_FISCAL_PERIOD]).empty?,names(o).grep(/DATE|MONTH|PERIOD|YEAR/).join(';'),o['description']]
 end
end
res[:calendar]=CSV.read('fact_review.csv',headers:true).reject{|x|x['date_dimension']=='true'}.map{|row|[row['fact'],row['broader_calendar'],row['date_like_columns']]}
File.write('results.json',JSON.pretty_generate(res))
puts JSON.pretty_generate(res.reject{|k,_|[:template_checks,:templates,:views].include?(k)})
