Dir.chdir(File.expand_path("..", __dir__))
f = "05-integrity-checks/README.md"; s = File.read(f)
a = "Severity rule: ERROR where the export gives a firm basis (a flagged key, a surrogate key, a verified lookup) and the failure makes results wrong; WARN where the rule is inferred, where the outcome is a policy question, or where a non-zero result may be legitimate."
b = "Severity rule: ERROR where the export gives a firm basis and a failure makes results wrong. That covers keys flagged as surrogate or business keys, the configured zero-key member, lookups read from a SQL expression or column lineage, role views that are plain projections, and the hard history rules (overlap, start after end, duplicate version). WARN where the key or lookup is inferred from naming only, where the outcome is a policy question (retention, legacy coverage), or where a non-zero result may be legitimate (null foreign keys, gaps, shared boundaries)."
s.sub!(a, b) or abort "nosub"; File.write(f, s)
