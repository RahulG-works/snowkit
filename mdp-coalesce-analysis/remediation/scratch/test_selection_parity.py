# Builds the whole export as placeholder Dagster assets (keys, dependencies, subgraph tags) and resolves each translated
# job selection, then compares the result with the static evaluation of the Coalesce selector. Nothing is executed.
import csv, sys, collections
import dagster as dg
d = sys.argv[1]; rd = lambda f: list(csv.DictReader(open(f"{d}/{f}", newline="")))
inv = rd("node_migration_inventory.csv"); deps = collections.defaultdict(list); tags = collections.defaultdict(dict)
for r in rd("asset_dependencies.csv"):
    if r["basis"] == "Coalesce graph": deps[r["downstream_asset_key"]].append(r["upstream_asset_key"])
for r in rd("subgraph_membership.csv"): tags[r["asset_key"]][r["dagster_tag_key"]] = "true"
K = lambda s: dg.AssetKey(s.split("/"))
import warnings; warnings.filterwarnings("ignore")
issrc = {r["suggested_asset_key"]: r["node_type"] == "Source" for r in inv}
mk = lambda r: dg.AssetSpec(K(r["suggested_asset_key"]), deps=[K(u) for u in deps[r["suggested_asset_key"]]], tags=tags[r["suggested_asset_key"]])
sources = [mk(r) for r in inv if r["node_type"] == "Source"]
@dg.multi_asset(specs=[mk(r) for r in inv if r["node_type"] != "Source"], can_subset=True, name="coalesce_nodes")
def coalesce_nodes(context):
    pass
defs = dg.Definitions(assets=[coalesce_nodes] + sources); dg.Definitions.validate_loadable(defs); g = defs.resolve_asset_graph()
print("assets", len(g.get_all_asset_keys()), "dependency edges", sum(len(v) for v in deps.values()), "tagged assets", len(tags))
member = collections.defaultdict(set); node2key = {r["node"]: r["suggested_asset_key"] for r in inv}
for r in rd("job_node_membership.csv"): member[r["coalesce_job"]].add(node2key[r["node"]])
out = []; same = 0
for j in rd("job_selector_inventory.csv"):
    try:
        got = {"/".join(k.path) for k in dg.AssetSelection.from_string(j["dagster_selection_sketch"], include_sources=True).resolve(g) if not issrc["/".join(k.path)]}; err = ""
    except Exception as e:
        got = set(); err = type(e).__name__ + ": " + str(e)[:160]
    exp = {k for k in member[j["coalesce_job"]] if not issrc[k]}; ok = (got == exp) and not err; same += ok
    out.append([j["coalesce_job"], len(exp), len(got), "yes" if ok else "no", len(exp - got), len(got - exp), err])
    if not ok: print("DIFF", j["coalesce_job"], len(exp), len(got), err, sorted(exp - got)[:3], sorted(got - exp)[:3])
with open(f"{d}/job_selection_parity.csv", "w", newline="") as f:
    w = csv.writer(f); w.writerow(["coalesce_job", "non_source_nodes_from_coalesce_selector", "non_source_assets_from_dagster_selection", "identical", "missing_in_dagster", "extra_in_dagster", "error"]); w.writerows(out)
print("jobs", len(out), "identical", same)
