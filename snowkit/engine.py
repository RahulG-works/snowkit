"""DuckDB engine: pull data from Snowflake once, compute locally, optionally push results back.

    duck = snowkit.duck()                                   # cached in-process DuckDB
    snowkit.offload("select * from DB.SCH.ORDERS where ...", as_="orders")
    df = duck.sql("select region, sum(amt) from orders group by 1").df()
    snowkit.push(df, "DB.SCH.ORDER_SUMMARY")                # write back to Snowflake
"""
import re
import threading
from pathlib import Path
from typing import Optional

from .connection import _project_config, session

_lock = threading.Lock()
_duck = None
_IDENT = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")


def duck(path: Optional[str] = None):
    """Return a process-wide DuckDB connection. Path from arg, snowkit.toml [duckdb].path, else in-memory."""
    global _duck
    import duckdb

    with _lock:
        if _duck is None:
            cfg = _project_config().get("duckdb", {})
            db = path or cfg.get("path", ":memory:")
            if db != ":memory:":
                Path(db).parent.mkdir(parents=True, exist_ok=True)
            _duck = duckdb.connect(db)
            if cfg.get("threads"):
                _duck.execute(f"set threads = {int(cfg['threads'])}")
            if cfg.get("memory_limit"):
                _duck.execute("set memory_limit = ?", [str(cfg["memory_limit"])])
        return _duck


def _fetch_arrow(sql: str, connection: Optional[str]):
    """Fetch a Snowflake result as Arrow (fast path) or fall back to pandas."""
    s = session(connection)
    try:
        cur = s.connection.cursor()
        try:
            cur.execute(sql)
            tbl = cur.fetch_arrow_all()
        finally:
            cur.close()
        if tbl is not None:
            return tbl
    except Exception:
        pass
    return s.sql(sql).to_pandas()


def offload(source: str, as_: str, *, connection: Optional[str] = None,
            persist: bool = True, parquet: Optional[str] = None):
    """Copy a Snowflake table name or SELECT into DuckDB table `as_`.

    Push filters/projections into `source` so only the needed rows leave Snowflake.
    parquet: optional local file to also cache the extract (reuse with `load_parquet`).
    """
    if not _IDENT.match(as_):
        raise ValueError(f"invalid DuckDB table name: {as_!r}")
    sql = source if re.match(r"^\s*(select|with)\b", source, re.I) else f"select * from {source}"
    data = _fetch_arrow(sql, connection)
    con = duck()
    src = f"_snowkit_src_{as_}"
    con.register(src, data)
    try:
        kind = "table" if persist else "view"
        con.execute(f'create or replace {kind} "{as_}" as select * from "{src}"')
        if parquet:
            Path(parquet).parent.mkdir(parents=True, exist_ok=True)
            con.execute(f'copy "{as_}" to ? (format parquet)', [parquet])
    finally:
        if persist:
            con.unregister(src)  # views keep the Arrow data registered
    return con.table(as_)


def load_parquet(path: str, as_: str):
    """Load a previously cached extract without touching Snowflake (zero warehouse credits)."""
    if not _IDENT.match(as_):
        raise ValueError(f"invalid DuckDB table name: {as_!r}")
    con = duck()
    con.execute(f'create or replace table "{as_}" as select * from read_parquet(?)', [path])
    return con.table(as_)


def push(df, table: str, *, connection: Optional[str] = None, overwrite: bool = True):
    """Write a pandas DataFrame or DuckDB relation back to Snowflake."""
    if hasattr(df, "df"):  # DuckDB relation
        df = df.df()
    parts = table.split(".")
    name = parts[-1]
    schema = parts[-2] if len(parts) > 1 else None
    database = parts[-3] if len(parts) > 2 else None
    session(connection).write_pandas(
        df, name, database=database, schema=schema,
        auto_create_table=True, overwrite=overwrite, quote_identifiers=False,
    )
