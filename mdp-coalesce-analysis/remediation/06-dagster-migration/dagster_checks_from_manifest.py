"""Illustrative factory: Dagster asset checks built from checks_manifest_<ENV>.csv.

Status: loads and validates under Dagster with a stub connection (see README); never run against Snowflake.
Each manifest row becomes one asset check that counts the rows returned by failing_rows_sql.
  severity ERROR -> blocking check (a failure stops downstream assets in the same run)
  severity WARN  -> non-blocking check
  cost_class heavy -> kept out of load jobs and run by its own schedule
Asset keys are [database without the environment prefix, schema, table], so they are the same in every environment.
The placeholder AssetSpecs at the bottom exist only so this file loads on its own; in the real project they are
replaced by the assets that call Coalesce (phase 1) or run native SQL (phase 2).
"""
import csv
import os
import re
import sys
from pathlib import Path

import dagster as dg
from dagster_snowflake import SnowflakeResource

ENV = os.getenv("MDP_ENV", "EDW_PROD")
MANIFEST = Path(os.getenv("MDP_CHECKS_MANIFEST", Path(__file__).resolve().parent.parent / "05-integrity-checks" / f"checks_manifest_{ENV}.csv"))


def asset_key_for(physical_name: str) -> dg.AssetKey:
    database, schema, table = physical_name.split(".")
    # Dagster names allow letters, digits and underscores only; a few Snowflake names in the export contain other characters.
    return dg.AssetKey([re.sub(r"[^A-Za-z0-9_]", "_", part) for part in (database.removeprefix(f"{ENV}_"), schema, table)])


def load_manifest(path: Path = MANIFEST) -> list[dict]:
    csv.field_size_limit(sys.maxsize)
    with open(path, newline="") as handle:
        # RET-0112 has no single asset (it reads ACCOUNT_USAGE for all tagged tables); schedule it as a plain job instead.
        return [row for row in csv.DictReader(handle) if row["asset"]]


def build_check(row: dict) -> dg.AssetChecksDefinition:
    severity = dg.AssetCheckSeverity.ERROR if row["severity"] == "ERROR" else dg.AssetCheckSeverity.WARN
    extra = [asset_key_for(row["additional_objects"])] if row["additional_objects"] else []
    sql = f"SELECT COUNT(*) FROM (\n{row['failing_rows_sql']}\n)"

    @dg.asset_check(
        asset=asset_key_for(row["asset"]),
        name=f"{row['check_id'].replace('-', '_')}_{row['check_type'].lower()}",
        description=row["expectation"],
        blocking=row["suggested_blocking"] == "true",
        additional_deps=extra,
        metadata={"check_type": row["check_type"], "cost_class": row["cost_class"], "pack": row["pack"]},
    )
    def _check(snowflake: SnowflakeResource) -> dg.AssetCheckResult:
        with snowflake.get_connection() as connection:
            cursor = connection.cursor()
            try:
                failing_rows = int(cursor.execute(sql).fetchone()[0])
            finally:
                cursor.close()
        return dg.AssetCheckResult(passed=failing_rows == 0, severity=severity, metadata={"failing_rows": failing_rows, "basis": row["basis"]})

    return _check


def build_definitions(snowflake: SnowflakeResource, rows: list[dict] | None = None) -> dg.Definitions:
    rows = load_manifest() if rows is None else rows
    checks = [(row, build_check(row)) for row in rows]
    heavy = [check for row, check in checks if row["cost_class"] == "heavy"]
    names = {row["asset"] for row in rows} | {row["additional_objects"] for row in rows if row["additional_objects"]}
    placeholders = [dg.AssetSpec(asset_key_for(name), group_name=name.split(".")[1].lower()) for name in sorted(names)]
    heavy_job = dg.define_asset_job("mdp_heavy_checks", selection=dg.AssetSelection.checks(*heavy))
    heavy_schedule = dg.ScheduleDefinition(
        job=heavy_job,
        cron_schedule="0 6 * * 0",  # placeholder: 06:00 Sunday, New Zealand time
        execution_timezone="Pacific/Auckland",
    )
    return dg.Definitions(assets=placeholders, asset_checks=[check for _, check in checks], jobs=[heavy_job], schedules=[heavy_schedule], resources={"snowflake": snowflake})


if os.getenv("SNOWFLAKE_ACCOUNT"):
    defs = build_definitions(
        SnowflakeResource(
            account=dg.EnvVar("SNOWFLAKE_ACCOUNT"),
            user=dg.EnvVar("SNOWFLAKE_USER"),
            private_key_path=dg.EnvVar("SNOWFLAKE_PRIVATE_KEY_PATH"),
            role=dg.EnvVar("SNOWFLAKE_ROLE"),
            warehouse=dg.EnvVar("SNOWFLAKE_WAREHOUSE"),
        )
    )
