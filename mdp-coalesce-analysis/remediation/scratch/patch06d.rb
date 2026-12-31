p = File.expand_path("../gen06.rb", __dir__); s = File.read(p)
s.sub!(%q|akey = lambda { \|n\| m = pmap[n.loc]; [m["database"].sub(/\AEDW_PROD_/, ""), m["schema"], n.name].join("/") }|, %q|akey = lambda { \|n\| m = pmap[n.loc]; [m["database"].sub(/\AEDW_PROD_/, ""), m["schema"], n.name].map { \|x\| x.gsub(/[^A-Za-z0-9_]/, "_") }.join("/") }
odd = v.select { \|n\| n.name !~ /\A[A-Za-z0-9_]+\z/ }; puts "names outside [A-Za-z0-9_]: #{odd.length} #{freq(odd.map(&:layer)).inspect} e.g. #{odd.first(4).map(&:key).inspect}; chars #{odd.flat_map { \|n\| n.name.scan(/[^A-Za-z0-9_]/) }.uniq.inspect}"|) or abort "a"
s.sub!(%q|%(key:"#{pmap[loc]['database'].sub(/\AEDW_PROD_/, '')}/#{pmap[loc]['schema']}/#{nm}")|, %q|%(key:"#{pmap[loc]['database'].sub(/\AEDW_PROD_/, '')}/#{pmap[loc]['schema']}/#{nm.gsub(/[^A-Za-z0-9_*]/, '_')}")|) or abort "b"
File.write(p, s)
e = File.expand_path("../06-dagster-migration/dagster_checks_from_manifest.py", __dir__); s = File.read(e)
s.sub!(%q|    return dg.AssetKey([database.removeprefix(f"{ENV}_"), schema, table])|, %q|    # Dagster names allow letters, digits and underscores only; a few Snowflake names in the export contain other characters.
    return dg.AssetKey([re.sub(r"[^A-Za-z0-9_]", "_", part) for part in (database.removeprefix(f"{ENV}_"), schema, table)])|) or abort "c"
s.sub!("import os\nimport sys\n", "import os\nimport re\nimport sys\n") or abort "d"
File.write(e, s)
