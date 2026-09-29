"""Config discovery and a cached Snowpark Session (cf. st.connection / st.cache_resource)."""
import os
import threading
from pathlib import Path
from typing import Optional

try:
    import tomllib  # Python 3.11+
except ModuleNotFoundError:  # pragma: no cover
    tomllib = None

_lock = threading.Lock()
_sessions = {}


def _project_config() -> dict:
    """Read snowkit.toml from the current directory or any parent."""
    for folder in [Path.cwd(), *Path.cwd().parents]:
        cfg = folder / "snowkit.toml"
        if cfg.is_file() and tomllib:
            with cfg.open("rb") as f:
                return tomllib.load(f)
    return {}


def resolve_connection_name(explicit: Optional[str] = None) -> str:
    return (
        explicit
        or os.environ.get("SNOWFLAKE_CONNECTION_NAME")
        or _project_config().get("snowflake", {}).get("connection")
        or "default"
    )


def session(connection: Optional[str] = None):
    """Return a process-wide cached Session for the resolved connection name."""
    from snowflake.snowpark import Session

    name = resolve_connection_name(connection)
    with _lock:
        s = _sessions.get(name)
        if s is None:
            # Credentials come from ~/.snowflake/connections.toml; nothing is stored in the project.
            s = Session.builder.config("connection_name", name).create()
            s.query_tag = "snowkit"
            _sessions[name] = s
        return s
