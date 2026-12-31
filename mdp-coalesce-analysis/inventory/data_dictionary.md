# Inventory Data Dictionary

Generated for the MDP Coalesce static inventory on 1 January 2027 (Pacific/Auckland). All row counts are logical CSV records parsed with Ruby's CSV parser, not physical line counts.

## Conventions

- Join `nodes.csv` to `columns.csv` and `dependencies.csv` using node UUIDs, and to most other logical inventories using `location` + `name`.
- `internal` means the target location/name exists in this export. It does not prove physical deployment or runtime availability.
- `unresolved_in_export` and `not_modeled_in_export` are validation queues, not confirmed deployment errors.
- Booleans are serialized as `true` or `false`; empty fields mean absent or not applicable in the source export.
- Estimated job fields do not emulate Coalesce job operators and must not be used as production scheduling coverage.
- Descriptions and selectors can contain embedded newlines or semicolons; parse the CSV rather than splitting lines or assuming semicolons are safe delimiters.

## `files.csv`

**Grain:** One row per file extracted from the source ZIP.  
**Logical rows:** 2618  
**Source:** Static analysis of the [source archive](https://raw.githubusercontent.com/RahulG-works/snowkit/main/mdp-coalesce-repo-main.zip).

| Field | Meaning |
| --- | --- |
| `path` | File path relative to the extracted mdp-coalesce-repo-main root. |
| `top_level` | First path component, or (root) for files at the project root. |
| `extension` | Lower/actual filename extension as exported; (none) when there is no extension. |
| `bytes` | Uncompressed file size in bytes. |
| `sha256` | SHA-256 of the extracted file contents. |

## `nodes.csv`

**Grain:** One row per exported Coalesce node; node UUID and location/name are unique.  
**Logical rows:** 2398  
**Source:** Static analysis of the [source archive](https://raw.githubusercontent.com/RahulG-works/snowkit/main/mdp-coalesce-repo-main.zip).

| Field | Meaning |
| --- | --- |
| `file` | Source YAML filename under nodes/. |
| `id` | Node UUID from the Coalesce export. |
| `name` | Logical Coalesce node name. |
| `location` | Declared Coalesce storage location. |
| `operation_type` | Coalesce operation type: sql or sourceInput. |
| `sql_type` | Raw Coalesce node-type identifier, including package-qualified IDs. |
| `node_type` | Resolved display name for sql_type. |
| `node_type_disabled` | True when the local definition or package configuration disables the used type. |
| `materialization` | Declared materialization: table, view, dynamic table, cortex search service, or blank for source inputs. |
| `deploy_enabled` | False only when deployEnabled is explicitly false; every exported node is true in this inventory. |
| `description` | Operation description from the export; blank means absent. |
| `override_sql` | Whether override SQL is enabled. |
| `multisource` | Whether the node is marked as multisource. |
| `database_override` | Explicit database override, if present. |
| `schema_override` | Explicit schema override, if present. |
| `version` | Node version value from the operation metadata. |
| `column_count` | Number of column entries in the node metadata. |
| `columns_with_descriptions` | Columns with a nonblank description. |
| `columns_with_source_refs` | Columns with a nonblank transform or at least one source column reference. |
| `columns_with_transforms` | Columns with a nonblank source-reference transform. |
| `business_key_columns` | Columns marked isBusinessKey=true. |
| `surrogate_key_columns` | Columns marked isSurrogateKey=true. |
| `columns_with_tests` | Columns with at least one active (true) applied column test; excludes false-only appliedColumnTests flags. |
| `node_test_count` | Number of applied node-level test definitions. |
| `enabled_column_test_ids` | Count of enabledColumnTestIDs entries. |
| `tests_enabled` | Whether testsEnabled is true in node configuration. |
| `source_mapping_count` | Number of sourceMapping entries. |
| `dependency_count` | Number of unique declared dependency location/name pairs for this node. |
| `no_link_ref_count` | Number of unique structured noLinkRefs location/name pairs for this node. |
| `custom_sql_source_count` | Number of source mappings containing nonblank custom SQL. |
| `pre_sql_present` | Whether nonblank preSQL is configured. |
| `post_sql_present` | Whether nonblank postSQL is configured. |
| `select_distinct` | Whether selectDistinct is enabled. |
| `group_by_all` | Whether groupByAll is enabled. |
| `truncate_before` | Whether truncateBefore is enabled. |
| `insert_zero_key` | Whether zero-key record insertion is enabled. |
| `insert_strategy` | Declared insert strategy, when present. |
| `data_classification` | Configured data classification, or blank when absent. |
| `data_domain` | Configured data domain, or blank when absent. |
| `retention_policy` | Normalized disposal type, duration, and period type from the first populated retention item. |
| `column_tag_items` | Total columnTaggingTabular item entries, including entries without a usable column reference. |
| `column_tag_references` | Tag items containing a taggedColumns name or columnCounter. |
| `column_tag_named_references` | Tag items whose taggedColumns contains a literal column name. |
| `column_tags` | Semicolon-separated masking-policy tag values and their item counts. |
| `masking_enabled` | Whether enableMasking is true. |
| `row_access_enabled` | Whether enablerowacessMasking is true (the source field spelling is preserved). |
| `warehouse` | warehouseName configuration value, literal or parameter expression. |
| `refresh_mode` | Declared refresh mode, when present. |
| `lag_specification` | Declared dynamic-table lag setting, when present. |
| `external_uri` | Configured external URI; may be blank or a placeholder. |
| `storage_integration` | Configured storage integration, when present. |
| `stage_name` | Configured stage name, when present. |
| `file_type` | Copy Into file format, when present. |
| `source_dependencies` | Semicolon-separated logical source dependency descriptions collected by the analyzer. |
| `internal_upstream_count` | Direct incoming edges in the resolved metadata graph. |
| `internal_downstream_count` | Direct outgoing edges in the resolved metadata graph. |
| `topological_level` | Longest upstream path length from a root; not a runtime duration or criticality score. |
| `subgraph_count` | Number of subgraphs containing this node UUID. |
| `subgraphs` | Semicolon-separated names of subgraphs containing this node. |
| `estimated_job_count` | Number of jobs whose limited literal/wildcard expansion matched this node; not runtime scheduling. |
| `estimated_jobs` | Names of jobs in the limited literal/wildcard expansion; not runtime scheduling. |

## `columns.csv`

**Grain:** One row per column entry per node.  
**Logical rows:** 85836  
**Source:** Static analysis of the [source archive](https://raw.githubusercontent.com/RahulG-works/snowkit/main/mdp-coalesce-repo-main.zip).

| Field | Meaning |
| --- | --- |
| `node_id` | Parent node UUID; joins to nodes.csv.id. |
| `node_name` | Parent logical node name. |
| `location` | Parent node location. |
| `ordinal` | Zero-based column position in the exported metadata array. |
| `column_name` | Column name. |
| `data_type` | Declared data type exactly as exported; blank and unusual values are preserved for review. |
| `description` | Column description, or blank. |
| `nullable` | Nullable flag from the source metadata. |
| `business_key` | True when isBusinessKey is true. |
| `surrogate_key` | True when isSurrogateKey is true. |
| `test_count` | Number of active (true) applied column tests; excludes false-only flags. |
| `source_reference_count` | Number of sourceColumnReferences entries. |
| `has_transform` | True when at least one source reference has a non-whitespace transform. |

## `dependencies.csv`

**Grain:** One row per unique declared metadata dependency edge from a downstream node (deduplicated per node across source mappings).  
**Logical rows:** 3266  
**Source:** Static analysis of the [source archive](https://raw.githubusercontent.com/RahulG-works/snowkit/main/mdp-coalesce-repo-main.zip).

| Field | Meaning |
| --- | --- |
| `downstream_id` | Consuming node UUID. |
| `downstream_location` | Consuming node location. |
| `downstream_node` | Consuming node name. |
| `upstream_location_ref` | Referenced upstream location. |
| `upstream_node_ref` | Referenced upstream node name. |
| `status` | internal when the upstream location/name resolves to an exported node. |
| `resolved_upstream` | Resolved LOCATION.NODE representation, when internal. |

## `jobs.csv`

**Grain:** One row per Coalesce job YAML file.  
**Logical rows:** 44  
**Source:** Static analysis of the [source archive](https://raw.githubusercontent.com/RahulG-works/snowkit/main/mdp-coalesce-repo-main.zip).

| Field | Meaning |
| --- | --- |
| `file` | Source filename under jobs/. |
| `id` | Coalesce job ID. |
| `name` | Job name. |
| `include_selector` | Raw includeSelector text. |
| `exclude_selector` | Raw excludeSelector text. |
| `include_selector_count` | Number of brace-delimited include selector entries. |
| `exclude_selector_count` | Number of brace-delimited exclude selector entries. |
| `subgraph_references` | Semicolon-separated subgraph names referenced by selectors. |
| `explicit_node_selector_count` | Number of selector entries explicitly targeting nodes rather than subgraphs. |
| `estimated_direct_node_count_before_operators` | Limited literal/wildcard matches before Coalesce operators are applied; not runtime coverage. |
| `possible_trailing_boolean_operator` | True when selector text ends in AND or OR. |
| `unbalanced_braces` | True when selector brace counts do not balance. |

## `subgraphs.csv`

**Grain:** One row per Coalesce subgraph YAML file.  
**Logical rows:** 89  
**Source:** Static analysis of the [source archive](https://raw.githubusercontent.com/RahulG-works/snowkit/main/mdp-coalesce-repo-main.zip).

| Field | Meaning |
| --- | --- |
| `file` | Source filename under subgraphs/. |
| `id` | Subgraph ID. |
| `name` | Subgraph name. |
| `step_count` | Number of step entries, including unresolved markers. |
| `unique_step_count` | Number of unique step values. |
| `resolved_node_count` | Unique step UUIDs resolving to exported nodes. |
| `unknown_step_count` | Steps that are not exported node UUIDs. |
| `unknown_steps` | Semicolon-separated unresolved UUIDs or literal markers. |

## `environments.csv`

**Grain:** One row per Coalesce environment definition.  
**Logical rows:** 5  
**Source:** Static analysis of the [source archive](https://raw.githubusercontent.com/RahulG-works/snowkit/main/mdp-coalesce-repo-main.zip).

| Field | Meaning |
| --- | --- |
| `file` | Source filename under environments/. |
| `id` | Environment ID. |
| `name` | Environment name. |
| `mapping_count` | Number of location mappings. |
| `databases` | Semicolon-separated distinct target database names. |
| `missing_declared_locations` | Declared locations absent from this environment mapping; blank means none. |
| `undeclared_mappings` | Mappings for locations absent from locations.yml; blank means none. |

## `storage_locations.csv`

**Grain:** One row per declared storage location, with all environment mappings.  
**Logical rows:** 53  
**Source:** Static analysis of the [source archive](https://raw.githubusercontent.com/RahulG-works/snowkit/main/mdp-coalesce-repo-main.zip).

| Field | Meaning |
| --- | --- |
| `location` | Declared logical storage location from locations.yml. |
| `EDW_INTEGRATION` | DATABASE.SCHEMA mapping for EDW_INTEGRATION, as defined in that environment YAML. |
| `EDW_PREPROD` | DATABASE.SCHEMA mapping for EDW_PREPROD, as defined in that environment YAML. |
| `EDW_PROD` | DATABASE.SCHEMA mapping for EDW_PROD, as defined in that environment YAML. |
| `EDW_TEST` | DATABASE.SCHEMA mapping for EDW_TEST, as defined in that environment YAML. |
| `EPHEMERAL_SLOT_1` | DATABASE.SCHEMA mapping for EPHEMERAL_SLOT_1, as defined in that environment YAML. |
| `node_count` | Exported nodes assigned to this location. |

## `node_types.csv`

**Grain:** One row per custom node-type definition directory.  
**Logical rows:** 15  
**Source:** Static analysis of the [source archive](https://raw.githubusercontent.com/RahulG-works/snowkit/main/mdp-coalesce-repo-main.zip).

| Field | Meaning |
| --- | --- |
| `id` | Node-type definition ID. |
| `name` | Definition display name. |
| `capitalized` | Capitalized display label from definition.yml. |
| `short` | Short label/abbreviation from definition.yml. |
| `plural` | Plural label from definition.yml. |
| `disabled` | Disabled flag in definition.yml. |
| `template_count` | Number of associated Jinja template files. |
| `template_bytes` | Combined byte size of associated templates. |
| `path` | Node-type directory relative to the project root. |

## `packages.csv`

**Grain:** One row per Coalesce package configuration file.  
**Logical rows:** 4  
**Source:** Static analysis of the [source archive](https://raw.githubusercontent.com/RahulG-works/snowkit/main/mdp-coalesce-repo-main.zip).

| Field | Meaning |
| --- | --- |
| `file` | Source filename under packages/. |
| `name` | Local package configuration name. |
| `package_id` | Coalesce package identifier. |
| `release_id` | Pinned package release UUID. |
| `configured_node_type_count` | Number of configured node types in the package file. |
| `disabled_node_type_ids` | Semicolon-separated disabled package node-type IDs. |
| `default_storage_locations` | Default storage locations declared by the package, when present. |

## `workflows.csv`

**Grain:** One row per GitHub Actions workflow.  
**Logical rows:** 13  
**Source:** Static analysis of the [source archive](https://raw.githubusercontent.com/RahulG-works/snowkit/main/mdp-coalesce-repo-main.zip).

| Field | Meaning |
| --- | --- |
| `file` | Workflow filename under .github/workflows/. |
| `name` | Workflow display name. |
| `triggers` | Top-level GitHub event triggers detected in the YAML. |
| `jobs` | Semicolon-separated job identifiers. |
| `coa_version` | Detected COA_VERSION value, when present. |

## `external_dependencies.csv`

**Grain:** One row per distinct metadata dependency target not resolved to an exported node. Empty for this archive.  
**Logical rows:** 0  
**Source:** Static analysis of the [source archive](https://raw.githubusercontent.com/RahulG-works/snowkit/main/mdp-coalesce-repo-main.zip).

| Field | Meaning |
| --- | --- |
| `location` | Unresolved target location. |
| `name` | Unresolved target node name. |
| `consumer_count` | Number of consuming nodes. |
| `consumers` | Semicolon-separated consuming LOCATION.NODE values. |

## `quality_review.csv`

**Grain:** One row per node with at least one static review reason.  
**Logical rows:** 1726  
**Source:** Static analysis of the [source archive](https://raw.githubusercontent.com/RahulG-works/snowkit/main/mdp-coalesce-repo-main.zip).

| Field | Meaning |
| --- | --- |
| `id` | Node UUID. |
| `location` | Node location. |
| `name` | Node name. |
| `node_type` | Resolved node-type display name. |
| `materialization` | Declared materialization. |
| `reasons` | Semicolon-separated review reasons: deployment_disabled, missing_description, uses_disabled_node_type, missing_classification, missing_domain, missing_column_descriptions, missing_column_source_refs, or no_subgraph_membership. |

## `job_selector_issues.csv`

**Grain:** One row per literal job selector with no exact exported-node match.  
**Logical rows:** 13  
**Source:** Static analysis of the [source archive](https://raw.githubusercontent.com/RahulG-works/snowkit/main/mdp-coalesce-repo-main.zip).

| Field | Meaning |
| --- | --- |
| `job_id` | Job ID; joins to jobs.csv.id. |
| `job_name` | Job name. |
| `selector_kind` | include or exclude. |
| `location` | Selector location, when supplied. |
| `name` | Selector node name. |
| `selector_type` | Parsed selector type; node for the rows in this file. |
| `wildcard` | Whether the selector contains a wildcard; false for the current 13 exact-name findings. |

## `sql_text_references.csv`

**Grain:** One row per distinct reference_kind/target_location/target_name combination found by SQL-text macro scanning.  
**Logical rows:** 2155  
**Source:** Static analysis of the [source archive](https://raw.githubusercontent.com/RahulG-works/snowkit/main/mdp-coalesce-repo-main.zip).

| Field | Meaning |
| --- | --- |
| `reference_kind` | ref or ref_no_link. |
| `target_location` | First argument of the Coalesce reference macro. |
| `target_name` | Second argument of the Coalesce reference macro. |
| `status` | internal when the target location/name exists in the export; otherwise unresolved_in_export. |
| `occurrence_count` | Number of macro occurrences across scanned strings. |
| `consumer_count` | Number of distinct consuming nodes. |
| `consumers` | Semicolon-separated consuming LOCATION.NODE values. |
| `contexts` | Semicolon-separated YAML paths where the macro was found. |
| `files` | Semicolon-separated source node filenames. |

## `no_link_references.csv`

**Grain:** One row per structured noLinkRefs entry in sourceMapping.  
**Logical rows:** 254  
**Source:** Static analysis of the [source archive](https://raw.githubusercontent.com/RahulG-works/snowkit/main/mdp-coalesce-repo-main.zip).

| Field | Meaning |
| --- | --- |
| `consumer_id` | Consuming node UUID. |
| `consumer_location` | Consuming node location. |
| `consumer_node` | Consuming node name. |
| `target_location` | No-link target location. |
| `target_name` | No-link target name. |
| `file` | Source node filename. |
| `target_status` | internal when the target location/name exists in the export; otherwise not_modeled_in_export. Not an error verdict. |

## `no_link_targets.csv`

**Grain:** One row per unique structured noLinkRefs target location/name pair.  
**Logical rows:** 183  
**Source:** Static analysis of the [source archive](https://raw.githubusercontent.com/RahulG-works/snowkit/main/mdp-coalesce-repo-main.zip).

| Field | Meaning |
| --- | --- |
| `target_location` | No-link target location. |
| `target_name` | No-link target name. |
| `target_status` | internal when the target exists in the export; otherwise not_modeled_in_export. |
| `occurrence_count` | Number of structured noLinkRefs entries for the target. |
| `consumer_count` | Number of distinct consuming nodes. |
| `consumers` | Semicolon-separated consuming LOCATION.NODE values. |

## JSON outputs

| File | Meaning |
| --- | --- |
| `analysis_summary.json` | Compact machine-readable aggregate metrics, distributions, top fan-in/fan-out, unresolved-reference audits, packages, node types, workflows, and basic secret-scan results. |
| `analysis_summary.pretty.json` | Pretty-printed version of `analysis_summary.json` for human inspection. |
| `run_summary.json` | Headline run metrics and SQL-reference audit counts. |
| `validation_results.json` | Reproducibility checks, logical CSV row counts, file-hash results, and ZIP integrity output. |
| `inventory_schema.json` | Machine-readable version of this data dictionary. |

