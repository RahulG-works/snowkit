# Parses every generated statement with sqlglot (Snowflake dialect). A parse is a syntax check only; nothing is executed.
import sys, glob, os, re
import sqlglot
root = sys.argv[1]; files = sorted(glob.glob(os.path.join(root, "0*", "**", "*.sql"), recursive=True))
tot = 0; bad = []
for f in files:
    txt = open(f).read()
    try:
        stmts = sqlglot.parse(txt, read="snowflake")
        n = len([s for s in stmts if s is not None]); tot += n
    except Exception as e:
        bad.append((f, str(e)[:400]))
print("files", len(files), "statements", tot, "failed files", len(bad))
for f, e in bad[:15]: print("FAIL", os.path.relpath(f, root), "\n   ", e)
