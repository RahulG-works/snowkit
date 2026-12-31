# Pack 04: Dimension conformance and legacy objects

Recommendation addressed: validate dimension conformance before consolidating legacy objects.

## What the export shows

- 43 facts reference 110 base dimensions through 298 key columns (262 distinct fact-to-dimension pairs, 133 distinct lookup objects).
- 39 key columns resolve through a role-playing view rather than the base dimension.
- `DIM_DATE` is the main conformed dimension: 35 facts in all five subject areas, 53 key columns, 13 role-playing views. `DIM_ICP` serves 13 facts in three areas and `DIM_TIME_OF_DAY` 8 facts in four.
- Only 6 base dimensions are shared by more than one subject area (`DIM_DATE`, `DIM_ICP`, `DIM_TIME_OF_DAY`, `DIM_SERVICE_REQUEST`, `DIM_MONTH`, `DIM_TRANSFORMER`), and 68 are used by exactly one fact.
- 29 role-playing views: 25 are plain projections of their base, 4 filter or compute (`DIM_MEDICALLY_DEPENDENT_ICP_TRACKING`, `DIM_HOUR_OF_DAY`, `DIM_READING_MONTH`, `DIM_DATE_SF` with 50 computed columns). A view that filters or computes is not the same dimension as its base; Kimball's role-playing dimension is the same physical dimension presented under another name (https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/role-playing-dimension/).

## Legacy objects

| Legacy object | Consumers in the export | Conformed counterpart | Verdict |
| --- | --- | --- | --- |
| `DIMNETWORKICP` | 8 | `DIM_ICP` | Do not consolidate yet |
| `DIMICPREGISTRY` | 5 | `DIM_ICP_REGISTRY_HISTORY` | Do not consolidate yet |
| `DIMTRANSFORMER` | 3 | `DIM_TRANSFORMER` | Consolidation candidate after validation |
| `DIMTRADINGPERIOD` (view) | 1 | `DIM_TRADING_PERIOD` | Repoint the consumer, then drop the alias |
| `DIMMETSERVICEELEMENT`, `DIMMETSERVICELOCATION` | 0 | none found by name | Retire candidates |
| `DIMMETERDATAPROVIDER`, `DIMENERGYFLOWDIRECTION`, `DIMDDACONTRACT`, `DIMDDAFILE` | 4, 3, 2, 2 | none found by name | Keep |

Reasoning for the two "do not consolidate yet" verdicts: both legacy dimensions are versioned and are joined point-in-time by the half-hourly transforms, while `DIM_ICP` flags no change-tracking columns. Repointing consumers to it would replace as-was attributes with current ones and change historical results. Kimball's test for conformance is that the dimensions share keys, column names, definitions and values (https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/conformed-dimension/); the SQL below measures exactly that.

## Files

| File | Purpose |
| --- | --- |
| `bus_matrix.csv` | 43 facts by 110 base dimensions; each cell is the number of key columns. |
| `bus_matrix_long.csv` | 298 rows: fact, key column, lookup object and key, kind, base dimension, basis of the mapping. |
| `dimension_usage.csv` | Per base dimension: facts, subject areas, key columns, role-playing views used. |
| `role_playing_views.csv` | 29 views: base, classification, computed columns, clause, keys, facts using it. |
| `legacy_objects.csv` | The ten legacy objects with consumers, counterpart, verdict and preconditions. |
| `sql/<ENV>/conformance_report.sql` | Row counts of each role-playing view against its base, and key coverage between legacy and conformed dimensions in both directions. |
| `sql/<ENV>/attribute_profile.sql` | For three legacy pairs: joins current rows on the natural key and counts, per paired attribute, the keys whose values differ. |
| `sql/<ENV>/legacy_object_usage.sql` | Who read each legacy object in the last 90 days, from `SNOWFLAKE.ACCOUNT_USAGE.ACCESS_HISTORY` (Enterprise Edition or higher). |

## Gate before consolidating any legacy object

- [ ] Key coverage is complete in both directions (`conformance_report.sql`, part 2).
- [ ] The attribute profile shows no unexplained differences for the attributes consumers use.
- [ ] `legacy_object_usage.sql` shows no readers outside Coalesce, or those readers are repointed.
- [ ] For versioned legacy dimensions, the history checks in pack 03 pass and the conformed side can answer the same point-in-time question.
- [ ] Fact grain (pack 02) and orphan checks (pack 05) pass on the consuming facts after a trial repoint in a non-production environment.

The natural key used for the transformer pair (`TRANSFORMERCODE` to `TRANSFORMER_CODE`) is a candidate chosen by name. Confirm it before trusting that profile. The SQL was parsed for syntax and has not been run.
