"""snowkit CLI: init | hello | run | doctor  (mirrors `streamlit hello` / `streamlit run`)."""
import argparse
import os
import runpy
import sys
import time
from pathlib import Path

from .connection import resolve_connection_name, session
from .templates import FILES


def cmd_init(args) -> int:
    root = Path(args.name).resolve()
    if root.exists() and any(root.iterdir()):
        print(f"error: {root} exists and is not empty", file=sys.stderr)
        return 1
    conn = resolve_connection_name(args.connection)
    for rel, content in FILES.items():
        path = root / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content.format(name=root.name, connection=conn), encoding="utf-8")
    print(f"Created {root}\nNext: cd {args.name} && snowkit hello  (then open in VS Code: code/coco .)")
    return 0


def cmd_hello(args) -> int:
    s = session(args.connection)
    row = s.sql(
        "select current_account() a, current_user() u, current_role() r, current_warehouse() w"
    ).collect()[0]
    print(f"Hello from Snowflake! account={row['A']} user={row['U']} role={row['R']} warehouse={row['W']}")
    return 0


def _run_once(script: Path, connection) -> None:
    # Inject a ready `session` global, like Streamlit injects its runtime before executing the script.
    try:
        runpy.run_path(str(script), init_globals={"session": session(connection)}, run_name="__main__")
    except SystemExit:
        pass
    except Exception as e:  # keep the watch loop alive, like Streamlit's error overlay
        print(f"[snowkit] script error: {e!r}", file=sys.stderr)


def cmd_run(args) -> int:
    script = Path(args.script).resolve()
    sys.path.insert(0, str(script.parent.parent))
    _run_once(script, args.connection)
    if not args.watch:
        return 0
    print(f"[snowkit] watching {script.parent} (Ctrl+C to stop)")
    def snapshot():
        return {p: p.stat().st_mtime for p in script.parent.rglob("*.py")}
    last = snapshot()
    try:
        while True:
            time.sleep(0.5)
            now = snapshot()
            if now != last:
                last = now
                print("[snowkit] change detected, re-running...")
                _run_once(script, args.connection)
    except KeyboardInterrupt:
        return 0


def cmd_sql(args) -> int:
    if args.engine == "duckdb":
        from .engine import duck
        print(duck().sql(args.query))
    else:
        session(args.connection).sql(args.query).show()
    return 0


def cmd_doctor(args) -> int:
    ok = True
    try:
        import snowflake.snowpark  # noqa: F401
        print("[ok] snowflake-snowpark-python installed")
    except ImportError:
        print("[fail] pip install snowflake-snowpark-python"); ok = False
    try:
        import duckdb
        print(f"[ok] duckdb {duckdb.__version__} installed (local compute engine)")
    except ImportError:
        print("[info] duckdb not installed; pip install snowkit[duckdb] to enable offload")
    home = Path(os.environ.get("SNOWFLAKE_HOME", Path.home() / ".snowflake"))
    toml = home / "connections.toml"
    print(f"[{'ok' if toml.is_file() else 'fail'}] {toml}")
    ok &= toml.is_file()
    name = resolve_connection_name(args.connection)
    print(f"[info] connection name: {name}")
    if ok:
        try:
            session(args.connection).sql("select 1").collect()
            print("[ok] login and query succeeded")
        except Exception as e:
            print(f"[fail] {e}"); ok = False
    return 0 if ok else 1


def main(argv=None) -> int:
    p = argparse.ArgumentParser(prog="snowkit")
    p.add_argument("-c", "--connection", help="connection name in connections.toml")
    sub = p.add_subparsers(dest="cmd", required=True)
    i = sub.add_parser("init", help="scaffold a new project"); i.add_argument("name"); i.set_defaults(fn=cmd_init)
    sub.add_parser("hello", help="verify connectivity").set_defaults(fn=cmd_hello)
    r = sub.add_parser("run", help="run a script with a ready session")
    r.add_argument("script"); r.add_argument("--watch", action="store_true"); r.set_defaults(fn=cmd_run)
    q = sub.add_parser("sql", help="run a query on snowflake or local duckdb")
    q.add_argument("query"); q.add_argument("--engine", choices=["snowflake", "duckdb"], default="snowflake")
    q.set_defaults(fn=cmd_sql)
    sub.add_parser("doctor", help="diagnose setup").set_defaults(fn=cmd_doctor)
    args = p.parse_args(argv)
    return args.fn(args)


if __name__ == "__main__":
    sys.exit(main())
