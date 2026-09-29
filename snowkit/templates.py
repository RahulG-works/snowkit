"""Files emitted by `snowkit init`. Keys are relative paths; {name}/{connection} are substituted."""

FILES = {
    "snowkit.toml": """[snowflake]
# Name of a connection in ~/.snowflake/connections.toml (no secrets here)
connection = "{connection}"

[duckdb]
# Local compute engine for offloading. ":memory:" or a file path.
path = ".snowkit/local.duckdb"
# threads = 4
# memory_limit = "4GB"
""",
    "pyproject.toml": """[project]
name = "{name}"
version = "0.1.0"
requires-python = ">=3.9"
dependencies = ["snowflake-snowpark-python[pandas]>=1.20", "snowkit[duckdb]"]

[project.optional-dependencies]
dev = ["pytest"]
""",
    "app/__init__.py": "",
    "app/main.py": '''"""Entry point. Run with F5 in VS Code or `snowkit run app/main.py --watch`."""
import snowkit

session = snowkit.session()


def main() -> None:
    ctx = session.sql(
        "select current_account() as account, current_role() as role, "
        "current_warehouse() as warehouse, current_version() as version"
    ).collect()[0]
    print(f"Connected: {{ctx['ACCOUNT']}} | role={{ctx['ROLE']}} | wh={{ctx['WAREHOUSE']}} | v{{ctx['VERSION']}}")

    # Your code starts here, e.g.:
    # df = session.table("MY_DB.MY_SCHEMA.MY_TABLE")
    # df.limit(10).show()

    # Offload compute to local DuckDB: filter in Snowflake, aggregate locally.
    # snowkit.offload("select * from MY_DB.MY_SCHEMA.ORDERS where order_date >= '2026-01-01'",
    #                 as_="orders", parquet=".snowkit/orders.parquet")
    # summary = snowkit.duck().sql("select region, sum(amount) total from orders group by 1")
    # print(summary)
    # snowkit.push(summary, "MY_DB.MY_SCHEMA.ORDER_SUMMARY")


if __name__ == "__main__":
    main()
''',
    "tests/test_smoke.py": '''import snowkit


def test_can_query():
    assert snowkit.session().sql("select 1 as x").collect()[0]["X"] == 1
''',
    ".vscode/launch.json": """{{
  "version": "0.2.0",
  "configurations": [
    {{
      "name": "Run app (Snowflake)",
      "type": "debugpy",
      "request": "launch",
      "program": "${{workspaceFolder}}/app/main.py",
      "cwd": "${{workspaceFolder}}",
      "env": {{ "SNOWFLAKE_CONNECTION_NAME": "{connection}" }},
      "console": "integratedTerminal"
    }}
  ]
}}
""",
    ".vscode/settings.json": """{{
  "python.defaultInterpreterPath": "${{workspaceFolder}}/.venv/Scripts/python.exe",
  "python.testing.pytestEnabled": true,
  "python.testing.pytestArgs": ["tests"]
}}
""",
    ".vscode/extensions.json": """{{
  "recommendations": ["ms-python.python", "ms-python.debugpy", "snowflake.snowflake-vsc"]
}}
""",
    "tests/test_duckdb.py": '''import snowkit


def test_local_engine():
    assert snowkit.duck().sql("select 42 as x").fetchone()[0] == 42
''',
    ".gitignore": ".venv/\n__pycache__/\n*.pyc\n.pytest_cache/\n.snowkit/\n",
    "README.md": """# {name}

1. `python -m venv .venv` and activate it
2. `pip install -e .[dev]` (and `pip install -e <path-to-snowkit>`)
3. `snowkit hello` to verify the Snowflake connection `{connection}`
4. Press F5 in VS Code, or `snowkit run app/main.py --watch`
""",
}
