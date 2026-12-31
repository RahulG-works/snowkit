p = File.expand_path("../gen06.rb", __dir__); s = File.read(p)
s.sub!(%q|ors << cur; [ors.compact.reduce(Set.new) { \|a, b\| a \| b }, issues, pieces.join(" "), n]|, %q|ors << cur
  dangling = false; (pieces.pop; dangling = true) while %w[and or].include?(pieces.last); (pieces.shift; dangling = true) while %w[and or].include?(pieces.first)
  issues << "selector has a dangling AND/OR, dropped in the translation" if dangling
  [ors.compact.reduce(Set.new) { \|a, b\| a \| b }, issues, pieces.join(" "), n]|) or abort "a"
File.write(p, s)
t = File.expand_path("test_selection_parity.py", __dir__); s = File.read(t)
s.sub!(%q|specs = [dg.AssetSpec(K(r["suggested_asset_key"]), deps=[K(u) for u in deps[r["suggested_asset_key"]]], tags=tags[r["suggested_asset_key"]]) for r in inv]
defs = dg.Definitions(assets=specs)|, %q|import warnings; warnings.filterwarnings("ignore")
issrc = {r["suggested_asset_key"]: r["node_type"] == "Source" for r in inv}
mk = lambda r: dg.AssetSpec(K(r["suggested_asset_key"]), deps=[K(u) for u in deps[r["suggested_asset_key"]]], tags=tags[r["suggested_asset_key"]])
sources = [mk(r) for r in inv if r["node_type"] == "Source"]
@dg.multi_asset(specs=[mk(r) for r in inv if r["node_type"] != "Source"], can_subset=True, name="coalesce_nodes")
def coalesce_nodes(context):
    pass
defs = dg.Definitions(assets=[coalesce_nodes] + sources)|) or abort "b"
s.sub!(%q|dg.AssetSelection.from_string(j["dagster_selection_sketch"]).resolve(g)}|, %q|dg.AssetSelection.from_string(j["dagster_selection_sketch"], include_sources=True).resolve(g) if not issrc["/".join(k.path)]}|) or abort "c"
s.sub!(%q|exp = member[j["coalesce_job"]]; ok|, %q|exp = {k for k in member[j["coalesce_job"]] if not issrc[k]}; ok|) or abort "d"
s.sub!(%q|"nodes_from_coalesce_selector", "assets_from_dagster_selection"|, %q|"non_source_nodes_from_coalesce_selector", "non_source_assets_from_dagster_selection"|) or abort "e"
File.write(t, s)
