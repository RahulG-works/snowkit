p = File.expand_path("dbg_sel.py", __dir__); s = File.read(p)
s.sub!("g = dg.Definitions(assets=[a, b, c]).resolve_asset_graph()", "src = dg.AssetSpec(dg.AssetKey(['RAW', 'SAP', 'S']))\na = a.replace_attributes(deps=[src.key])\n@dg.multi_asset(specs=[a, b, c], can_subset=True)\ndef coalesce_nodes(context):\n    pass\ng = dg.Definitions(assets=[coalesce_nodes, src]).resolve_asset_graph()") or abort "a"
File.write(p, s)
