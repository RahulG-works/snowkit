"""snowkit: get a ready Snowpark session the way st.connection("snowflake") does."""
from functools import lru_cache as _lru_cache

from .connection import resolve_connection_name, session
from .engine import duck, load_parquet, offload, push

cache = _lru_cache(maxsize=128)  # analogous to @st.cache_data for pure query helpers

__all__ = ["session", "resolve_connection_name", "cache", "duck", "offload", "load_parquet", "push"]
