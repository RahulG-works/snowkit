p = File.expand_path("dbg_sel.py", __dir__); s = File.read(p)
s.sub!("dg.AssetSelection.from_string(s).resolve(g)", "dg.AssetSelection.from_string(s, include_sources=True).resolve(g)") or abort "a"
s.sub!("import dagster as dg", "import dagster as dg, inspect, warnings\nwarnings.filterwarnings('ignore')\nprint(inspect.signature(dg.AssetSelection.from_string))") or abort "b"
File.write(p, s)
