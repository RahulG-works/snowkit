# MDP Coalesce analysis

Static analysis of the Coalesce export `mdp-coalesce-repo-main.zip` at the root of this repository (SHA-256 `279d4ea801b87d8b30dcc006c49277c4eb019997aea78961e92053c2a9e51797`), produced on 1 January 2027.

Everything here is derived from the metadata in that export. Nothing was run against Coalesce or Snowflake, and no file outside this folder was changed.

## Start here

| Document | What it covers |
| --- | --- |
| `mdp-coalesce-repo-analysis.md` | Repository analysis and inventory: 2,398 nodes, jobs, subgraphs, environments, packages, quality review |
| `data-model/mdp-data-model.md` | Derived data model and lineage |
| `independent-model-review/Verification.md` | Independent verification of the model and lineage |
| `methodology-assessment/mdp-methodology-assessment.md` | Assessment against Inmon, Kimball and Data Vault |
| `methodology-review/MDP-Methodology-Independent-Verification.md` | Independent verification of that assessment |
| `remediation/MDP_Remediation_Pack_Summary.md` | Remediation packs: retention, fact grain, history joins, conformance, integrity checks |
| `remediation/06-dagster-migration/MDP_Coalesce_to_Dagster_Migration_Guidelines.md` | Coalesce-to-Dagster migration guidelines and checklist |

Later documents correct a few figures in earlier ones. The corrections are listed in the remediation summary; the earlier reports were not reissued.

## Folders

| Folder | Contents |
| --- | --- |
| `inventory/` | Node, column, dependency, job, subgraph and environment inventories as CSV and JSON, with a data dictionary |
| `data-model/` | Entities, columns, relationships and lineage |
| `independent-model-review/` | Audit script, evidence and conflicts from the model verification |
| `methodology-assessment/` | Assessment and the evidence scripts behind it |
| `methodology-review/` | Verification of the assessment, with reviewed fact mappings and scores |
| `remediation/` | Six packs with inventories, ready-to-run Snowflake SQL for four environments, check manifests and Dagster migration inventories |
| Top level | The Ruby scripts that generate the inventory, report and data model, and `reproduce.sh` |

## Status of the SQL and the checks

- No check has been executed against data. The SQL in `remediation/` was parsed for syntax only.
- Relationships are logical. The export declares no foreign keys.
- The Dagster check factory and job-selection translation were tested locally with placeholder assets and a stub connection. The Coalesce bridge code in the migration guide is a sketch and has not been run.

## Reproducing

Requirements: Bash, Ruby with its standard libraries, and `unzip`.

```bash
# Inventory and report, written to a separate directory.
./reproduce.sh /tmp/mdp-coalesce-reproduction

# The other scripts read the export from ./extracted, which is not committed.
mkdir -p extracted && unzip -q ../mdp-coalesce-repo-main.zip -d extracted
ruby remediation/gen06.rb
```

## Differences from the original working folder

- Copies of the export (`source/`, `extracted/`) are left out; the export is already at the repository root.
- The zip evidence bundles are left out because every file in them is present here unpacked.
- `independent-model-review/bundle/` is left out because it was an identical copy of `data-model/` and three top-level scripts. `independent-model-review/audit.rb` expects that copy and an extraction under `independent-model-review/source/`.
- Absolute local paths in scripts and reports were replaced with paths relative to this folder.
- `reproduce.sh` falls back to the export at the repository root.
- `BUNDLE_README.md` describes the original bundle layout, including the `source/` folder that is not committed here.
