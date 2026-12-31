# MDP Coalesce-to-Dagster Migration Guidelines and Checklist

Prepared 1 January 2027 from the Coalesce export `mdp-coalesce-repo-main.zip` (https://github.com/RahulG-works/snowkit/blob/main/mdp-coalesce-repo-main.zip).

## Scope and status

This guide turns the findings of the remediation packs (01 to 05) into rules for the migration, and adds four inventories built for it: per-node treatment, dependencies, hidden references and job selectors.

- Everything is derived from static metadata in the export. No Snowflake object, Coalesce run or schedule was inspected.
- Nothing was changed in the Coalesce repository, in Snowflake or in any Dagster deployment.
- Two parts were tested locally against Dagster 1.13.35: the check factory and the job-selection translation. Both tests used placeholder assets and a stub connection. Details are in "Validation performed".
- The Coalesce bridge code in this guide is a sketch and has not been run.

## What the export says about the migration surface

| Item | Count | Why it matters |
| --- | --- | --- |
| Nodes | 2,398 | 393 sources and 2,005 built objects |
| Tables loaded by a run | 1,103 | These are the assets Dagster has to materialise. Three more nodes are configured as tables, but their SQL creates views |
| Views | 636 | The standard view template has an empty run step; views are created at deploy time |
| Dynamic tables | 265 | Snowflake refreshes them; the template's run step issues `ALTER DYNAMIC TABLE ... REFRESH` |
| Dependency edges in the graph | 3,266 | No cycles |
| Edges from Curated dimensions and dimension views into Transform nodes | 336 | The "dimensions before fact transforms" ordering; 293 come from dimension tables |
| `ref_no_link` references | 103 in 96 nodes | Invisible to the Coalesce graph; classified below |
| Nodes with pre-SQL or post-SQL statements | 118 and 84 | DELETE, UPDATE, MERGE and TRUNCATE outside the template |
| Nodes that read run-time parameters | 133 | `force_reload`, `loadType`, SAP filters and others |
| Jobs | 44 | Defined only by selectors; no cron schedules are in the export |
| Nodes selected by more than one job | 341 | 173 of them are loaded tables; the most shared node is in 5 jobs |
| Built nodes selected by no job | 357 | 261 views, 56 dynamic tables and 40 tables |
| Data Product nodes that read Enriched directly | 53 | They bypass Curated, so Curated checks do not protect them |
| Subgraphs | 87 with members | A node belongs to up to 13 subgraphs; 417 nodes belong to none |
| Environments | 5 | PROD, PREPROD, TEST, INTEGRATION and one ephemeral slot; mappings differ only by database prefix |

## Recommended approach

1. Phase 0, prepare. Fix what would be copied into Dagster as a defect: the three append-risk facts, the 13 unresolved retention references, stale job selector terms. Run the pack 05 checks once in Snowflake to get a baseline.
2. Phase 1a, orchestrate. Dagster owns ordering, schedules and checks; Coalesce still executes the SQL through its run API. Aim for exact parity with the 44 jobs.
3. Phase 1b, gate. Split execution into stages so that blocking checks on dimensions run before fact loads.
4. Phase 2, go native, one node type at a time and only where the Coalesce template has been reproduced and parity-tested.

Reasoning: the templates carry a lot of behaviour (Type 2 versioning, persistent-stage merges, zero-key members, retention tags, looped loads). Moving orchestration first changes one thing at a time and keeps a working fallback.

## Guidelines

### 1. Asset keys

- Use one asset per node, keyed `[database without the environment prefix, schema, object]`, for example `CURATED/DEFAULT/DIM_DATE`. `node_migration_inventory.csv` holds the key for all 2,398 nodes; there are no duplicates.
- Reasoning: environment mappings differ only by prefix, so the same keys, selections and check manifests work in every environment, and the key still maps one-to-one to a Snowflake object.
- Dagster names accept letters, digits and underscores only. One object, `RAW_GENTRACK.EMS_INST_STATUS#REGISTRY`, fails that rule; the suggested key replaces `#` with `_`. Keep the physical name in asset metadata.

### 2. Asset grain and execution grouping

Node-level keys, executed in groups. The alternatives fail on the export's own numbers:

| Option | Problem |
| --- | --- |
| One asset per Coalesce job | 341 nodes are selected by more than one job, and an asset key can have only one definition. Lineage and checks would also stop at the job. |
| One asset per subgraph | Nodes belong to up to 13 subgraphs and 417 belong to none. |
| One Coalesce run per node | 1,103 run calls per full refresh; this multiplies API calls and concurrent runs. Your notes record scheduler 409 responses under concurrent runs, so confirm the limit first. |

- Phase 1a: one subsettable multi-asset that covers every runnable node. Each Dagster job selects a subset, and the function turns the selected keys into one Coalesce run. Dagster documents multi-asset decorators and factory methods as the patterns for wrapping an external tool (https://docs.dagster.io/integrations/guides/integration-approaches).
- Phase 1b: split that multi-asset into stages. A blocking check can only stop steps that come after it, so a dimension check cannot stop a fact load that runs inside the same Coalesce call.
- Derive the stages from `asset_dependencies.csv`, not from layer names. The layers are not strictly ordered. Besides the 373 Curated-to-Transform edges, the graph has 29 edges from Transform nodes into Enriched nodes, 9 from Transform into Raw, 6 from Curated into Enriched and 3 from Data Product into Curated. A stage boundary drawn by layer name can therefore create a cycle between stages.

### 3. Sources, views and dynamic tables

- Declare the 393 sources as external assets with `AssetSpec`; Dagster documents this for tables that already exist in Snowflake (https://docs.dagster.io/integrations/libraries/snowflake/using-snowflake-with-dagster-io-managers). In the test, an upstream selection such as `+key:"..."` did not return external assets, which is the behaviour you want: Dagster never tries to load them.
- Views (636): nothing runs at refresh for the standard view type. This includes `DIM_HOUR_OF_DAY`, `ENRICHED_HVSPEC_CURRENT_ASSET` and `STAGE_EIEP3_DETAIL_DATA_QUALITY_SUMMARY`, which are configured as tables but created as views. Keep them as assets for lineage, and let the Coalesce deploy keep creating them. The 64 data-security-package views use a package node type whose templates were not inspected.
- Dynamic tables (265): Snowflake owns the refresh. Observe freshness rather than materialise. 56 of them are in no job and refresh on their own lag; the other 209 are selected by jobs today, so keep them in the Coalesce run in phase 1.

### 4. Dependencies

- Load the 3,266 graph edges from `asset_dependencies.csv` as explicit `deps`.
- Treat the 103 `ref_no_link` references by class (`hidden_dependencies.csv`):

| Class | References | Action |
| --- | --- | --- |
| Back-reference to a downstream object | 64 | Do not add as a dependency. The node reads the previous load of an object it feeds; adding these edges creates 51 cycles. |
| Self-read | 16 | Do not add. Review rerun behaviour. |
| Target not in the export | 11 | 9 distinct objects (7 in `BI_SMARTMETER`, `RAW_DEFAULT.REGULATORY_DOCS`, `TRANSFORM_SAFETY.FUNCTION_PARSE_CSV`). Confirm they exist and declare them as external assets or resources. |
| Hidden upstream dependency | 9 | Add as explicit dependencies. Nothing orders these pairs today. They are already in `asset_dependencies.csv`. |
| Already a graph dependency | 3 | No action. |

- Reasoning: Coalesce orders nodes by linked references only. The 9 hidden upstream pairs work today by job order or by luck; an orchestrator that runs steps in parallel will expose them.

### 5. Stateful nodes and reruns

565 nodes are flagged `rerun_review_needed` in `node_migration_inventory.csv` (539 of the 1,103 loaded tables). Reasons, which overlap:

| Reason | Nodes |
| --- | --- |
| Persistent stage (merge with history) | 235 |
| Reads run-time parameters | 133 |
| Pre-SQL with statements | 118 |
| File load through COPY INTO | 111 |
| Post-SQL with statements | 84 |
| Reads an object it feeds (prior state) | 64 |
| Reads itself | 16 |
| Fact loaded by INSERT with no business key | 6 |
| Type 2 dimension | 3 |
| Looped load | 3 |
| Table loaded without truncate | 2 |

- Dagster retries, backfills and re-executions assume a step can run twice safely. Decide per reason whether that holds before enabling any retry policy.
- Three facts append on every run as exported: `FACT_DISTRIBUTED_GENERATION_EVENT`, `FACT_MATERIAL_DOCUMENTS`, `FACT_HSE_STATISTICS`. Fix them, or exclude them from retries, before cutover.
- The COPY INTO template truncates and forces a reload when `loadType` is `Reload` or `truncateBefore` is set. A rerun with the wrong parameter either reloads everything or skips files.
- Do not partition assets in phase 1. Dagster marks partitioned asset checks as a preview feature (https://docs.dagster.io/guides/test/asset-checks). The half-hourly looped loads are the natural candidates later.

### 6. Run-time parameters

- 133 nodes read `parameters.<name>` values. The environment files in the export hold no parameter values, so collect them from the Coalesce environment and job settings.
- When the Start a Run request includes `parameters`, it defines the complete set and environment defaults are not merged in (https://docs.coalesce.io/docs/api/runs/startrun). Either omit the field or send every parameter.

### 7. Jobs to selections

- `job_selector_inventory.csv` holds each of the 44 jobs with its selector, the nodes it resolves to, and a translated Dagster selection string. `job_node_membership.csv` lists the members.
- Translation rules, using Dagster's selection syntax (https://docs.dagster.io/guides/build/assets/asset-selection-syntax/reference):

| Coalesce selector | Dagster selection |
| --- | --- |
| `{ location: L name: N }` | `key:"<DB>/<SCHEMA>/<N>"` |
| `+{ ... }` and `{ ... }+` | `+key:"..."` and `key:"..."+` |
| `{ subgraph: "S" }` | `tag:"coalesce_subgraph/<s>"="true"`, one tag per subgraph a node belongs to (`subgraph_membership.csv`) |
| Name wildcard | `key:"<DB>/<SCHEMA>/*N*"` |
| `OR`, `AND` | `or`, `and` |
| Exclude selector | `(<include>) and not (<exclude>)` |

- Three traps found while testing: a tag filter without a value does not match a tag whose value is `true`; the include part needs brackets before `and not`; and a trailing `OR` in a selector is invalid in Dagster.
- Clean up before translating: 13 selector terms in 7 jobs match no node (including references to locations `BI_CORE` and `BI_SMARTMETER`), one selector ends with a dangling `OR`, and two jobs mix `AND` and `OR` without brackets. Confirm the intended precedence for those two in Coalesce.
- 40 loaded tables are in no job. Find out how they are refreshed (ad hoc runs, API selectors, or not at all) before deciding whether they need a schedule. The six Curated ones are `DIM_CUSTOMER`, `DIM_SALES_DOCUMENT_SCHEDULE_LINE`, `DIM_TRADING_PERIOD`, `DIM_TRANSFER_ORDER`, `DIM_TRANSFER_ORDER_ITEM` and `DIM_VENDOR_PURCHASING`.
- 173 loaded tables are in more than one job. Two Dagster jobs can load the same table at the same time; add a concurrency limit per asset or schedule the overlapping jobs apart.

### 8. Schedules in New Zealand time

- The export contains no cron expressions, so no schedule could be converted. Export them from the Coalesce scheduler or whichever tool triggers the jobs, with their time zone.
- Set `execution_timezone="Pacific/Auckland"` on every schedule; Dagster's default is UTC. A time that does not exist on a daylight-saving change runs at the next existing time, and a time that occurs twice runs at the second occurrence (https://docs.dagster.io/guides/automate/schedules/customizing-execution-timezone).
- Reasoning: stating the schedule in local time removes the twice-yearly UTC offset change. Avoid start times between 02:00 and 03:00, the hour New Zealand skips and repeats.
- Coalesce documents its own time zone and daylight-saving behaviour (https://docs.coalesce.io/docs/deploy-and-refresh/refresh/time-changes); compare it with the above before switching each schedule.

### 9. Checks

- Generate asset checks from `05-integrity-checks/checks_manifest_<ENV>.csv` with a factory; Dagster documents the factory pattern for this (https://docs.dagster.io/guides/test/asset-checks). `dagster_checks_from_manifest.py` is a working example.
- ERROR rows become blocking checks and WARN rows non-blocking: 828 and 495 of the 1,323 asset-bound checks, on 202 assets. A blocking check that fails stops downstream assets in the same run.
- Keep the 173 heavy checks out of load jobs and give them their own schedule. Checks run by default with any job that targets their asset, so build load-job selections that name the light checks explicitly.
- `RET-0112` (retention tags across all tables) has no single asset. Schedule it as a plain job, at least two hours after loads, because the Account Usage view it reads can lag by up to 120 minutes (https://docs.snowflake.com/en/sql-reference/account-usage/tag_references).
- Start every check as non-blocking in the parallel-run period. Turn blocking on per check type once the baseline is clean; otherwise existing data defects will stop loads on day one.
- Coalesce's run status reports `hasTestFailures` (https://docs.coalesce.io/docs/api/runs/run-status). Surface it in the bridge so the Coalesce node tests are not lost.

### 10. Retention

- Retention tags are set by the node templates during the run, so phase 1 keeps them. Any node moved to native SQL in phase 2 must set the tag itself.
- The export has no purge logic. If enforcement is wanted, Dagster is a natural place for it, but only after pack 01 has confirmed the tags and the retention clock.

### 11. Environments and deploys

- One code location per environment, selected by an environment variable that supplies the database prefix and the Coalesce environment ID.
- Deploys stay in CI. The Start a Run page describes `forceIgnoreWorkspaceStatus` as the switch that allows a refresh when the last deployment to the environment failed, and warns that it can leave the environment in a worse state (https://docs.coalesce.io/docs/api/runs/startrun). Leave it off and treat a failed deploy as a reason to stop schedules.

### 12. Packages and special node types

Handle separately: the data-security package (64 Data Product views), the external-data package (2 tables), the Cortex package (1 search service) and the base-node-types package (1 table). Their templates were not inspected, so their run behaviour is unknown.

### 13. Parity, parallel run, cutover and rollback

- Phase 1 parity is about ordering and completeness, because Coalesce still runs the SQL: the same nodes run, in a valid order, with the same parameters.
- Phase 2 parity is about data. Build the native version into a shadow schema and compare:

```sql
-- Replace the two object names and the audit columns to ignore.
SELECT 'ROW_COUNT' AS TEST,
       (SELECT COUNT(*) FROM EDW_TEST_CURATED.DEFAULT.DIM_EXAMPLE) AS COALESCE_VALUE,
       (SELECT COUNT(*) FROM EDW_TEST_CURATED.DAGSTER_SHADOW.DIM_EXAMPLE) AS DAGSTER_VALUE
UNION ALL
SELECT 'CONTENT_HASH',
       (SELECT HASH_AGG(*) FROM (SELECT * EXCLUDE (SYSTEM_CREATE_DATE, SYSTEM_UPDATE_DATE) FROM EDW_TEST_CURATED.DEFAULT.DIM_EXAMPLE)),
       (SELECT HASH_AGG(*) FROM (SELECT * EXCLUDE (SYSTEM_CREATE_DATE, SYSTEM_UPDATE_DATE) FROM EDW_TEST_CURATED.DAGSTER_SHADOW.DIM_EXAMPLE));

-- Rows that differ, in either direction.
(SELECT * EXCLUDE (SYSTEM_CREATE_DATE, SYSTEM_UPDATE_DATE) FROM EDW_TEST_CURATED.DEFAULT.DIM_EXAMPLE
 MINUS
 SELECT * EXCLUDE (SYSTEM_CREATE_DATE, SYSTEM_UPDATE_DATE) FROM EDW_TEST_CURATED.DAGSTER_SHADOW.DIM_EXAMPLE)
UNION ALL
(SELECT * EXCLUDE (SYSTEM_CREATE_DATE, SYSTEM_UPDATE_DATE) FROM EDW_TEST_CURATED.DAGSTER_SHADOW.DIM_EXAMPLE
 MINUS
 SELECT * EXCLUDE (SYSTEM_CREATE_DATE, SYSTEM_UPDATE_DATE) FROM EDW_TEST_CURATED.DEFAULT.DIM_EXAMPLE);
```

- Surrogate keys generated by sequences will differ between two independent builds; compare on business keys for dimensions and resolve fact keys through them.
- Rollback: keep the Coalesce jobs and their schedules defined but paused until one full cycle, including a month-end, has run from Dagster.

## Coalesce bridge sketch

Not run. Field names come from the Start a Run and Check Run Status pages cited above; the base URL, authentication header and the status values to wait for must be taken from the Coalesce documentation for your region.

```python
@dg.multi_asset(specs=RUNNABLE_SPECS, can_subset=True, name="coalesce_nodes")
def coalesce_nodes(context: dg.AssetExecutionContext, coalesce: CoalesceResource):
    # NODE_FOR_KEY maps an asset key to its Coalesce (location, name) pair.
    nodes = [NODE_FOR_KEY[key] for key in sorted(context.selected_asset_keys)]
    selector = " OR ".join(f"{{ location: {location} name: {name} }}" for location, name in nodes)
    run_counter = coalesce.post("/scheduler/startRun", json={
        "runDetails": {"environmentID": coalesce.environment_id, "includeNodesSelector": selector},
        "userCredentials": coalesce.snowflake_key_pair_credentials(),
        # "parameters": {...}  # complete set only; environment defaults are not merged in
    })["runCounter"]
    status = coalesce.poll("/scheduler/runStatus", params={"runCounter": run_counter})  # until a terminal runStatus
    if status["runStatus"] not in coalesce.success_statuses or status.get("hasTestFailures"):
        raise dg.Failure(f"Coalesce run {run_counter} ended as {status['runStatus']}", metadata={"run_link": status.get("runLink")})
    for key in context.selected_asset_keys:
        yield dg.MaterializeResult(asset_key=key, metadata={"coalesce_run": run_counter})
```

Points to settle when building it:

- The maximum selector length the API accepts. The largest job resolves to 648 nodes including 117 sources, and a selector that names each node would be far longer than any selector in the export (the longest is about 7,200 characters). Passing `jobID` is the alternative for whole jobs.
- Cancellation. The Runs API lists a Stop Active Run endpoint (https://docs.coalesce.io/docs/category/runs-api); call it when Dagster cancels the step, otherwise the Coalesce run keeps going.
- Retries. The same page lists Retry Failed Run, which reruns only the failed nodes. Decide whether a Dagster retry uses it or starts a new run, in light of the stateful nodes in guideline 5.

## Checklist

### Before any Dagster code

- [ ] Run the pack 05 light checks in one environment and record the baseline.
- [ ] Run pack 01 SQL; decide who owns retention enforcement.
- [ ] Fix or accept the three append-risk facts.
- [ ] Confirm fact grain text with owners (pack 02).
- [ ] Review the history join findings (pack 03) and the legacy verdicts (pack 04).
- [ ] Export the real schedules, with time zone, from the Coalesce scheduler.
- [ ] Collect run-time parameter values per environment and per job.
- [ ] Clean the 13 stale selector terms, the dangling `OR`, and confirm precedence for the two mixed `AND`/`OR` jobs.
- [ ] Decide how the 40 tables in no job are refreshed.
- [ ] Confirm Coalesce API limits: concurrent runs, selector length, rate limits.

### Building phase 1

- [ ] Generate assets from `node_migration_inventory.csv`: external sources, runnable nodes, views, dynamic tables.
- [ ] Load dependencies from `asset_dependencies.csv`, including the 9 hidden upstream pairs.
- [ ] Declare the 9 objects that are referenced but not in the export.
- [ ] Do not add the 64 back-references or the 16 self-reads as dependencies.
- [ ] Tag assets from `subgraph_membership.csv`.
- [ ] Build the 44 jobs from `job_selector_inventory.csv` and compare each with Coalesce's own job preview.
- [ ] Build the Coalesce bridge with key-pair credentials, polling, cancellation and `hasTestFailures` handling.
- [ ] Generate checks from the manifest; all non-blocking at first; heavy checks on a separate schedule.
- [ ] Create schedules with `execution_timezone="Pacific/Auckland"`, none between 02:00 and 03:00.
- [ ] Add concurrency limits for tables that several jobs load.

### Parallel run

- [ ] Run Dagster in a non-production environment for each job and compare the set of nodes run and their order with the Coalesce run.
- [ ] Compare check results between a Coalesce-scheduled load and a Dagster-scheduled load.
- [ ] Rerun one job twice in a row and confirm row counts on the flagged stateful nodes do not change.
- [ ] Verify retention tags after a Dagster-triggered load (`verify_retention_tags.sql`).
- [ ] Test a failed node, a cancelled run and a retry.

### Cutover

- [ ] Switch schedules one job at a time; pause, do not delete, the Coalesce schedule.
- [ ] Turn on blocking for check types with a clean baseline.
- [ ] Split execution into stages so dimension checks gate fact loads.
- [ ] Keep the rollback path until a full cycle including month-end has passed.

### Phase 2, per node type

- [ ] Reproduce the template (merge, Type 2, zero key, tags, pre-SQL and post-SQL) and review it.
- [ ] Build into a shadow schema and pass the parity SQL.
- [ ] Pass grain, key, history and orphan checks on the native build.
- [ ] Re-apply retention tags in the native load.

## Decisions needed from you

1. Execution grouping: the recommendation is node-level keys with one subsettable multi-asset first, then stages. The grain decision was still open in your notes.
2. Where schedules come from, since the export has none.
3. Whether retention will be enforced, and by which system.
4. Which version a fact row should take from a Type 2 dimension: valid on the event date, or current at load.
5. Whether the two mixed `AND`/`OR` selectors are meant as evaluated here (AND first).

## Files in this pack

| File | Rows | Purpose |
| --- | --- | --- |
| `node_migration_inventory.csv` | 2,398 | Per node: layer, type, PROD object, suggested asset key, Dagster treatment, upstream and downstream counts, hidden references, pre-SQL and post-SQL statements, jobs, subgraphs, blocking and warning checks, rerun review flag and reasons. |
| `asset_dependencies.csv` | 3,275 | 3,266 graph edges and the 9 hidden upstream pairs, as asset keys and node names. |
| `hidden_dependencies.csv` | 103 | Every `ref_no_link` reference with its class and action. |
| `job_selector_inventory.csv` | 44 | Selector, features, resolved node counts, items to confirm, translated Dagster selection. |
| `job_node_membership.csv` | 2,294 | Job to node. |
| `job_selection_parity.csv` | 44 | Result of resolving each translated selection in Dagster against the static evaluation. |
| `subgraph_membership.csv` | 3,010 | Subgraph to node, with the Dagster tag key. |
| `dagster_checks_from_manifest.py` | | Check factory example. |

## Validation performed

- Check factory: loaded under Dagster 1.13.35 on Python 3.12. It built 1,323 checks on 202 assets (828 blocking, 495 non-blocking) and passed `Definitions.validate_loadable`. The heavy-checks job ran in process against a stub connection: with a stub count of 0 all 173 checks passed; with a stub count of 7 the run failed on blocking checks, as intended. No SQL reached Snowflake.
- Job selections: the whole export was loaded as 2,398 placeholder assets with 3,266 dependencies and subgraph tags. All 44 translated selections resolved to exactly the same built nodes as the static evaluation of the Coalesce selectors.
- Limit of that test: it proves the translation matches this guide's reading of the selectors (`+` as all upstream or downstream, `AND` before `OR`). It does not prove that reading matches Coalesce. Compare with Coalesce's job preview before relying on it.
- Not validated: the Coalesce bridge, any schedule, any check result, and the stage split.

## Sources

- Dagster asset checks: https://docs.dagster.io/guides/test/asset-checks
- Dagster asset selection syntax reference: https://docs.dagster.io/guides/build/assets/asset-selection-syntax/reference
- Dagster schedule time zones: https://docs.dagster.io/guides/automate/schedules/customizing-execution-timezone
- Dagster integration approaches: https://docs.dagster.io/integrations/guides/integration-approaches
- Dagster with Snowflake, external assets: https://docs.dagster.io/integrations/libraries/snowflake/using-snowflake-with-dagster-io-managers
- Coalesce Start a Run: https://docs.coalesce.io/docs/api/runs/startrun
- Coalesce Check Run Status: https://docs.coalesce.io/docs/api/runs/run-status
- Coalesce Runs API: https://docs.coalesce.io/docs/category/runs-api
- Coalesce time zones and daylight saving: https://docs.coalesce.io/docs/deploy-and-refresh/refresh/time-changes
- Snowflake TAG_REFERENCES view: https://docs.snowflake.com/en/sql-reference/account-usage/tag_references
