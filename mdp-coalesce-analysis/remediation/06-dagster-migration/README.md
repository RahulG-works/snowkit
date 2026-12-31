# Pack 06: Coalesce-to-Dagster migration

Recommendation addressed: incorporate the checks into the Coalesce-to-Dagster migration.

Start with `MDP_Coalesce_to_Dagster_Migration_Guidelines.md`. It holds the guidelines with their reasoning, the checklist by phase, the file descriptions, the validation performed and the sources.

| File | Rows |
| --- | --- |
| `node_migration_inventory.csv` | 2,398 |
| `asset_dependencies.csv` | 3,275 |
| `hidden_dependencies.csv` | 103 |
| `job_selector_inventory.csv` | 44 |
| `job_node_membership.csv` | 2,294 |
| `job_selection_parity.csv` | 44 |
| `subgraph_membership.csv` | 3,010 |
| `dagster_checks_from_manifest.py` | check factory example |

The two test scripts are in `../scratch`: `test_dagster_example.py` (check factory) and `test_selection_parity.py` (job selections). Both use placeholder assets and a stub connection; neither contacts Snowflake or Coalesce.
