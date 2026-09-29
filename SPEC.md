# SPEC: `snowkit` — a Streamlit-style bootstrap for Python + Snowflake in VS Code

## 1. Research: why Streamlit feels "ready" the moment you start it

| Streamlit mechanism | What it does for the user | Lesson for snowkit |
|---|---|---|
| `pip install streamlit` → `streamlit` console script | One entry point for everything (`run`, `hello`, `config show`, `cache clear`) | Ship a single CLI with sub-commands |
| `streamlit hello` | Runs a bundled demo app — proves the install works with zero code | Provide `snowkit hello` that runs a bundled query against Snowflake |
| `streamlit run app.py` | Bootstraps a runtime, injects the framework, re-runs the script top-to-bottom, file-watches for changes | Provide `snowkit run` that injects a ready `session` and supports `--watch` |
| Convention-over-configuration files: `.streamlit/config.toml`, `.streamlit/secrets.toml` | Config is discovered automatically, never passed in code | Discover `snowkit.toml` (project) and `~/.snowflake/connections.toml` (credentials) |
| `st.connection("snowflake")` | Lazily builds a cached Snowflake connection from secrets / `connections.toml`; user never writes connection code | `snowkit.session()` — cached, lazy, resolves config the same way |
| `@st.cache_data` / `@st.cache_resource` | Caches expensive results / resources | Session is a cached resource; offer `@snowkit.cache` for query results |
| `snow init --template streamlit` (Snowflake CLI) | Generates a deployable project skeleton | `snowkit init <name>` generates the project + VS Code config |

Key insight: Streamlit's "readiness" = **(a)** a CLI that owns the process, **(b)** zero-code config discovery, **(c)** a lazily created, cached connection object, **(d)** a runnable demo, **(e)** a fast edit→rerun loop.

## 2. Requirements

- R1 `snowkit init <name>` creates a project that runs immediately in VS Code (F5).
- R2 Credentials are never written into the project; resolved from `~/.snowflake/connections.toml` (same file used by Snowflake CLI, Streamlit, and Cortex Code). Connection name from `--connection`, `SNOWFLAKE_CONNECTION_NAME`, `snowkit.toml`, else `default`.
- R3 `snowkit.session()` returns a single cached Snowpark `Session` per process (like `st.connection`).
- R4 `snowkit hello` verifies connectivity and prints account/role/warehouse context.
- R5 `snowkit run <file> [--watch]` executes a script with `session` pre-injected; `--watch` re-runs on save.
- R6 `snowkit doctor` diagnoses missing packages, missing config, and failed login.
- R7 Generated project contains `.vscode/launch.json`, `settings.json`, `extensions.json`, `pyproject.toml`, `app/main.py`, `tests/test_smoke.py`, `.gitignore`.

## 3. Design

```
snowkit/
├── SPEC.md
├── pyproject.toml          # exposes `snowkit` console script
└── snowkit/
    ├── __init__.py         # public API: session(), cache
    ├── connection.py       # config discovery + cached Session
    ├── cli.py              # init | hello | run | doctor
    └── templates.py        # files emitted by `init`
```

Resolution order for the connection name (mirrors Streamlit/Snowflake CLI):
`--connection` flag → `SNOWFLAKE_CONNECTION_NAME` env → `snowkit.toml [snowflake].connection` → `default`.

## 3a. DuckDB compute offload (`snowkit/engine.py`)

Goal: run iterative / exploratory / small-to-medium compute on the laptop instead of a warehouse.

- R8 `snowkit.duck()` returns a cached DuckDB connection (config: `snowkit.toml [duckdb] path/threads/memory_limit`).
- R9 `snowkit.offload(table_or_select, as_=name, parquet=None, persist=True)` pulls data from Snowflake as Arrow (`fetch_arrow_all`, pandas fallback) and materializes it as a DuckDB table (or view when `persist=False`). Optional Parquet cache.
- R10 `snowkit.load_parquet(path, as_)` reloads a cached extract with zero warehouse usage.
- R11 `snowkit.push(df_or_relation, "DB.SCH.TABLE")` writes results back via `write_pandas`.
- R12 `snowkit sql "<query>" --engine duckdb|snowflake` for ad-hoc queries.

Offload guidance: push filters and column pruning into the `offload` SELECT (runs in Snowflake), keep extracts within local RAM/disk, and keep large joins/scans in Snowflake. Offload only pays off when data is reused across many local queries.

## 4. Acceptance criteria

- `pip install -e .` then `snowkit init demo && cd demo && snowkit hello` prints current account/role.
- Opening `demo/` in VS Code and pressing F5 runs `app/main.py` successfully.
- `snowkit run app/main.py --watch` re-executes on save.
- No password or token appears in any generated file.
