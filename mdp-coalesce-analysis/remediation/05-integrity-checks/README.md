# Pack 05: Referential integrity, uniqueness and historical consistency checks

Recommendation addressed: implement referential integrity, uniqueness and historical consistency checks.

## Why these are queries and not constraints

Snowflake does not enforce PRIMARY KEY, UNIQUE or FOREIGN KEY constraints on standard tables; only NOT NULL is enforced (https://docs.snowflake.com/en/sql-reference/constraints-overview). Declaring the constraints would document intent but would not stop a bad load, so each rule is written as a query that returns the failing rows. Constraints can still be added later as NOT ENFORCED metadata; set RELY only once the matching checks pass, because the optimiser may then trust them.

## Catalogue (per environment)

1,324 checks: 828 at ERROR severity and 496 at WARN; 173 are marked heavy.

| Group | Check type | Checks | ERROR | WARN | Heavy |
| --- | --- | --- | --- | --- | --- |
| Retention | RETENTION_ROWS_PAST_POLICY | 111 | 0 | 111 | 14 |
| Retention | RETENTION_TAG_EXCEPTION | 1 | 0 | 1 | 0 |
| Fact grain | FACT_GRAIN_UNIQUE | 42 | 35 | 7 | 14 |
| Fact grain | FACT_FULL_ROW_DUPLICATE | 3 | 3 | 0 | 0 |
| Fact grain | FACT_COLUMN_MAPPING | 1 | 0 | 1 | 1 |
| History | HIST_OVERLAP | 7 | 7 | 0 | 0 |
| History | HIST_START_AFTER_END | 7 | 7 | 0 | 0 |
| History | HIST_VERSION_DUPLICATE | 7 | 7 | 0 | 0 |
| History | HIST_BOUNDARY_SHARED | 7 | 0 | 7 | 0 |
| History | HIST_GAP | 7 | 0 | 7 | 0 |
| History | HIST_CURRENT_ROW_COUNT | 6 | 4 | 2 | 0 |
| History | HIST_CURRENT_NOT_LATEST | 6 | 4 | 2 | 0 |
| History | HIST_FACT_ON_SUPERSEDED_VERSION | 3 | 0 | 3 | 0 |
| History | HIST_FACT_POINT_IN_TIME | 3 | 0 | 3 | 3 |
| History | HIST_UNEXPECTED_VERSIONS | 1 | 0 | 1 | 0 |
| Conformance | ROLE_VIEW_ROW_COUNT | 26 | 26 | 0 | 0 |
| Conformance | LEGACY_KEY_COVERAGE | 6 | 0 | 6 | 0 |
| Conformance | ROLE_VIEW_KEY_SUBSET | 3 | 0 | 3 | 0 |
| Conformance | DATE_VARIANT_KEY_COVERAGE | 1 | 0 | 1 | 0 |
| Dimension keys | DIM_BUSINESS_KEY_UNIQUE | 128 | 128 | 0 | 3 |
| Dimension keys | DIM_KEY_UNIQUE | 125 | 109 | 16 | 3 |
| Dimension keys | DIM_KEY_NOT_NULL | 125 | 109 | 16 | 3 |
| Dimension keys | DIM_ZERO_KEY_MEMBER | 102 | 102 | 0 | 2 |
| Referential integrity | FACT_FK_ORPHAN | 298 | 287 | 11 | 65 |
| Referential integrity | FACT_FK_NULL | 298 | 0 | 298 | 65 |

Severity rule: ERROR where the export gives a firm basis and a failure makes results wrong. That covers keys flagged as surrogate or business keys, the configured zero-key member, lookups read from a SQL expression or column lineage, role views that are plain projections, and the hard history rules (overlap, start after end, duplicate version). WARN where the key or lookup is inferred from naming only, where the outcome is a policy question (retention, legacy coverage), or where a non-zero result may be legitimate (null foreign keys, gaps, shared boundaries). `suggested_blocking` in the manifest is true for ERROR and false for WARN.

"Heavy" is a name-based estimate (half-hourly and other large facts), not a measured cost. Heavy checks live in separate files so they can run on a larger warehouse or a slower schedule.

## Files

| File | Purpose |
| --- | --- |
| `checks_manifest_<ENV>.csv` | One row per check: id, pack, type, object, physical asset, additional object, severity, suggested blocking, cost class, basis, expectation, and the SQL that returns failing rows. This is the input for the Dagster check factory in pack 06. |
| `checks_summary.csv` | The table above. |
| `sql/<ENV>/01_*.sql` to `05_*.sql` | The same checks as runnable scripts, one INSERT per check into a session-scoped temporary table `DQ_CHECK_RESULTS`. |
| `sql/<ENV>/99_results.sql` | Summary by severity and type, then every failing check. |

Environments generated: `EDW_PROD`, `EDW_PREPROD`, `EDW_TEST`, `EDW_INTEGRATION`. They differ only in the database prefix.

## How to run

The results table is temporary, so the check files and `99_results.sql` must run in the same session. In a worksheet, set the context and run the files in order. From a terminal, concatenate them:

```bash
cd 05-integrity-checks/sql/EDW_TEST
cat 05_dimension_keys.sql 05_referential_integrity.sql 02_fact_grain.sql 03_history.sql 04_conformance.sql 01_retention_enforcement.sql 99_results.sql > /tmp/mdp_light_checks.sql
snow sql --connection <connection> --database <database> --schema <schema> --filename /tmp/mdp_light_checks.sql
```

```sql
-- Worksheet alternative: any schema where the role may create a temporary table.
USE ROLE <role>;
USE WAREHOUSE <warehouse>;
USE SCHEMA <database>.<schema>;
-- run the check files, then:
SELECT SEVERITY, CHECK_TYPE, COUNT(*) AS CHECKS_RUN, COUNT_IF(FAILING_ROWS > 0) AS CHECKS_FAILED, SUM(FAILING_ROWS) AS FAILING_ROWS
FROM DQ_CHECK_RESULTS GROUP BY SEVERITY, CHECK_TYPE ORDER BY SEVERITY, CHECK_TYPE;
```

The terminal command was not run here; check the flag names against your installed Snowflake CLI. Run the heavy files and `01_retention_tags.sql` (Account Usage, up to 120 minutes of latency) separately.

An object-not-found or invalid-identifier error is itself a finding: it means the export and the environment disagree.

## Status

All statements parse with a Snowflake-dialect SQL parser. None has been executed, so no check has passed or failed yet. Relationships are logical: the export declares no foreign keys, and each one is derived from lookup expressions, column lineage or naming, recorded in the `basis` column.
