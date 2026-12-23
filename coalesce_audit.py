#!/usr/bin/env python3
"""Reverse-engineer a Coalesce (coalesce.io) repo. Read-only; metadata only.

Usage: pip install pyyaml
       python coalesce_audit.py <repo> [output_dir]
Writes: nodes.csv, columns.csv, lineage.csv, joins.csv, issues.csv, lineage.mmd, summary.txt
"""
import csv, re, sys
from collections import Counter, defaultdict
from pathlib import Path
import yaml

LOADER = getattr(yaml, "CSafeLoader", yaml.SafeLoader)  # C parser is much faster when available

REF = re.compile(r"""ref(_no_link)?\(\s*['"]([^'"]*)['"]\s*,\s*['"]([^'"]+)['"]\s*\)""")
HARD = re.compile(r"""\b(?:from|join)\s+("?\w+"?\."?\w+"?(?:\."?\w+"?)?)""", re.I)
ANN = re.compile(r"^\s*@(\w+)(?:\((.*)\))?\s*$", re.M)
LAYER = {"source": 0, "stage": 1, "persistentstage": 1, "work": 1, "dimension": 2, "fact": 2, "view": 2}


def find(obj, key):
    """Yield every value stored under `key`, at any depth (tolerates layout changes)."""
    if isinstance(obj, dict):
        for k, v in obj.items():
            if k == key:
                yield v
            yield from find(v, key)
    elif isinstance(obj, list):
        for v in obj:
            yield from find(v, key)


def strip_comments(sql):
    return re.sub(r"--[^\n]*|/\*.*?\*/", "", sql, flags=re.S)


FAMILY = {"VARCHAR": "TEXT", "STRING": "TEXT", "CHAR": "TEXT", "CHARACTER": "TEXT", "TEXT": "TEXT", "NVARCHAR": "TEXT",
          "NUMBER": "NUMBER", "NUMERIC": "NUMBER", "DECIMAL": "NUMBER", "INT": "NUMBER", "INTEGER": "NUMBER", "BIGINT": "NUMBER",
          "SMALLINT": "NUMBER", "TINYINT": "NUMBER", "INT64": "NUMBER", "FLOAT": "FLOAT", "DOUBLE": "FLOAT", "REAL": "FLOAT", "FLOAT64": "FLOAT",
          "BOOLEAN": "BOOLEAN", "BOOL": "BOOLEAN", "DATETIME": "TIMESTAMP"}


def family(dtype):
    base = re.split(r"[\s(]", dtype.strip())[0]
    return "TIMESTAMP" if base.startswith("TIMESTAMP") else FAMILY.get(base, base)


def cycles(nodes, up, down):
    """Strongly connected components with 2+ nodes: the actual loops, not what sits below them."""
    seen, order = set(), []
    for root in nodes:
        if root in seen: continue
        seen.add(root); stack = [(root, iter(down[root]))]
        while stack:
            k, it = stack[-1]
            nxt = next((x for x in it if x not in seen), None)
            if nxt is None: order.append(k); stack.pop()
            else: seen.add(nxt); stack.append((nxt, iter(down[nxt])))
    done, groups = set(), []
    for root in reversed(order):
        if root in done: continue
        done.add(root); todo, group = [root], []
        while todo:
            k = todo.pop(); group.append(k)
            for x in up[k]:
                if x not in done and x in seen: done.add(x); todo.append(x)
        if len(group) > 1: groups.append(sorted(group))
    return groups


def main(repo, out):
    print(f"Reading {repo.resolve()}", flush=True)
    types = {}
    for f in (repo / "nodeTypes").glob("*/definition.yml"):
        d = yaml.load(f.read_text(encoding="utf-8"), Loader=LOADER) or {}
        types[str(d.get("id"))] = d.get("name", f.parent.name)

    nodes, cols, edges, joins, issues, colsrc = {}, [], set(), [], [], []
    sql_ids, yaml_ids, nolink = set(), {}, set()
    def issue(sev, node, rule, detail=""):
        issues.append((sev, node, rule, detail))

    files = sorted(p for p in (repo / "nodes").rglob("*") if p.suffix in (".yml", ".yaml", ".sql"))
    print(f"Found {len(files)} node files, reading...", flush=True)
    for i, f in enumerate(files, 1):
        if i % 25 == 0 or i == len(files):
            print(f"  {i}/{len(files)}", flush=True)
        text = f.read_text(encoding="utf-8")
        loc, _, stem = f.stem.partition("-")
        if f.suffix == ".sql":
            ann = dict(ANN.findall(text))
            key, body = f"{loc}.{stem}", strip_comments(text)
            sql_ids.add(ann.get("id", "").strip("\"'"))
            t = ann.get("nodeType", "").strip("\"'")
            nodes[key] = dict(type=types.get(t, t or "SQL"), mat=ann.get("materializationType", "").strip("\"'"),
                              desc="", cols=None, bk="@isBusinessKey" in body, tests="@test" in body.lower(), fmt="SQL")
            sqls = [body]
        else:
            try:
                d = yaml.load(text, Loader=LOADER) or {}
            except yaml.YAMLError as e:
                issue("HIGH", f.name, "Invalid YAML", str(e).splitlines()[0]); continue
            op, meta = d.get("operation") or {}, (d.get("operation") or {}).get("metadata") or {}
            key = f"{op.get('locationName') or loc}.{d.get('name') or stem}"
            cl, st = meta.get("columns") or [], str(op.get("sqlType", ""))
            if key in nodes: issue("HIGH", key, "Two files define the same node", f.name)
            yaml_ids[d.get("id")] = key
            sqls = [strip_comments(s) for k in ("joinCondition", "customSQL", "cteString") for s in find(op, k) if isinstance(s, str)]
            tested = any(find_ok for k in ("appliedNodeTests", "appliedColumnTests") for find_ok in find(op, k))
            nodes[key] = dict(type=types.get(st, st), mat=op.get("materializationType", ""), desc=op.get("description") or "",
                              cols=len(cl), bk=any(c.get("isBusinessKey") for c in cl), tests=tested, fmt="YAML")
            for deps in find(op, "dependencies"):
                for x in deps or []:
                    edges.add((f"{x.get('locationName')}.{x.get('nodeName')}", key))
            if op.get("overrideSQL"):
                issue("MED", key, "Override SQL in use", "Bypasses the node type template")
            names = Counter(str(c.get("name", "")).upper() for c in cl)
            for n, k in names.items():
                if k > 1: issue("HIGH", key, "Duplicate column name", n)
            for c in cl:
                refs = c.get("sourceColumnReferences") or []
                tr = " | ".join(r.get("transform") or "" for r in refs).strip(" |")
                role = "BK" if c.get("isBusinessKey") else "SK" if c.get("isSurrogateKey") else ""
                system = any(k.startswith("isSystem") and v for k, v in c.items())
                cols.append((key, c.get("name"), c.get("dataType"), c.get("nullable"), role, system, tr, c.get("description") or ""))
                if c.get("isBusinessKey") and c.get("nullable"):
                    issue("MED", key, "Nullable business key", c.get("name"))
                r = c.get("columnReference") or {}
                colsrc.append((key, c, (r.get("stepCounter"), r.get("columnCounter")), refs))
        for s in sqls:
            for no_link, l, n in REF.findall(s):
                (nolink if no_link else edges).add((f"{l or loc}.{n}", key))
            for h in HARD.findall(s):
                issue("HIGH", key, "Hardcoded table reference", h)
            if re.search(r"\bselect\s+(distinct\s+)?\*", s, re.I):
                issue("LOW", key, "SELECT *")
            if re.search(r"\bcross\s+join\b", s, re.I):
                issue("MED", key, "CROSS JOIN")
            if re.search(r"\bjoin\b", s, re.I):
                joins.append((key, " ".join(s.split())))

    ids = {i for _, _, i, _ in colsrc}
    types_by_name = defaultdict(lambda: defaultdict(list))
    for key, c, _, refs in colsrc:
        for r in refs:
            for x in r.get("columnReferences") or []:
                step = x.get("stepCounter")
                if step in sql_ids or (step, x.get("columnCounter")) in ids: continue
                if step in yaml_ids: issue("HIGH", key, "Broken lineage: source column removed", f"{c.get('name')} <- {yaml_ids[step]}")
                else: issue("HIGH", key, "Broken lineage: source node removed", c.get("name"))
        types_by_name[str(c.get("name")).upper()][str(c.get("dataType")).upper()].append(key)

    edges = {(a, b) for a, b in edges if a != b}
    up, down = defaultdict(set), defaultdict(set)
    for a, b in edges:
        up[b].add(a); down[a].add(b)
        if a not in nodes: issue("HIGH", b, "Missing upstream node", a)
    layer = lambda k: LAYER.get(nodes[k]["type"].lower().replace(" ", "")) if k in nodes else None
    for k, n in nodes.items():
        t = n["type"].lower()
        if layer(k) == 0 and not down[k]: issue("LOW", k, "Unused source")
        if layer(k) == 1 and not down[k]: issue("MED", k, "Dead-end stage")
        if layer(k) not in (0, None) and not up[k]: issue("MED", k, "No upstream found")
        if t in ("dimension", "fact"):
            if not n["bk"]: issue("HIGH", k, "No business key flagged", "Grain unknown; possible insert-only load")
            if not n["tests"]: issue("MED", k, "No tests")
            if any(layer(a) == 0 for a in up[k]): issue("MED", k, "Reads source directly", "Skips staging")
        if n["fmt"] == "YAML" and not n["desc"]: issue("LOW", k, "No description")
        if len(up[k]) > 8: issue("MED", k, "Wide join", f"{len(up[k])} upstream nodes")
    for c, tt in types_by_name.items():
        if len({family(t) for t in tt}) > 1: issue("MED", "(many)", "Conflicting data type", f"{c}: " + ", ".join(sorted(tt)))
        elif len(tt) > 1: issue("LOW", "(many)", "Varying length or precision", f"{c}: " + ", ".join(sorted(tt)))
    for g in cycles(nodes, up, down):
        for k in g: issue("HIGH", k, "In a dependency cycle", f"{len(g)} nodes: " + ", ".join(g[:10]))

    out.mkdir(parents=True, exist_ok=True)
    def dump(name, head, rows):
        with open(out / name, "w", newline="", encoding="utf-8") as fh:
            w = csv.writer(fh); w.writerow(head); w.writerows(rows)
    dump("nodes.csv", ["node", "type", "materialization", "format", "columns", "has_business_key", "has_tests", "upstream", "downstream", "description"],
         [(k, n["type"], n["mat"], n["fmt"], n["cols"], n["bk"], n["tests"], len(up[k]), len(down[k]), n["desc"]) for k, n in nodes.items()])
    dump("columns.csv", ["node", "column", "data_type", "nullable", "key", "system", "transform", "description"], cols)
    dump("lineage.csv", ["upstream", "downstream"], sorted(edges))
    dump("joins.csv", ["node", "sql"], joins)
    rank = {"HIGH": 0, "MED": 1, "LOW": 2}
    issues = sorted(set(issues), key=lambda i: (rank[i[0]], i[2], i[1], str(i[3])))
    dump("issues.csv", ["severity", "node", "rule", "detail"], issues)
    nid = {k: f"n{i}" for i, k in enumerate(sorted(set(nodes) | {a for a, _ in edges}))}
    (out / "lineage.mmd").write_text("flowchart LR\n" + "".join(f'  {v}["{k}"]\n' for k, v in nid.items())
                                     + "".join(f"  {nid[a]} --> {nid[b]}\n" for a, b in sorted(edges)), encoding="utf-8")
    lines = ["Nodes by type:"] + [f"  {n:5}  {t or '(none)'}" for t, n in Counter(n["type"] for n in nodes.values()).most_common(25)]
    lines += ["Nodes by location:"] + [f"  {n:5}  {t}" for t, n in Counter(k.split(".")[0] for k in nodes).most_common(25)]
    lines += ["Most reused nodes:"] + [f"  {len(down[k]):5}  {k}" for k in sorted(nodes, key=lambda k: -len(down[k]))[:15]]
    for rule in ("Broken lineage: source node removed", "Broken lineage: source column removed", "In a dependency cycle"):
        top = Counter(i[1] for i in issues if i[2] == rule)
        lines += [f"{rule}: {len(top)} nodes affected, worst:"] + [f"  {n:5}  {k}" for k, n in top.most_common(8)]
    (out / "summary.txt").write_text("\n".join(lines), encoding="utf-8")
    print("\n".join(lines))
    print(f"ref_no_link references (not counted as lineage): {len(nolink)}")
    print(f"{len(nodes)} nodes, {len(cols)} columns, {len(edges)} edges, {len(issues)} issues -> {out}")
    for (s, r), n in sorted(Counter((i[0], i[2]) for i in issues).items(), key=lambda x: (rank[x[0][0]], -x[1])):
        print(f"  {s:5}{n:5}  {r}")


if __name__ == "__main__":
    if len(sys.argv) < 2: sys.exit(__doc__)
    root = Path(sys.argv[1])
    if not (root / "nodes").is_dir(): sys.exit(f"No nodes/ folder in {root}")
    main(root, Path(sys.argv[2] if len(sys.argv) > 2 else "coalesce_audit"))
