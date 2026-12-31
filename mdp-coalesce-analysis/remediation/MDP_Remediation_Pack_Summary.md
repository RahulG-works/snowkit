# MDP Remediation Pack: Retention, Grain, History, Conformance and Integrity Checks

Prepared 1 January 2027 from the Coalesce export `mdp-coalesce-repo-main.zip` (https://github.com/RahulG-works/snowkit/blob/main/mdp-coalesce-repo-main.zip, SHA-256 `279d4ea801b87d8b30dcc006c49277c4eb019997aea78961e92053c2a9e51797`).

## What "implemented" means here

Points 1 to 5 are implemented as inventories, registers and ready-to-run Snowflake SQL in a separate working folder, plus a check catalogue that the Dagster migration can load directly.

- Nothing was changed in the Coalesce repository or in Snowflake.
- No check has been executed. There was no Snowflake access, so no check has passed or failed yet. Every SQL file was parsed with a Snowflake-dialect parser: 96 files, 5,568 statements, no parse failures.
- All findings come from static metadata in the export. Relationships are logical; the export declares no foreign keys.

Point 6 is covered by the separate guide, "MDP Coalesce-to-Dagster Migration Guidelines and Checklist".

## Point 1: Retention references and enforcement

Folder `01-retention`.

- 238 Curated nodes: 196 carry a retention policy, 42 carry none.
- 183 of the 196 date-column references resolve on the same node. 13 do not: 10 match no column on the node and 3 point at a column on another node.
- The templates apply the policy as a Snowflake tag for 188 nodes. 6 policies sit on view nodes whose template has no retention logic, and 2 are unconfirmed.
- 178 policies store no column name, so the tag's date-column part depends on a value filled in at run time.
- For 97 removal policies the age is measured on a load audit column, so an update or reload restarts the clock.
- The export contains no purge, delete-by-age or tag-driven clean-up logic. The tag records intent; enforcement is either outside this repository or absent. That is the question the SQL answers.

Delivered: a policy inventory (238 rows), an exception list (423 rows: 19 ACTION, 222 CONFIRM, 182 INFO), and SQL per environment to verify tags, find the enforcing mechanism and report rows past policy.

Reasoning for the order: verify tags first, because the Account Usage tag view can lag by up to 120 minutes (https://docs.snowflake.com/en/sql-reference/account-usage/tag_references) and a missing tag makes every later result meaningless.

## Point 2: Fact grain, independent of business keys

Folder `02-fact-grain`.

The fact template merges when a business key is flagged and inserts when none is. The flag is a load setting, not a statement of what one row means, and Kimball treats declaring the grain as a step of its own (https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/grain/). The register records grain as text plus an explicit column list for all 43 facts.

| Status | Facts |
| --- | --- |
| Keyed only, no grain statement | 26 |
| Stated and keyed, consistent | 5 |
| Stated only, load does not enforce it | 4 |
| Neither stated nor keyed | 4 |
| Stated and keyed, statement differs from the key | 3 |
| Keyed, description does not describe this fact | 1 |

- Append risk as exported (plain INSERT, no key, no pre-SQL): `FACT_DISTRIBUTED_GENERATION_EVENT`, `FACT_MATERIAL_DOCUMENTS`, `FACT_HSE_STATISTICS`.
- 28 keyed facts have grain columns that are dimension surrogate keys; failed lookups share key 0 and can collide.
- Probable mapping defect: `FACT_HALF_HOURLY_ESTIMATED_USAGE.ICP_REGISTRY_KEY` is fed from `NETWORK_ICP_KEY`.

Delivered: the register (CSV and Markdown) with proposed grain text for owners to confirm, a uniqueness report, and a discovery script for the eight facts with no flagged key. The proposed text is not applied to the repository.

## Point 3: Historical reporting and effective-date joins

Folder `03-history`.

Seven dimensions hold history: three Coalesce Type 2 (`DIM_ELECTRICITY_CONNECTION`, `DIM_FIBRE_BOX`, `DIM_ICP_VECTOR_HISTORY`), one with system version columns only, one effective-dated, and two legacy validity-range dimensions (`DIMNETWORKICP`, `DIMICPREGISTRY`). Their 23 consumer joins:

| Pattern | Joins |
| --- | --- |
| Point-in-time join on a validity range | 10 |
| Current version only | 6 |
| Surrogate key, no version filter | 4 |
| No version predicate | 2 |
| Latest version through an end-date sentinel | 1 |

- The fact transforms that look up `DIM_ELECTRICITY_CONNECTION` and `DIM_FIBRE_BOX` join on business key plus current flag. A late-arriving fact gets today's version, so the history is stored but not used for as-was reporting.
- Two joins carry no version predicate and can multiply rows.
- `TRANSFORM_EXPECTED_HALF_HOURLY_ICP_COUNT_010` references a column, `ROWISCURRENT`, that the node does not define.

Delivered: the dimension inventory, the join review, a consistency report (overlaps, gaps, shared boundaries, current rows), and a nine-item gate to pass before any further Type 2 dimension is added. The main gate is a written rule for which version a fact row takes: valid on the event date, or current at load.

## Point 4: Dimension conformance before consolidating legacy objects

Folder `04-conformance`.

- 43 facts reference 110 base dimensions through 298 key columns (262 fact-to-dimension pairs). 39 key columns go through a role-playing view.
- `DIM_DATE` serves 35 facts in all five subject areas. Only 6 base dimensions are shared across subject areas, and 68 are used by exactly one fact.
- 29 role-playing views: 25 are plain projections and 4 filter or compute, which makes them different dimensions from their base.

| Legacy object | Consumers | Verdict |
| --- | --- | --- |
| `DIMNETWORKICP` | 8 | Do not consolidate yet |
| `DIMICPREGISTRY` | 5 | Do not consolidate yet |
| `DIMTRANSFORMER` | 3 | Candidate after validation |
| `DIMTRADINGPERIOD` (view) | 1 | Repoint the consumer, then drop |
| `DIMMETSERVICEELEMENT`, `DIMMETSERVICELOCATION` | 0 | Retire candidates |
| `DIMMETERDATAPROVIDER`, `DIMENERGYFLOWDIRECTION`, `DIMDDACONTRACT`, `DIMDDAFILE` | 4, 3, 2, 2 | Keep; no conformed counterpart found |

Reasoning: the two "do not consolidate yet" dimensions are versioned and joined point-in-time, while their conformed counterpart `DIM_ICP` tracks no changes. Repointing would silently replace as-was attributes with current ones. Kimball's test for conformance is shared keys, column names, definitions and values (https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/conformed-dimension/), and the SQL measures those.

Delivered: a bus matrix (43 by 110), dimension usage, role-view classification, legacy verdicts with preconditions, and SQL for key coverage, attribute differences and actual usage over the last 90 days.

## Point 5: Referential integrity, uniqueness and history checks

Folder `05-integrity-checks`.

Snowflake does not enforce primary key, unique or foreign key constraints on standard tables (https://docs.snowflake.com/en/sql-reference/constraints-overview), so each rule is a query that returns failing rows.

| Group | Checks | ERROR | WARN |
| --- | --- | --- | --- |
| Referential integrity (orphans and null keys on 298 fact key columns) | 596 | 287 | 309 |
| Dimension keys (unique, not null, business key unique, zero-key member) | 480 | 448 | 32 |
| Retention | 112 | 0 | 112 |
| History | 54 | 29 | 25 |
| Fact grain | 46 | 38 | 8 |
| Conformance | 36 | 26 | 10 |
| Total per environment | 1,324 | 828 | 496 |

- 173 checks are marked heavy and kept in separate files. "Heavy" is judged from object names (half-hourly and other large facts), not from measured cost.
- Severity is ERROR where the export gives a firm basis and a failure makes results wrong; WARN where the rule is inferred from naming or the outcome is a policy question.
- Generated for `EDW_PROD`, `EDW_PREPROD`, `EDW_TEST` and `EDW_INTEGRATION`; the files differ only in the database prefix.

Delivered: a manifest per environment (one row per check with its SQL, severity, basis and target asset), runnable scripts that write to a session-scoped results table, and a results summary script.

## How to run

Start in `EDW_TEST`. The results table is temporary, so run the check files and the summary in one session:

```sql
USE ROLE <role>;
USE WAREHOUSE <warehouse>;
USE SCHEMA <database>.<schema>;   -- any schema where the role may create a temporary table
-- Run, in this order, from 05-integrity-checks/sql/EDW_TEST:
--   05_dimension_keys.sql, 05_referential_integrity.sql, 02_fact_grain.sql,
--   03_history.sql, 04_conformance.sql, 01_retention_enforcement.sql, 99_results.sql
SELECT SEVERITY, CHECK_TYPE, COUNT(*) AS CHECKS_RUN,
       COUNT_IF(FAILING_ROWS > 0) AS CHECKS_FAILED, SUM(FAILING_ROWS) AS FAILING_ROWS
FROM DQ_CHECK_RESULTS
GROUP BY SEVERITY, CHECK_TYPE
ORDER BY SEVERITY, CHECK_TYPE;
```

Run the `_heavy` files and `01_retention_tags.sql` separately. An object-not-found or invalid-identifier error is itself a finding: the export and the environment disagree.

## Suggested order of work

1. Pack 05 light checks in `EDW_TEST`, to get a baseline.
2. Pack 01 tag and mechanism SQL, to settle whether retention is enforced at all.
3. Pack 02 discovery for the eight unkeyed facts; fix the three append-risk facts.
4. Pack 03 consistency report; agree the version rule.
5. Pack 04 conformance and usage SQL before touching any legacy object.

Reasoning: grain and key checks come first because history, conformance and orphan results are only trustworthy on tables whose keys are sound.

## Corrections to earlier deliverables

Rebuilding the mappings for the checks surfaced differences from the earlier reports:

- Fact-to-dimension pairs are 262, not 260. Key columns resolved through role-playing views are 39, not 38.
- The history join review has 23 consumer rows, not 24.
- `FACT_CONTRACTOR_HOURS.DIM_REPORTING_MONTH_KEY` looks up `DIM_REPORTING_MONTH` (a view over `DIM_MONTH`), not `DIM_DATE`.
- The earlier fact mapping listed `DIMNETWORKICP` as the parent of `ICP_REGISTRY_KEY`; the intended parent is `DIMICPREGISTRY`.
- Edges from Curated dimensions into Transform nodes are 336 when dimension views are included (293 from dimension tables).

The earlier reports have not been reissued.

## Limitations

- Static analysis only. Row counts, actual duplicates, orphans and tag state are unknown until the SQL runs.
- Lookups are derived from SQL expressions (262 key columns), column lineage (25) and naming (11). The `basis` column records which.
- Whether something upstream limits the rows of the append-risk facts is not visible in the export.
- The transformer natural key used in the attribute profile is a candidate chosen by name.
- `legacy_object_usage.sql` relies on Account Usage access history, which needs Enterprise Edition or higher.

## Files

| Folder | Contents |
| --- | --- |
| `01-retention` | `retention_policy_inventory.csv` (238), `retention_exceptions.csv` (423), four SQL files per environment |
| `02-fact-grain` | `fact_grain_register.csv` and `.md` (43), three SQL files per environment |
| `03-history` | `history_dimension_inventory.csv` (7), `history_join_review.csv` (23), one SQL file per environment |
| `04-conformance` | `bus_matrix.csv`, `bus_matrix_long.csv` (298), `dimension_usage.csv` (110), `role_playing_views.csv` (29), `legacy_objects.csv` (10), three SQL files per environment |
| `05-integrity-checks` | `checks_manifest_<ENV>.csv` (1,324 each), `checks_summary.csv`, check scripts per environment |
| `06-dagster-migration` | Migration guide, node inventory (2,398), dependencies (3,275), hidden references (103), job selectors (44), check factory example |
| Top level and `scratch` | The Ruby generators and the verification scripts that produced and recounted everything above |

Each pack has its own `README.md` with file-level detail.

## Sources

- Snowflake constraints overview: https://docs.snowflake.com/en/sql-reference/constraints-overview
- Snowflake TAG_REFERENCES view (Account Usage): https://docs.snowflake.com/en/sql-reference/account-usage/tag_references
- Snowflake TAG_REFERENCES table function: https://docs.snowflake.com/en/sql-reference/functions/tag_references
- Kimball, grain: https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/grain/
- Kimball, conformed dimensions: https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/conformed-dimension/
- Kimball, Type 2: https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/type-2/
- Kimball, role-playing dimensions: https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/role-playing-dimension/
- Source export: https://github.com/RahulG-works/snowkit/blob/main/mdp-coalesce-repo-main.zip
