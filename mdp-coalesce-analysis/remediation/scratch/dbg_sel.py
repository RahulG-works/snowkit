import dagster as dg, inspect, warnings
warnings.filterwarnings('ignore')
print(inspect.signature(dg.AssetSelection.from_string))
a = dg.AssetSpec(dg.AssetKey(["CURATED", "DEFAULT", "A"]), tags={"coalesce_subgraph/daa-24-lv": "true", "plain": "x"})
b = dg.AssetSpec(dg.AssetKey(["CURATED", "DEFAULT", "B"]), deps=[a.key], tags={"coalesce_subgraph/other_x": "true"})
c = dg.AssetSpec(dg.AssetKey(["CURATED", "DEFAULT", "C"]), deps=[b.key])
src = dg.AssetSpec(dg.AssetKey(['RAW', 'SAP', 'S']))
a = a.replace_attributes(deps=[src.key])
@dg.multi_asset(specs=[a, b, c], can_subset=True)
def coalesce_nodes(context):
    pass
g = dg.Definitions(assets=[coalesce_nodes, src]).resolve_asset_graph()
for s in ['tag:"coalesce_subgraph/daa-24-lv"="true"', 'tag:"coalesce_subgraph/daa-24-lv"', 'tag:"plain"="x"', 'tag:"plain"', '+key:"CURATED/DEFAULT/C"', '(+key:"CURATED/DEFAULT/C") and not (+key:"CURATED/DEFAULT/A")', '+key:"CURATED/DEFAULT/C" and not +key:"CURATED/DEFAULT/A"', 'key:"CURATED/DEFAULT/A"+ and +key:"CURATED/DEFAULT/B"', 'key:"CURATED/DEFAULT/A" or key:"CURATED/DEFAULT/B" and key:"CURATED/DEFAULT/B"', 'key:"*/C" or key:"CURATED/DEFAULT/*B"', 'key:"CURATED/DEFAULT/NOPE" or key:"CURATED/DEFAULT/A"', '(key:"CURATED/DEFAULT/A" or key:"CURATED/DEFAULT/B") and not (key:"CURATED/DEFAULT/B" or key:"CURATED/DEFAULT/Z")']:
    try: print(s, "=>", sorted(k.path[-1] for k in dg.AssetSelection.from_string(s, include_sources=True).resolve(g)))
    except Exception as e: print(s, "=> ERR", type(e).__name__, str(e)[:150])
