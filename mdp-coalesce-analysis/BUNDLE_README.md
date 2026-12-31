# MDP Coalesce Analysis Evidence Bundle

This bundle contains a read-only static analysis of `mdp-coalesce-repo-main.zip` from [RahulG-works/snowkit](https://github.com/RahulG-works/snowkit), including the full node/column inventories, aggregate metrics, supplemental SQL-reference audits, validation results, and reproducibility scripts.

## Start here

- `mdp-coalesce-repo-analysis.md` — complete findings, limitations, remediation plan, and validation commands.
- `inventory/data_dictionary.md` — grain and field definitions for all 17 CSV inventories.
- `inventory/nodes.csv` — 2,398-node master inventory.
- `inventory/columns.csv` — 85,836-column inventory.
- `inventory/analysis_summary.json` — complete aggregate metrics.
- `inventory/validation_results.json` — 42 reproducibility checks; all passed.

The source archive is included under `source/` so the bundle is self-contained. Its SHA-256 is:

```text
279d4ea801b87d8b30dcc006c49277c4eb019997aea78961e92053c2a9e51797
```

## Reproduce the analysis

Requirements: Bash, Ruby with the standard `yaml`, `json`, `csv`, `set`, `digest`, and `fileutils` libraries, plus Info-ZIP `unzip` and `zipinfo`.

```bash
./reproduce.sh
```

By default, outputs are written to a new `reproduced/` directory and do not overwrite the supplied report or inventory. To choose another output directory:

```bash
./reproduce.sh /tmp/mdp-coalesce-reproduction
```

The script extracts the included source archive if needed, regenerates all inventories, runs selector and integrity checks, and rebuilds the report and data dictionary. It does not need network access.

## Runtime validation is separate

Reproduction is static only. The following were not executed because they require authorized Coalesce/Snowflake access:

- Coalesce compilation or deployment planning;
- Coalesce job execution or scheduler inspection;
- Snowflake object, policy, query-history, performance, or cost checks.

Ready-to-run Coalesce plan and read-only Snowflake existence-check examples are in section 11 of the report. Do not run `coa deploy` as part of this review.

## Interpretation warning

`estimated_job_count` and `estimated_jobs` are limited literal/wildcard matches, not runtime scheduling coverage. Likewise, `unresolved_in_export` and `not_modeled_in_export` are validation queues, not confirmed deployment failures. The report distinguishes confirmed static findings from items that need Coalesce or Snowflake validation.