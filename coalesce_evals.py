#!/usr/bin/env python3
"""Evals for the Coalesce repo review.

Usage
  python coalesce_evals.py <audit_output_dir> [--script coalesce_audit.py]
                           [--warehouse <folder of Snowflake result CSVs>]
                           [--out eval_results.csv]

Read-only. The findings and model evals need no extra packages. --script
also runs the audit script on a small made-up repo with known defects
(needs pyyaml).

Suites
  FINDING    Is the evidence for each reported issue in the export?
             After you fix an issue and rerun the audit, it reads FIXED?
  CONTROL    Things the review said are NOT problems. These should stay PASS.
  MODEL      Counts and structure claims about facts and dimensions.
  DETECTOR   Does the audit script catch planted defects, and stay quiet
             on clean code?
  GAP        Defects the review found by hand that the script cannot
             detect. A GAP result is expected until the script improves.
  WAREHOUSE  Do Snowflake results confirm or refute the findings?
  JUDGMENT   Needs a person. Printed as REVIEW, never scored.
"""
import argparse, csv, json, re, subprocess, sys, tempfile
from collections import Counter, defaultdict
from pathlib import Path

csv.field_size_limit(2**31 - 1)
RESULTS = []


def add(suite, id_, claim, status, expected="", actual=""):
    RESULTS.append(dict(suite=suite, id=id_, claim=claim, status=status, expected=str(expected), actual=str(actual)))


def rows(path):
    with open(path, newline="", encoding="utf-8-sig") as fh:
        return list(csv.DictReader(fh))


class Repo:
    """The audit export, indexed. Shares no code with coalesce_audit.py."""

    def __init__(self, d):
        self.nodes = {r["node"]: r for r in rows(d / "nodes.csv")}
        self.cols = defaultdict(list)
        for r in rows(d / "columns.csv"):
            self.cols[r["node"]].append(r)
        self.sql = defaultdict(list)
        for r in rows(d / "joins.csv"):
            self.sql[r["node"]].append(r["sql"])
        self.issues = rows(d / "issues.csv")
        self.up, self.down = defaultdict(set), defaultdict(set)
        for r in rows(d / "lineage.csv"):
            self.up[r["downstream"]].add(r["upstream"])
            self.down[r["upstream"]].add(r["downstream"])
        self.facts = [k for k, v in self.nodes.items() if v["type"].startswith("Fact")]
        self.dims = [k for k, v in self.nodes.items() if v["type"] == "Dimension"]

    def names(self, k):
        return {c["column"].upper() for c in self.cols[k]}

    def live(self, k):
        """SQL in use: leaves out switched-off override scripts."""
        return " ".join(q for q in self.sql[k] if "Override Create" not in q)

    def keys(self, k):
        return [c["column"] for c in self.cols[k] if c["key"] == "BK"]

    def reach(self, k, graph=None):
        graph, seen, todo = graph or self.down, set(), [k]
        while todo:
            for x in graph.get(todo.pop(), ()):
                if x not in seen:
                    seen.add(x); todo.append(x)
        return seen

    def loops(self):
        """Groups of nodes that can each reach the other."""
        seen, groups = set(), []
        for k in list(self.nodes):
            if k in seen: continue
            g = {x for x in self.reach(k) & self.reach(k, self.up)} | {k}
            seen |= g
            if len(g) > 1: groups.append(g)
        return groups


T, C, CC, M = "TRANSFORM_DEFAULT.TRANSFORM_", "CURATED_DEFAULT.", "CURATED_CUSTOMER.", "CURATED_SMARTMETER."
short = lambda k: k.split(".", 1)[1]
layer = lambda k: re.match("[A-Z]+", k).group()


def finding_evals(r):
    def f(id_, sev, claim, exists, actual=""):
        add("FINDING", id_, f"[{sev}] {claim}", "OPEN" if exists else "FIXED?", "evidence present", actual)

    a, src = T + "DIM_NETWORK_ASSET_030", T + "DIM_NETWORK_ASSET_SAP"
    f("F01", "High", "TRANSFORM_DIM_NETWORK_ASSET_030 uses LOCATION_SECURITY_CODE, which its source lacks",
      "LOCATION_SECURITY_CODE" in r.live(a) and src in r.nodes and "LOCATION_SECURITY_CODE" not in r.names(src),
      f"{len(r.reach(a))} nodes downstream")
    hits = [k for k in r.sql if re.search(r'"?EDW_TEST_\w+"?\s*\.', r.live(k))]
    f("F02", "High", "A cost node joins to the test database EDW_TEST_RAW", bool(hits), ", ".join(hits))
    for id_, d, c in (("F03", "DIMDDACONTRACT", "DDAREFERENCEID"), ("F04", "DIMDDAFILE", "FILENAME")):
        q = r.live(M + d); where = q.rsplit("WHERE", 1)[-1] if "WHERE" in q else ""
        f(id_, "High", f"{d} left joins to its own copy, then filters out unmatched (new) rows",
          "LEFT JOIN" in q and f'"{d}"."{c}" <>' in where and "NULL(" not in where.upper(), where.strip()[:90])
    g = T + "NETWORK_ASSET_GAS_MAINTENANCE_STANDARD_ACTIVITY_COSTS_02"
    old = {(s, c) for s in ("PLAN_ITEM", "PLAN_ITEM_CALL", "TASK")
           for k in [T + "DIM_NETWORK_ASSET_MAINTENANCE_" + s]
           for c in re.findall(r"\b" + short(k) + r"\.(\w+)", r.live(g)) if c.upper() not in r.names(k)}
    f("F05", "High", "Gas maintenance cost node uses column names its sources no longer have", bool(old), f"{len(old)} names")
    i = "TRANSFORM_SMARTMETER.TRANSFORM_EXPECTED_HALF_HOURLY_ICP_COUNT_010"
    f("F06", "High", "Expected ICP count node uses ROWISCURRENT, which DIMNETWORKICP lacks",
      '"ROWISCURRENT"' in r.live(i) and "ROWISCURRENT" not in r.names(M + "DIMNETWORKICP"))
    loops = r.loops()
    for id_, sev, name, probe in (
            ("F07", "High", "Maintenance planning loop", T + "FACT_NETWORK_ASSET_MAINTENANCE"),
            ("F08", "High", "Notification loop", T + "DIM_NETWORK_ASSET_NOTIFICATION"),
            ("F09", "Medium", "Network consumption reads its own earlier load", M + "FACT_NETWORK_CONSUMPTION"),
            ("F10", "Medium", "Controlling document header reads its own earlier load", C + "DIM_CONTROLLING_DOCUMENT_HEADER"),
            ("F11", "Medium", "EIEP1 electricity detail reads its own earlier load", "TRANSFORM_SMARTMETER.STAGE_EIEP1_ELECTRICITY_DETAIL"),
            ("F12", "Medium", "EIEP1 gas detail reads its own earlier load", "TRANSFORM_SMARTMETER.STAGE_EIEP1_GAS_DETAIL"),
            ("F13", "Medium", "SAP electricity forecast reads its own earlier load", "ENRICHED_DEFAULT.ENRICHED_S3_SAP_CDC_FORECAST_ELECTRICITY")):
        g = next((g for g in loops if probe in g), None)
        f(id_, sev, name, g is not None, f"{len(g)} nodes" if g else "no loop")
    mk = {short(k) for k in r.nodes if any("MAXKEY" in c["transform"] and c["column"].endswith("KEY") for c in r.cols[k])}
    f("F14", "Medium", "Smart meter dimensions build keys from the highest existing value", bool(mk), f"{len(mk)} nodes")
    nk = [short(k) for k in r.facts if not r.keys(k)]
    f("F15", "Medium", "Facts with no business key flagged", bool(nk), f"{len(nk)}: " + ", ".join(nk))
    wide = {short(k): len(r.keys(k)) for k in r.facts if len(r.keys(k)) >= 12}
    f("F16", "Medium", "Facts that need 12 or more key columns", bool(wide), wide)
    t = sum(r.nodes[k]["has_tests"] == "True" for k in r.facts + r.dims); n = len(r.facts + r.dims)
    f("F17", "Medium", "Fewer than half of facts and dimensions have a test", t < n / 2, f"{t} of {n}")
    dt = sorted(short(k) for k in r.sql if re.search(r"'20[12]\d-\d\d-\d\d", r.live(k)))
    f("F18", "Medium", "Fixed dates in join or filter SQL", bool(dt), f"{len(dt)} nodes")
    rate = [short(k) for k in r.nodes if any("0.0638" in c["transform"] for c in r.cols[k])]
    f("F19", "Low", "KPI rate 0.0638 is typed into the SQL", bool(rate), f"{len(rate)} nodes")
    br = [x for x in r.issues if x["rule"].startswith("Broken")]
    f("F20", "Low", "Columns with broken lineage", bool(br), len(br))
    z = "CURATED_SMARTMETER.FACT_HALF_HOURLY_ESTIMATED_USAGE"
    zero = [c["column"] for p in r.up[z] for c in r.cols[p] if c["column"] in ("DDA_FILE_KEY", "DDA_CONTRACT_KEY", "METER_DATA_PROVIDER_KEY") and c["transform"].strip() == "0"]
    f("F21", "Low", "Estimated usage fact has keys that are always 0", bool(zero), ", ".join(zero))


def control_evals(r):
    def c(id_, claim, ok, actual=""):
        add("CONTROL", id_, claim, "PASS" if ok else "FAIL", "true", actual)
    miss = [(a, b) for b in r.nodes for a in r.up[b] if a not in r.nodes]
    livebad = [f"{b} <- {a}" for a, b in miss if re.search(r"'" + re.escape(short(a)) + "'", r.live(b))]
    c("C01", "No live SQL refers to a missing node; only switched-off scripts do", not livebad, livebad or f"{len(miss)} missing, 0 in live SQL")
    q = r.live(M + "DIMTRANSFORMER")
    c("C02", "DIMTRANSFORMER keeps new rows, because its filter handles nulls", "IFNULL" in q.rsplit("WHERE", 1)[-1])
    k = [x for x in r.cols[C + "FACT_NETWORK_ASSET_MAINTENANCE"] if x["key"] == "BK"]
    c("C03", "Every key in the maintenance fact has a default value", bool(k) and all("COALESCE" in x["transform"].upper() for x in k), f"{len(k)} keys")
    ident = lambda s: re.search(r"cross\s+join", s, re.I)
    known = re.compile(r"cross\s+join\s+(lateral|\(\s*select|question_bounds|\{\{\s*ref\([^)]*(DIM_READING_TIME|DIMTRADINGPERIOD|DATES_TO_PROCESS|RESULT_130|VARIABLE_COST_040))", re.I)
    new = [short(n) for n in r.sql if any(ident(s) and len(re.findall(r"cross\s+join", s, re.I)) != len(known.findall(s)) for s in r.sql[n])]
    c("C04", "Every cross join matches a pattern already reviewed as deliberate", not new, new or "all reviewed")


ALIAS = {"DIM_COST_CENTER": "DIM_FINANCIAL_COST_CENTER", "DIM_COMPANY_CODE": "DIM_COMPANY", "DIM_NETWORK_ASSET_MAINTENANCE_TASK": "DIM_NETWORK_ASSET_MAINTENANCE_PLAN_TASK",
         "DIM_REQUESTOR_ACCOUNT": "DIM_CUSTOMER_ACCOUNT", "DIM_QUOTE_PAYER_ACCOUNT": "DIM_CUSTOMER_ACCOUNT", "DIM_CHANGE_TIME": "DIM_TIME_OF_DAY", "ENERGY_FLOW_DIRECTION": "DIMENERGYFLOWDIRECTION",
         "ICP_REGISTRY": "DIMICPREGISTRY", "NETWORK_ICP": "DIMNETWORKICP", "DDA_CONTRACT": "DIMDDACONTRACT", "DDA_FILE": "DIMDDAFILE", "METER_DATA_PROVIDER": "DIMMETERDATAPROVIDER",
         "METERDATAPROVIDERKEY": "DIMMETERDATAPROVIDER", "TRANSFORMER": "DIMTRANSFORMER"}


def links(r):
    """(fact, key column, base dimension or None) for every key in every fact."""
    cur = defaultdict(list)
    for k in r.nodes:
        if layer(k) == "CURATED" and short(k).startswith("DIM"): cur[short(k)].append(k)
    def base(k):
        while r.nodes[k]["type"] == "View":
            u = [a for a in r.up[k] if layer(a) == "CURATED" and short(a).startswith("DIM")]
            if len(u) != 1: break
            k = u[0]
        return k
    def find(c):
        s = re.sub("_KEY$", "", c)
        if s in ALIAS: return ALIAS[s]
        if s in cur: return s
        b = re.sub("^DIM_", "", s)
        if re.search("(^|_)DATE$", b): return "DIM_DATE"
        if re.search("(^|_)MONTH$", b): return "DIM_MONTH"
        return next((d for d in sorted(cur, key=len, reverse=True) if d.startswith("DIM_") and (b == d[4:] or b.endswith("_" + d[4:]))), None)
    for f in r.facts:
        for c in r.cols[f]:
            if c["column"].endswith("KEY"):
                d = find(c["column"])
                yield f, c["column"], (base(cur[d][0]) if d in cur else None)


def model_evals(r):
    def m(id_, claim, actual, expected):
        add("MODEL", id_, claim, "PASS" if actual == expected else "CHANGED", expected, actual)
    cnt = Counter(layer(k) for k in r.nodes)
    m("M01", "Nodes in the repo", len(r.nodes), 2398)
    m("M02", "Nodes per layer: raw+legacy, enriched, transform, curated, data products",
      (cnt["RAW"] + cnt["LEGACY"], cnt["ENRICHED"], cnt["TRANSFORM"], cnt["CURATED"], cnt["DP"]), (514, 806, 614, 238, 226))
    m("M03", "Facts and dimensions", (len(r.facts), len(r.dims)), (43, 128))
    ln = list(links(r)); used = defaultdict(set)
    zero = {("FACT_HALF_HOURLY_ESTIMATED_USAGE", c) for c in ("DDA_FILE_KEY", "DDA_CONTRACT_KEY", "METER_DATA_PROVIDER_KEY")}
    conf = [(f, c, d) for f, c, d in ln if d and d in r.reach(f, r.up) and (short(f), c) not in zero]
    for f, c, d in ln:
        if (short(f), c) not in zero: used[d].add(f)
    m("M04", "Every fact key resolves to a dimension (unresolved keys)", sum(d is None for *_, d in ln), 0)
    m("M05", "Fact keys, dimensions linked, links confirmed by lineage", (len(ln), len({d for *_, d in ln}), len(conf)), (298, 110, 290))
    m("M06", "Dimensions shared by two or more facts", sum(len(v) > 1 for v in used.values()), 40)
    m("M07", "Facts linked to DIM_ICP", len(used[C + "DIM_ICP"]), 13)
    un = [d for d in r.dims if d not in {x for *_, x in ln}]
    m("M08", "Dimensions no fact links to, and those nothing reads", (len(un), sum(not r.down[d] for d in un)), (18, 5))
    m("M09", "Dimensions with a business key", sum(bool(r.keys(d)) for d in r.dims), 128)
    m("M10", "Dimensions with a surrogate key flagged", sum(any(c["key"] == "SK" for c in r.cols[d]) for d in r.dims), 109)
    m("M11", "Dimensions versioned by Coalesce (Type 2)", sum("SYSTEM_VERSION" in r.names(d) for d in r.dims), 4)
    au = lambda ks: sum({"SYSTEM_CREATE_DATE", "SYSTEM_UPDATE_DATE"} <= r.names(k) for k in ks)
    m("M12", "Dimensions and facts with audit dates", (au(r.dims), au(r.facts)), (118, 37))
    m("M13", "Facts loaded from a single step", sum(len(r.up[f]) == 1 for f in r.facts), 42)
    m("M14", "Curated dimension views", sum(v["type"] == "View" and layer(k) == "CURATED" and short(k).startswith("DIM") for k, v in r.nodes.items()), 29)


# ---- Detector evals: a made-up repo where the right answer is known ----------
def fixture(root):
    n = root / "nodes"; n.mkdir(parents=True)
    ids = {}
    def node(loc, name, typ, cols, join="", deps=(), **op):
        nid = f"id-{name}"; out = []
        for c in cols:
            c = dict(c); s = c.pop("src", None); tr = c.pop("tr", "")
            c.setdefault("dataType", "NUMBER(38,0)"); c.setdefault("nullable", False)
            c["columnReference"] = dict(stepCounter=nid, columnCounter=f"{name}.{c['name']}")
            c["sourceColumnReferences"] = [dict(columnReferences=[dict(stepCounter=f"id-{s[0]}", columnCounter=f"{s[0]}.{s[1]}")] if s else [], transform=tr)]
            out.append(c)
        ov = op.pop("customSQL", "")
        body = dict(id=nid, name=name, operation=dict(locationName=loc, sqlType=typ, description="x", materializationType="table", **op,
                    metadata=dict(columns=out, appliedNodeTests=op.get("tests_", []), sourceMapping=[dict(customSQL=dict(customSQL=ov), join=dict(joinCondition=join),
                    dependencies=[dict(locationName=a, nodeName=b) for a, b in deps])])))
        (n / f"{loc}-{name}.yml").write_text(json.dumps(body), encoding="utf-8")   # JSON is valid YAML
    K = lambda **k: dict(name="ID", isBusinessKey=True, **k)
    R = lambda l, x: "{{ ref('%s', '%s') }}" % (l, x)
    A = lambda name, **k: dict(name=name, **k)
    good = dict(tests_=[dict(name="t")])
    node("RAW", "SRC", "Source", [A("ID"), A("AMT")])
    node("RAW", "SRC_UNUSED", "Source", [A("UNUSED_COL")])
    node("STG", "CLEAN_STAGE", "Stage", [A("ID", src=("SRC", "ID")), A("AMT", src=("SRC", "AMT"))], f"FROM {R('RAW','SRC')} S")
    node("DW", "CLEAN_DIM", "Dimension", [K(src=("CLEAN_STAGE", "ID"))], f"FROM {R('STG','CLEAN_STAGE')} S", **good)
    node("DW", "CLEAN_FACT", "Fact", [K(src=("CLEAN_STAGE", "ID"))], f"FROM {R('STG','CLEAN_STAGE')} S JOIN {R('DW','CLEAN_DIM')} D ON D.ID = S.ID", **good)
    st = f"FROM {R('STG','CLEAN_STAGE')} S"
    node("DW", "P_HARDCODED", "Fact", [K()], st + ' JOIN "OTHER_DB"."S"."T" X ON X.ID = S.ID', **good)
    node("DW", "P_LOOP_A", "Transform", [A("ID")], f"FROM {R('DW','P_LOOP_B')} B")
    node("DW", "P_LOOP_B", "Transform", [A("ID")], f"FROM {R('DW','P_LOOP_A')} A")
    node("DW", "N_BELOW_LOOP", "Transform", [A("ID")], f"FROM {R('DW','P_LOOP_A')} A")
    node("DW", "N_NO_LINK", "Transform", [A("ID")], st + " WHERE 1 > (SELECT COUNT(*) FROM {{ ref_no_link('DW', 'N_NO_LINK_T') }})")
    node("DW", "N_NO_LINK_T", "Transform", [A("ID")], f"FROM {R('DW','N_NO_LINK')} A")
    node("DW", "P_MISSING", "Fact", [K()], f"FROM {R('STG','GONE')} G", **good)
    node("DW", "P_NODE_GONE", "Transform", [A("ID", src=("DELETED", "ID"))], st)
    node("DW", "P_COL_GONE", "Transform", [A("ID", src=("CLEAN_STAGE", "OLD_COL"))], st)
    node("DW", "P_NO_BK", "Fact", [A("ID")], st, **good)
    node("DW", "P_NO_TEST", "Dimension", [K()], st)
    node("DW", "P_NULL_BK", "Dimension", [K(nullable=True)], st, **good)
    node("DW", "P_DUP_COL", "Transform", [A("X"), A("X")], st)
    node("DW", "P_TYPE_1", "Transform", [A("MIXED", dataType="VARCHAR(5)"), A("LEN", dataType="VARCHAR(5)")], st)
    node("DW", "P_TYPE_2", "Transform", [A("MIXED", dataType="NUMBER(5,0)"), A("LEN", dataType="VARCHAR(9)")], st)
    node("DW", "P_CROSS", "Transform", [A("ID")], st + f" CROSS JOIN {R('DW','CLEAN_DIM')} D")
    node("DW", "P_STAR", "Transform", [A("ID")], f"FROM (SELECT * FROM {R('STG','CLEAN_STAGE')}) S")
    node("DW", "P_OVERRIDE", "Transform", [A("ID")], st, overrideSQL=True)
    node("STG", "P_DEAD_STAGE", "Stage", [A("ID", src=("SRC", "ID"))], f"FROM {R('RAW','SRC')} S")
    node("DW", "P_DIRECT", "Dimension", [K()], f"FROM {R('RAW','SRC')} S", **good)
    for i in range(9): node("DW", f"W{i}", "Transform", [A("ID")], st)
    node("DW", "P_WIDE", "Transform", [A("ID")], "FROM " + " JOIN ".join(f"{R('DW', f'W{i}')} T{i}" for i in range(9)))
    (n / "DW-SQLNODE.sql").write_text('@id("id-SQLNODE")\n@nodeType("Stage")\nSELECT S.ID AS ID FROM ' + R("STG", "CLEAN_STAGE") + " S\n", encoding="utf-8")
    node("DW", "N_FROM_SQL", "Transform", [A("ID", src=("SQLNODE", "ID"))], f"FROM {R('DW','SQLNODE')} S")
    (n / "DW-P_BAD_YAML.yml").write_text("a: [1\nb: }", encoding="utf-8")
    # Defects the review found by reading SQL
    node("DW", "G_ALIAS_COL", "Transform", [A("ID", tr="S.NOT_THERE")], f"FROM {R('STG','CLEAN_STAGE')} S JOIN {R('DW','CLEAN_DIM')} D ON D.ID = S.NOT_THERE")
    node("DW", "G_NULL_FILTER", "Dimension", [K()], st + " LEFT JOIN {{ ref_no_link('DW', 'G_NULL_FILTER') }} D ON D.ID = S.ID WHERE D.ID <> 0", **good)
    node("DW", "G_DORMANT", "Transform", [A("ID")], st, overrideSQL=False, customSQL="{{ stage('Override Create SQL') }} CREATE VIEW " + R("DW", "OLD_NAME") + " AS SELECT 1")
    node("DW", "G_CUSTOM_FACT", "Fact - Looped Load", [A("ID")], st, **good)
    node("DW", "G_MAX_KEY", "Dimension", [K(), A("SKEY", tr="ROW_NUMBER() OVER (ORDER BY S.ID) + NVL(M.MAXKEY,0)")], st + " CROSS JOIN (SELECT MAX(SKEY) AS MAXKEY FROM {{ ref_no_link('DW', 'G_MAX_KEY') }}) M", **good)


def detector_evals(script):
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp); fixture(tmp / "repo")
        p = subprocess.run([sys.executable, str(Path(script).resolve()), str(tmp / "repo"), str(tmp / "out")], capture_output=True, text=True, encoding="utf-8", errors="replace")
        if p.returncode:
            add("DETECTOR", "D00", "Audit script runs on the test repo", "FAIL", "exit code 0", (p.stderr or p.stdout).strip().splitlines()[-1:]); return
        got = defaultdict(set); detail = defaultdict(str)
        for x in rows(tmp / "out" / "issues.csv"):
            got[x["node"].split(".")[-1]].add(x["rule"]); detail[x["rule"]] += x["detail"] + ";"
    pos = [("P_HARDCODED", "Hardcoded table reference"), ("P_LOOP_A", "In a dependency cycle"), ("P_LOOP_B", "In a dependency cycle"), ("P_MISSING", "Missing upstream node"),
           ("P_NODE_GONE", "Broken lineage: source node removed"), ("P_COL_GONE", "Broken lineage: source column removed"), ("P_NO_BK", "No business key flagged"), ("P_NO_TEST", "No tests"),
           ("P_NULL_BK", "Nullable business key"), ("P_DUP_COL", "Duplicate column name"), ("P_CROSS", "CROSS JOIN"), ("P_STAR", "SELECT *"), ("P_OVERRIDE", "Override SQL in use"),
           ("P_DEAD_STAGE", "Dead-end stage"), ("P_DIRECT", "Reads source directly"), ("P_WIDE", "Wide join"), ("SRC_UNUSED", "Unused source"), ("yml", "Invalid YAML")]
    for i, (n, rule) in enumerate(pos, 1):
        add("DETECTOR", f"D{i:02}", f"Catches: {rule} ({n})", "PASS" if rule in got[n] else "FAIL", rule, "; ".join(sorted(got[n])) or "nothing")
    i = len(pos) + 1
    add("DETECTOR", f"D{i:02}", "Catches: Conflicting data type (text vs number)", "PASS" if "MIXED:" in detail["Conflicting data type"] else "FAIL", "MIXED")
    neg = [("CLEAN_DIM", None), ("CLEAN_FACT", None), ("CLEAN_STAGE", None), ("N_BELOW_LOOP", "In a dependency cycle"), ("N_NO_LINK", "In a dependency cycle"), ("N_FROM_SQL", "Broken lineage: source node removed")]
    for n, rule in neg:
        i += 1; bad = got[n] if rule is None else got[n] & {rule}
        add("DETECTOR", f"D{i:02}", f"Stays quiet: {n}" + (f" is not '{rule}'" if rule else " has no issues"), "FAIL" if bad else "PASS", "nothing", "; ".join(sorted(bad)) or "nothing")
    i += 1
    add("DETECTOR", f"D{i:02}", "Stays quiet: a length difference is not a type conflict", "FAIL" if re.search(r"\bLEN:", detail["Conflicting data type"]) else "PASS", "nothing")
    gaps = [("G_ALIAS_COL", "SQL uses a column its source lacks", lambda s: any("column" in x.lower() and "lineage" not in x.lower() for x in s)),
            ("G_NULL_FILTER", "Filter cancels a left join and drops new rows", lambda s: any("left join" in x.lower() or "filter" in x.lower() for x in s)),
            ("G_DORMANT", "Switched-off override script should not count as a missing node", lambda s: "Missing upstream node" not in s),
            ("G_CUSTOM_FACT", "Custom fact type with no business key", lambda s: "No business key flagged" in s),
            ("G_MAX_KEY", "Key built from the highest existing value", lambda s: any("key" in x.lower() and "max" in x.lower() for x in s))]
    for j, (n, claim, ok) in enumerate(gaps, 1):
        add("GAP", f"G{j:02}", claim, "PASS" if ok(got[n]) else "GAP", "handled", "; ".join(sorted(got[n])) or "nothing reported")


# ---- Warehouse evals: graded from the Snowflake result files ------------------
def num(x):
    try: return float(str(x).replace(",", "") or 0)
    except ValueError: return 0.0


def warehouse_evals(folder):
    seen = {}
    if folder:
        for p in sorted(Path(folder).glob("*.csv")):
            try: d = rows(p)
            except (OSError, UnicodeDecodeError): continue
            if d: seen.setdefault(frozenset(k.upper() for k in d[0]), []).append([{k.upper(): v for k, v in x.items()} for x in d])
    def w(id_, claim, header, grade):
        sets = [d for h, ds in seen.items() if set(header) <= h for d in ds]
        if not sets: add("WAREHOUSE", id_, claim, "NOT RUN", "Snowflake result"); return
        s, a = grade([x for d in sets for x in d]); add("WAREHOUSE", id_, claim, s, "", a)
    def missing(d):
        t = [x for x in d if num(x["TABLE_EXISTS"]) == 1]
        if not t: return "INCONCLUSIVE", "no source table found in the database searched"
        bad = [x["USED_BY"] for x in t if num(x["FOUND"]) == 0]
        # one of the four rows is enough to confirm part of the finding, so say how many
        return ("CONFIRMED" if bad else "REFUTED"), f"{len(bad)} of {len(t)} tested columns are missing: " + ", ".join(sorted(set(bad)))
    w("W01", "Check 1: columns used by the SQL are missing", ["TABLE_EXISTS", "FOUND", "USED_BY"], missing)
    w("W02", "Check 3: new contracts and files are missing", ["IN_STAGING", "MISSING"], lambda d:
      ("INCONCLUSIVE", "staging is empty") if not any(num(x["IN_STAGING"]) for x in d) else
      (("CONFIRMED" if any(num(x["MISSING"]) for x in d) else "REFUTED"), ", ".join(f"{x['DIMENSION']} {x['MISSING']} of {x['IN_STAGING']}" for x in d)))
    w("W03", "Check 4a: test order lines differ from production", ["PRODUCTION_LINES", "MISSING_FROM_TEST"], lambda d:
      (("CONFIRMED" if any(num(x["MISSING_FROM_TEST"]) + num(x["DIFFERENT_DESCRIPTION"]) for x in d) else "REFUTED"),
       "; ".join(f"{x['MISSING_FROM_TEST']} missing and {x['DIFFERENT_DESCRIPTION']} different of {x['PRODUCTION_LINES']}" for x in d)))
    w("W04", "Check 4b: cost is on the wrong side of the KPI split", ["COST_LINES_AFFECTED"], lambda d:
      (("CONFIRMED" if any(num(x["COST_LINES_AFFECTED"]) for x in d) else "REFUTED"), f"{d[0]['COST_LINES_AFFECTED']} lines"))
    zero = lambda col, name: lambda d: (("CONFIRMED" if any(num(x[col]) for x in d) else "REFUTED"), ", ".join(f"{x[name]} {x[col]}" for x in d if num(x[col])) or "none")
    w("W05", "Check 6: generated keys are duplicated", ["DUPLICATE_KEYS"], zero("DUPLICATE_KEYS", "DIMENSION"))
    w("W06", "Check 7: business keys are duplicated", ["DUPLICATES", "NULLS"], zero("DUPLICATES", "DIMENSION"))
    w("W07", "Check 8: a default row is missing", ["DEFAULT_ROWS"], lambda d:
      (("CONFIRMED" if any(num(x["DEFAULT_ROWS"]) == 0 for x in d) else "REFUTED"), ", ".join(x["DIMENSION"] for x in d if num(x["DEFAULT_ROWS"]) == 0) or "all present"))
    w("W08", "Check 9: fact rows point to no dimension row", ["ORPHANS", "KEY_COLUMN"], zero("ORPHANS", "KEY_COLUMN"))
    w("W09", "Check 10a: fact rows are repeated", ["REPEATED_KEYS", "EXTRA_ROWS"], zero("EXTRA_ROWS", "FACT"))


def judgment():
    for i, q in enumerate((
            "Do data owners agree with the High, Medium and Low ratings?",
            "Is the grain described for each fact correct, as confirmed by its owner?",
            "Do the six subject areas match how the business talks about its data?",
            "Are the three nodes with outdated column names still scheduled, or already retired?",
            "Are the fixed dates (such as 2026-04-01) deliberate business rules?",
            "Does each proposed fix give the expected result in a non-production environment?"), 1):
        add("JUDGMENT", f"J{i:02}", q, "REVIEW")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("audit_dir", type=Path); ap.add_argument("--script"); ap.add_argument("--warehouse"); ap.add_argument("--out", default="eval_results.csv")
    a = ap.parse_args()
    need = [f for f in ("nodes.csv", "columns.csv", "joins.csv", "lineage.csv", "issues.csv") if not (a.audit_dir / f).is_file()]
    if need: sys.exit(f"Not found in {a.audit_dir}: {', '.join(need)}")
    print("Reading the audit export...", flush=True)
    r = Repo(a.audit_dir)
    finding_evals(r); control_evals(r); model_evals(r)
    if a.script: detector_evals(a.script)
    warehouse_evals(a.warehouse); judgment()
    with open(a.out, "w", newline="", encoding="utf-8-sig") as fh:
        w = csv.DictWriter(fh, fieldnames=list(RESULTS[0])); w.writeheader(); w.writerows(RESULTS)
    last = None
    for x in RESULTS:
        if x["suite"] != last: last = x["suite"]; print(f"\n{last}")
        print(f"  {x['status']:<13}{x['id']}  {x['claim']}" + (f"  ({x['actual'][:100]})" if x["actual"] and x["status"] not in ("PASS",) else ""))
    print("\nSUMMARY")
    for s in dict.fromkeys(x["suite"] for x in RESULTS):
        print(f"  {s:<10}" + ", ".join(f"{n} {k}" for k, n in Counter(x["status"] for x in RESULTS if x["suite"] == s).items()))
    print(f"\nSaved to {a.out}")
    sys.exit(1 if any(x["status"] in ("FAIL", "CHANGED") for x in RESULTS) else 0)


if __name__ == "__main__":
    main()
