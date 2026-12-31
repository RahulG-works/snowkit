s = File.read("checks.rb")
s.sub!(%q{require_relative "../lib"; require_relative "../resolve"}, %q{require_relative "lib"; require_relative "resolve"; require_relative "checks_ret"}) or abort "x0"
s.sub!(%q{  return nil if %w[DIM_ICP_VECTOR_HISTORY DIM_ICP_REGISTRY_HISTORY].include?(d.name)}, %q{  return nil if %w[DIM_ICP_VECTOR_HISTORY DIM_ICP_REGISTRY_HISTORY].include?(d.name) || d.name =~ /\ABRIDGE/}) or abort "x1"
s.sub!(/  cs\nend\n\z/, %q{  add.("RET", "01", "RETENTION_TAG_EXCEPTION", "curated tables with a retention policy", "WARN", "expected values rendered from the export; ACCOUNT_USAGE latency applies", "RETENTION_POLICY tag is present with the configured policy and a date column", "SELECT * FROM (#{retention_tag_sql(ret, map)}) WHERE STATUS <> 'OK'")
  cs
end
}) or abort "x2"
File.write("checks.rb", s)
