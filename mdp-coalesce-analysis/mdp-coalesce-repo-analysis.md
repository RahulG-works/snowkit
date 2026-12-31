# MDP Coalesce Repository: Complete Static Analysis and Inventory

**Analysis date:** 1 January 2027 (Pacific/Auckland)  
**Source repository:** [RahulG-works/snowkit](https://github.com/RahulG-works/snowkit)  
**Source artifact:** [mdp-coalesce-repo-main.zip](https://raw.githubusercontent.com/RahulG-works/snowkit/main/mdp-coalesce-repo-main.zip)  
**Scope:** Read-only static analysis of the exported Coalesce project; no source files were changed.

> **Interpretation boundary.** This is an inventory of the exported files, not proof of what is deployed, compiled, scheduled, or running in Coalesce or Snowflake. Items described as absent are absent from this export only. Runtime compilation and owner review are required before changing selectors, SQL, node types, environment mappings, or deployment workflows.

## 1. Executive summary

| Area | Confirmed static result |
| --- | --- |
| Archive | 2,652 entries: 2,618 files plus 34 directories; 56,174,804 uncompressed bytes; ZIP integrity passed. |
| Project | 2,398 nodes (2,005 SQL and 393 source-input), 85,836 columns, 44 jobs, 89 subgraphs. |
| Configuration | 53 declared storage locations, 5 environments, 15 custom node-type directories, 4 Coalesce packages, 13 GitHub Actions workflows. |
| Declared lineage | All 3,389 raw metadata dependency references (3,266 unique directed edges) resolve to exported nodes. No self-references, duplicate node IDs, duplicate location/name pairs, external metadata dependencies, or cycles were found. |
| Job definitions | 13 literal selectors across seven jobs have no exact exported-node match; one job has a trailing OR. These require Coalesce selector-semantic validation. |
| Subgraphs | 98 unresolved steps across 26 subgraphs; two empty subgraphs; 417 nodes are outside every subgraph. |
| SQL text cross-check | 13 ref() targets are absent from the exported node index in 14 occurrences. Three are in preSQL and deserve priority compilation checks; ten are in DP_009 custom SQL. |
| Testing | Only 49 SQL nodes have any applied node- or column-level test. Of 753 nodes with testing enabled, 712 have no applied tests. |
| Governance | 1,040 nodes lack classification and data-domain metadata; 483 nodes lack descriptions; 23,045 columns lack descriptions. |
| Configuration risks | Three nodes use disabled node-type definitions. 260 Dynamic Table Work nodes contain dev_wh_xs; 109 Copy Into nodes and one Persistent Stage contain the example external URI placeholder. |
| CI/CD | Deployment uses COA 7.52.1 while plan, job-impact, and development-standards workflows use 7.39.0. Deployment path filters omit macros, environments, locations.yml, and data.yml. |
| Validation result | 42/42 reproducibility checks passed, including CSV logical row counts, source-file hashes, dependency resolution, and ZIP integrity. |

### Highest-priority actions

| Priority | Action | Reasoning |
| --- | --- | --- |
| P1 | Compile with the deployment COA version (7.52.1), starting with the three smartmeter preSQL references and DP_009 custom SQL. | A Coalesce plan is the decisive check for whether these names resolve at runtime; static absence alone is not a deployment failure. |
| P1 | Review the 13 unmatched job selectors and the trailing OR in Process to FIXED_ASSET. | An unmatched include can omit intended work; an unmatched exclude can leave nodes in scope. Similar valid names suggest stale or mistyped selectors. |
| P1 | Review 98 unresolved subgraph steps before relying on subgraph-based job coverage. | Subgraph names resolve, but stale member UUIDs can make the documented and executed scope differ. |
| P2 | Resolve three disabled-node-type usages and review warehouse, URI, environment-isolation, and CI version/path configuration. | These affect deployability, environment portability, cost control, and whether changes trigger deployment. |
| P2/P3 | Remediate test, classification, ownership, retention, and documentation gaps in prioritized waves. | The exported metadata shows low test application and incomplete governance, but business criticality should determine remediation order. |

No selector, SQL, or configuration change is recommended without an owner-reviewed diff. No repository files were modified during this analysis.

## 2. Scope, source identity, and method

| Attribute | Value |
| --- | --- |
| Repository | https://github.com/RahulG-works/snowkit |
| Archive URL | https://raw.githubusercontent.com/RahulG-works/snowkit/main/mdp-coalesce-repo-main.zip |
| SHA-256 | 279d4ea801b87d8b30dcc006c49277c4eb019997aea78961e92053c2a9e51797 |
| Compressed size | 8,974,296 bytes |
| Uncompressed size | 56,174,804 bytes |
| Archive entries | 2,652 = 2,618 files + 34 directory entries |
| Coalesce project ID | acb1f617-ce3c-4c59-b172-1db3052f10bf |
| Coalesce export file version | 3 |
| Default storage mapping | TRANSFORM_CORE |
| CODEOWNERS | *       @VectorLimited/BI-Admin |
| README | 25 bytes |
| Git metadata | No .git directory is present, so commits, branches, authors, history, and deployed revisions cannot be assessed. |

### Method

1. Tested the ZIP, counted actual archive entries, extracted it without modifying the source, and calculated SHA-256 for the archive and every extracted file.
2. Parsed YAML, JSON-compatible structures, CSV, and Jinja/text files with Ruby. JSON/YAML values were used for structural checks; regular expressions were used only for supplemental SQL-macro discovery.
3. Built node identity indexes on UUID and on location/name. Resolved `dependencies`, source mappings, subgraph UUID steps, job selectors, and environment location mappings against those indexes.
4. Constructed directed upstream-to-downstream edges from resolved metadata dependencies. Computed weak components, cycles, roots, leaves, isolated nodes, fan-in/fan-out, and maximum topological level.
5. Scanned SQL-bearing strings for `ref()` and `ref_no_link()` and separately inventoried structured `noLinkRefs`. These supplemental checks do not replace Coalesce's parser or compiler.
6. Reviewed tests, classifications, domains, retention, masking/row-access metadata, warehouses, external URIs, node-type disabled flags, packages, environments, and GitHub Actions.
7. Re-read every CSV with Ruby's CSV parser for logical row counts; embedded newlines in descriptions make line counts unreliable. Validation results are in `inventory/validation_results.json`.

### Evidence conventions

Evidence paths below are relative to the evidence bundle. `nodes.csv` is the main node inventory; `columns.csv` is the column-level inventory; `analysis_summary.json` contains aggregate metrics; `quality_review.csv` lists node-level review reasons. A zero count is a confirmed zero only within the named static check.

## 3. Repository and project inventory

| Top-level area | Files | Contents |
| --- | --- | --- |
| (root) | 6 | Project configuration, locations, README, .gitignore, and agent guidance |
| .github | 25 | Workflows, composite actions, scripts, CODEOWNERS, and configuration base |
| .snowflake | 1 | One proposed Cortex plan document |
| environments | 5 | Five environment mapping definitions |
| jobs | 44 | Coalesce job definitions |
| macros | 1 | One macro file containing nine macros |
| nodeTypes | 45 | 15 custom node-type directories: 15 definition.yml files and 30 templates |
| nodes | 2,398 | One YAML file per exported node |
| packages | 4 | Four Coalesce package configurations |
| subgraphs | 89 | Coalesce subgraph definitions |

| Extension | Files |
| --- | --- |
| .yml | 2,575 |
| .j2 | 30 |
| .py | 6 |
| .md | 4 |
| (none) | 3 |

Evidence: `inventory/files.csv` contains every file's relative path, top-level area, extension, byte size, and SHA-256.

### Nodes and materialization

| Operation type | Nodes | Share |
| --- | --- | --- |
| sql | 2,005 | 83.6% |
| sourceInput | 393 | 16.4% |

| Materialization | Nodes |
| --- | --- |
| table | 1,106 |
| dynamic table | 265 |
| view | 633 |
| cortex search service | 1 |
| (none/source) | 393 |

`table` here is the configured materialization setting. Three of the 1,106 use the View node type, whose create SQL only builds views: `CURATED_DEFAULT.DIM_HOUR_OF_DAY`, `ENRICHED_DEFAULT.ENRICHED_HVSPEC_CURRENT_ASSET` and `TRANSFORM_DEFAULT.STAGE_EIEP3_DETAIL_DATA_QUALITY_SUMMARY`. By object actually built, the export has 1,103 ordinary tables and 636 views.

| Location-derived layer | Nodes | Share |
| --- | --- | --- |
| Raw/source | 496 | 20.7% |
| Enriched | 806 | 33.6% |
| Transform | 614 | 25.6% |
| Curated | 238 | 9.9% |
| Data products | 226 | 9.4% |
| Legacy | 18 | 0.8% |

Layer labels above are analytical groupings of location prefixes, not a claimed Coalesce deployment-layer setting.

### Node types

| Node type | Nodes |
| --- | --- |
| Transform | 599 |
| View | 554 |
| Source Input | 393 |
| Dynamic Table Work | 265 |
| Persistent Stage | 235 |
| Dimension | 128 |
| Copy Into | 111 |
| data-security-package type 455 | 64 |
| Fact | 41 |
| Fact - Looped Load | 2 |
| external-data-package-120 type 302 | 2 |
| snowflake-cortex-300 type 499 | 1 |
| base-node-types-134 type 204 | 1 |
| Transform - Date | 1 |
| Transform - Looped Load | 1 |

| Definition ID | Name | Definition disabled | Templates | Path |
| --- | --- | --- | --- | --- |
| 76 | Copy Into | No | 2 | nodeTypes/CopyInto-76 |
| 25 | Dimension | No | 2 | nodeTypes/Dimension-25 |
| Dimension | Dimension | Yes | 2 | nodeTypes/Dimension-Dimension |
| 80 | Dynamic Table Work | No | 2 | nodeTypes/DynamicTableWork-80 |
| 26 | Fact | No | 2 | nodeTypes/Fact-26 |
| Fact | Fact | Yes | 2 | nodeTypes/Fact-Fact |
| 56 | Fact - Looped Load | No | 2 | nodeTypes/Fact-LoopedLoad-56 |
| 30 | Persistent Stage | No | 2 | nodeTypes/PersistentStage-30 |
| persistentStage | Persistent Stage | Yes | 2 | nodeTypes/PersistentStage-persistentStage |
| Stage | Stage | Yes | 2 | nodeTypes/Stage-Stage |
| 31 | Transform | No | 2 | nodeTypes/Transform-31 |
| 33 | Transform - Date | Yes | 2 | nodeTypes/Transform-Date-33 |
| 55 | Transform - Looped Load | Yes | 2 | nodeTypes/Transform-LoopedLoad-55 |
| 32 | View | No | 2 | nodeTypes/View-32 |
| View | View | Yes | 2 | nodeTypes/View-View |

Evidence: `inventory/nodes.csv`, `inventory/node_types.csv`, and `inventory/packages.csv`.

### Storage locations

| Location | Nodes |
| --- | --- |
| ENRICHED_DEFAULT | 621 |
| TRANSFORM_DEFAULT | 378 |
| RAW_SAP | 202 |
| CURATED_DEFAULT | 139 |
| ENRICHED_SIEBEL | 120 |
| RAW_DEFAULT | 115 |
| TRANSFORM_SMARTMETER | 97 |
| TRANSFORM_CUSTOMER | 92 |
| DP_002_NETWORK_ASSET | 64 |
| RAW_SIEBEL | 60 |
| CURATED_CUSTOMER | 47 |
| DP_008_CUSTOMER_EXP | 38 |
| TRANSFORM_CALLCENTRE | 36 |
| ENRICHED_SAFETY | 33 |
| CURATED_SMARTMETER | 31 |

**Declared locations with zero exported nodes (8):** BI_CORE, BI_FINANCE, BI_HR, BI_SMARTMETER, PYTHON_WRAPPER_FUNCTIONS, RAW_LOADING, RAW_LOADING_SMARTMETER, TAG.

The complete 53-location by five-environment mapping matrix is in `inventory/storage_locations.csv`; full node counts by location are in `analysis_summary.json`.

### Other project objects

| Macro | File |
| --- | --- |
| ref_raw | macros/macro-1.yml |
| ref_no_link_raw | macros/macro-1.yml |
| sap_simplename | macros/macro-1.yml |
| dt_colcict | macros/macro-1.yml |
| dt_partition_by | macros/macro-1.yml |
| dt_order_by_col | macros/macro-1.yml |
| dt_order_by_col_int | macros/macro-1.yml |
| dt_dimensionHistoryPk | macros/macro-1.yml |
| bnt_get_clause | macros/macro-1.yml |

Source-input nodes contain logical node/location metadata in this export, not physical source database/table connection details. Consequently, the 393 source inputs can be inventoried as Coalesce nodes, but their source connections and Snowflake physical objects cannot be validated from these files alone.

## 4. Dependency and lineage analysis

| Check | Result |
| --- | --- |
| Source-mapping entries | 2,141 |
| Raw metadata dependency references | 3,389 (123 repeated across multi-mapping nodes) |
| Unique directed edges | 3,266 |
| Resolved internal edges | 3,266 |
| External/unmodeled metadata dependencies | 0 |
| Location mismatches | 0 |
| Self-references | 0 |
| Duplicate node IDs / location-name pairs | 0 / 0 |
| Cycles | 0 |
| Maximum topological level | 33 |
| Weakly connected components | 132 |
| Largest weak component | 2,002 nodes |
| Root nodes without internal upstream | 524 |
| Leaf nodes without internal downstream | 362 |
| Isolated nodes | 20 total: 9 SQL and 11 source-input |

All 393 source inputs are roots; the other 131 roots are SQL nodes. Zero external metadata dependencies does not mean the project has no external sources: source-input nodes and no-link/external references represent those boundaries.

### Highest fan-out: change-impact priorities

| Node | Direct downstream nodes |
| --- | --- |
| CURATED_DEFAULT.DIM_DATE | 70 |
| CURATED_DEFAULT.DIM_ICP | 33 |
| CURATED_CUSTOMER.DIM_SERVICE_REQUEST | 22 |
| ENRICHED_SIEBEL.ENRICHED_SIEBEL_CURRENT_S_SRV_REQ | 20 |
| TRANSFORM_DEFAULT.TRANSFORM_DIM_NETWORK_ASSET_WORK_ORDER | 15 |
| TRANSFORM_DEFAULT.TRANSFORM_DIM_NETWORK_ASSET_ACTIVITY | 14 |
| TRANSFORM_DEFAULT.TRANSFORM_DIM_NETWORK_ASSET_SAP | 13 |
| ENRICHED_DEFAULT.ENRICHED_SAP_CURRENT_T001 | 12 |
| CURATED_CUSTOMER.DIM_CUSTOMER_ACCOUNT | 12 |
| CURATED_DEFAULT.DIM_NETWORK_ASSET | 12 |

### Highest fan-in: integration-complexity priorities

| Node | Direct upstream nodes |
| --- | --- |
| TRANSFORM_DEFAULT.TRANSFORM_DIM_NETWORK_ASSET_GIS_400 | 38 |
| TRANSFORM_DEFAULT.TRANSFORM_DIM_NETWORK_ASSET_GIS_010 | 36 |
| TRANSFORM_DEFAULT.TRANSFORM_FACT_FINANCIAL_COST_TRANSACTION_ACTUALS | 25 |
| TRANSFORM_DEFAULT.TRANSFORM_DIM_NETWORK_ASSET_NOTIFICATION | 24 |
| TRANSFORM_DEFAULT.TRANSFORM_FACT_FINANCIAL_COST_TRANSACTION_COMMITMENTS | 23 |
| DP_013_SUPPLY_CHAIN.FACT_MATERIAL_DOCUMENTS_FLATTENED | 19 |
| TRANSFORM_DEFAULT.TRANSFORM_FACT_FINANCIAL_COST_TRANSACTION_BUDGET_PLAN | 19 |
| TRANSFORM_DEFAULT.TRANSFORM_FACT_MATERIAL_DOCUMENTS | 19 |
| TRANSFORM_DEFAULT.TRANSFORM_FACT_NETWORK_ASSET_MAINTENANCE_03 | 17 |
| TRANSFORM_CUSTOMER.TRANSFORM_DIM_SERVICE_REQUEST_030 | 17 |

Fan-in and fan-out are direct metadata edges, not transitive impact counts. `CURATED_DEFAULT.DIM_DATE` has the largest direct fan-out (70), so changes to its keys or grain warrant broad regression testing.

### Isolated nodes

| Operation | Node | Type |
| --- | --- | --- |
| sourceInput | LEGACY_NDS.DIMOUTAGEPROPOSALBLOCK | Source Input |
| sourceInput | LEGACY_NDS.DIMOUTAGERESTORATIONSTEP | Source Input |
| sourceInput | LEGACY_NDS.DIMPLANNEDOUTAGETYPE | Source Input |
| sourceInput | LEGACY_NDS.DIMPLANNEDWORKORDER | Source Input |
| sourceInput | LEGACY_NDS.DIMTUIMASTER | Source Input |
| sourceInput | LEGACY_NDS.FACTSAIDIPLANNED_CDC | Source Input |
| sourceInput | LEGACY_NDS.FACTSAIDIUNPLANNED_CDC | Source Input |
| sourceInput | LEGACY_NDS.FACTSAIFI | Source Input |
| sourceInput | LEGACY_NDS.FACTSAIFI_CDC | Source Input |
| sourceInput | RAW_CALLCENTRE.RAW_TELNET_COMMS_EXTRACT_LOG | Source Input |
| sourceInput | RAW_SAP.STXH | Source Input |
| sql | DP_004.INTERVENTION_TRACKING | Persistent Stage |
| sql | ENRICHED_DEFAULT.ENRICHED_ELECTRICITY_NETWORK_PARAMETERS | Persistent Stage |
| sql | ENRICHED_DEFAULT.ENRICHED_SAFETY_CULTURE_CRITICAL_RISK_CONTROL_STATIC_REPORTING_LABEL | View |
| sql | RAW_DEFAULT.RAW_ADDRESS | Copy Into |
| sql | RAW_DEFAULT.RAW_CUSTOMER_SUPPLY_POINT | Copy Into |
| sql | RAW_DEFAULT.RAW_FEEDER | Copy Into |
| sql | RAW_DEFAULT.RAW_MVLV_TRANSFORMER | Copy Into |
| sql | RAW_DEFAULT.RAW_SUBSTATION | Copy Into |
| sql | TRANSFORM_DEFAULT.TRANSFORM_DIM_NETWORK_ASSET_020 | Transform |

Isolation can be legitimate for source registrations or independently loaded objects; it is a review flag, not an error. Evidence: `inventory/dependencies.csv` and `inventory/nodes.csv`.

## 5. Supplemental SQL-reference audit

This check found strings that the declared metadata dependency graph does not represent. The two populations below are intentionally not described as broken references.

| Audit measure | Result |
| --- | --- |
| All SQL-text ref()/ref_no_link() macro occurrences | 4,167 |
| Distinct macro target/kind rows | 2,155 |
| ref() targets absent from export | 13 targets / 14 occurrences |
| ref_no_link() targets absent from export | 11 |
| Structured noLinkRefs entries | 254 |
| Structured noLinkRefs unique targets | 183 |
| Structured noLinkRefs unique consumer/target pairs | 203 |
| Structured targets not modeled in export | 14 unique targets / 17 consumer-target pairs |

### ref() targets absent from the exported node index

| Context | Target | Consumer node | Occurrences | Assessment |
| --- | --- | --- | --- | --- |
| Custom SQL | DP_009.CAPITAL_PROJECT_SAP_ACCRUAL | DP_009.CAPITAL_PROJECT_ACCRUAL | 1 | May intentionally name a physical/legacy object; validate with DP_009 owner |
| Custom SQL | DP_009.CAPITAL_PROJECT_STAGING | DP_009.CAPITAL_PROJECT_STAGE_DATES | 1 | May intentionally name a physical/legacy object; validate with DP_009 owner |
| Custom SQL | DP_009.POWAPLANNER_COST | DP_009.CAPITAL_PROJECT_COST_RAW | 1 | May intentionally name a physical/legacy object; validate with DP_009 owner |
| Custom SQL | DP_009.POWAPLANNER_COST_BASE | DP_009.CAPITAL_PROJECT_COST_BASE | 1 | May intentionally name a physical/legacy object; validate with DP_009 owner |
| Custom SQL | DP_009.POWAPLANNER_COST_BASE_UNPIVOT | DP_009.CAPITAL_PROJECT_COST_RAW | 1 | May intentionally name a physical/legacy object; validate with DP_009 owner |
| Custom SQL | DP_009.POWAPLANNER_COST_SECOND_WORKING_DAY | DP_009.CAPITAL_PROJECT_COST_RAW; DP_009.CAPITAL_PROJECT_COST_SECOND_WORKING_DAY | 2 | May intentionally name a physical/legacy object; validate with DP_009 owner |
| Custom SQL | DP_009.POWAPLANNER_PROJECT_STATUS | DP_009.CAPITAL_PROJECT_STATUS | 1 | May intentionally name a physical/legacy object; validate with DP_009 owner |
| Custom SQL | DP_009.PROJECT | DP_009.CAPITAL_PROJECT | 1 | May intentionally name a physical/legacy object; validate with DP_009 owner |
| Custom SQL | DP_009.SAP_PROJECT_TRANSACTION_ACTUAL | DP_009.CAPITAL_PROJECT_ACTUAL | 1 | May intentionally name a physical/legacy object; validate with DP_009 owner |
| Custom SQL | DP_009.SAP_PROJECT_TRANSACTION_BUDGET | DP_009.CAPITAL_PROJECT_BUDGET | 1 | May intentionally name a physical/legacy object; validate with DP_009 owner |
| preSQL | TRANSFORM_SMARTMETER.STAGE_FACTHALFHOURLYESTIMATEDUSAGE | CURATED_SMARTMETER.FACTHALFHOURLYESTIMATEDUSAGE | 1 | Higher-priority compile check; no similarly named exported target |
| preSQL | TRANSFORM_SMARTMETER.STAGE_FACTHALFHOURLYTRANSFORMERSUMMARY | CURATED_SMARTMETER.FACTHALFHOURLYTRANSFORMERSUMMARY | 1 | Higher-priority compile check; no similarly named exported target |
| preSQL | TRANSFORM_SMARTMETER.STAGE_FACTHALFHOURLYUSAGE | CURATED_SMARTMETER.FACTHALFHOURLYUSAGE | 1 | Higher-priority compile check; no similarly named exported target |

The ten DP_009 targets account for 11 occurrences, including two references to `POWAPLANNER_COST_SECOND_WORKING_DAY`; the three smartmeter preSQL targets account for three occurrences. Evidence: `inventory/sql_text_references.csv`.

### Structured noLinkRefs targets not modeled in the export

| Target | Consumer node(s) |
| --- | --- |
| BI_SMARTMETER.DIMDDACONTRACT | CURATED_SMARTMETER.DIMDDACONTRACT |
| BI_SMARTMETER.DIMDDAFILE | CURATED_SMARTMETER.DIMDDAFILE |
| BI_SMARTMETER.DIMENERGYFLOWDIRECTION | CURATED_SMARTMETER.DIMENERGYFLOWDIRECTION |
| BI_SMARTMETER.DIMMETERDATAPROVIDER | TRANSFORM_SMARTMETER.STAGE_DIMMETERDATAPROVIDER_ADD_MISSING_KEYS; TRANSFORM_SMARTMETER.STAGE_DIMMETERDATAPROVIDER_FINAL |
| BI_SMARTMETER.DIMMETSERVICEELEMENT | CURATED_SMARTMETER.DIMMETSERVICEELEMENT |
| BI_SMARTMETER.DIMMETSERVICELOCATION | CURATED_SMARTMETER.DIMMETSERVICELOCATION |
| BI_SMARTMETER.DIMTRANSFORMER | CURATED_SMARTMETER.DIMTRANSFORMER |
| ENRICHED_DEFAULT.ENRICHED_SAFETY_CULTURE_GET_A_TEMPLATE | ENRICHED_DEFAULT.ENRICHED_SAFETY_CULTURE_TEMPLATE |
| ENRICHED_DEFAULT.ENRICHED_SAFETY_CULTURE_GET_TEMPLATE_DEFINITION | ENRICHED_DEFAULT.ENRICHED_SAFETY_CULTURE_TEMPLATE_DEFINITION |
| ENRICHED_DEFAULT.SAFETY_CULTURE_SEARCH_MODIFIED_TEMPLATES | ENRICHED_DEFAULT.ENRICHED_SAFETY_CULTURE_MODIFIED_TEMPLATES |
| ENRICHED_SAFETY.ENRICHED_CONTRACTOR_HOURS_ESTIMATE | ENRICHED_SAFETY.ENRICHED_CDC_CONTRACTOR_HOURS_ESTIMATE |
| RAW_DEFAULT.REGULATORY_DOCS | ENRICHED_DEFAULT.ENRICHED_REGULATORY_DOCS_TEXT; RAW_DEFAULT.RAW_REGULATORY_DOCS_TEXT |
| TRANSFORM_DEFAULT.FUNCTION_VECTOR_OFFICE_OPEN_DAYS | TRANSFORM_CUSTOMER.TRANSFORM_FACT_SERVICE_REQUEST |
| TRANSFORM_SAFETY.FUNCTION_PARSE_CSV | TRANSFORM_SAFETY.TRANSFORM_DIM_QUESTION; TRANSFORM_SAFETY.TRANSFORM_QUALTRICS_PARSED |

`noLinkRefs` are excluded from lineage by design and may intentionally reference stages, functions, external objects, or legacy objects. For example, the target names include functions and BI/RAW objects. Do not convert these to lineage edges without confirming Coalesce semantics. Evidence: `inventory/no_link_references.csv` and `inventory/no_link_targets.csv`.

## 6. Jobs and subgraphs

| Check | Result |
| --- | --- |
| Jobs | 44 |
| Jobs referencing subgraphs | 15 |
| Jobs with exclusion selectors | 16 |
| Jobs with wildcards in include selectors | 2 |
| Missing subgraph-name references | 0 |
| Unbalanced selector braces | 0 |
| Unmatched literal selectors | 13 across seven jobs |
| Trailing boolean operator | Process to FIXED_ASSET |

### Unmatched literal job selectors

| Job ID | Job | Include/exclude | Absent target |
| --- | --- | --- | --- |
| 40 | Process Conan | include | TRANSFORM_CALLCENTRE.TRANSFORM_LATEST_RECORD_PER_ICP |
| 69 | Process DIM_TRANSFORMER | include | TRANSFORM_DEFAULT.TRANSFORM_DIM_TRANSFORMER_1 |
| 69 | Process DIM_TRANSFORMER | include | TRANSFORM_DEFAULT.TRANSFORM_DIM_TRANSFORMER_2 |
| 33 | Process Network Asset Management and Maintenance | exclude | ENRICHED_DEFAULT.ENRICHED_CDC_STANDARDS |
| 33 | Process Network Asset Management and Maintenance | exclude | ENRICHED_DEFAULT.ENRICHED_CURRENT_STANDARDS |
| 84 | Process Network Section Model | include | TRANSFORM_DEFAULT.TRANSFORM_ELECTRICITY_NETWORK_SECTION_PATH_03 |
| 84 | Process Network Section Model | include | TRANSFORM_DEFAULT.TRANSFORM_FACT_ELECTRICITY_NETWORK_SECTION_165 |
| 84 | Process Network Section Model | include | TRANSFORM_DEFAULT.TRANSFORM_FACT_ELECTRICITY_NETWORK_SECTION_225 |
| 84 | Process Network Section Model | include | TRANSFORM_DEFAULT.TRANSFORM_FACT_ELECTRICITY_NETWORK_SECTION_325 |
| 82 | Process Safety Culture | include | DP_010.SAFETY_CULTURE_DATA_FEED_FOR_INSPECTION_ITEMS_CRITICAL_RISK_QUESTIONS |
| 26 | Process VTS Extracts | include | BI_SMARTMETER.FACT_LOOSE_NEUTRAL_DETECTION |
| 26 | Process VTS Extracts | exclude | BI_CORE.DIM_DATE |
| 20 | Process to DIM_DATE | include | BI_CORE.DIM_DATE |

Ten are include selectors across six jobs and three are exclude selectors across two jobs. `BI_CORE` and `BI_SMARTMETER` have zero exported nodes. Several near-name candidates exist, including singular `ENRICHED_*_STANDARD`, `TRANSFORM_ELECTRICITY_NETWORK_SECTION_PATH_030`, `CURATED_SMARTMETER.FACT_LOOSE_NEUTRAL_DETECTION`, and `CURATED_DEFAULT.DIM_DATE`. These are owner-review candidates, not automatic replacements.

`Process to FIXED_ASSET` includes a terminal `OR`. Separately, `Process HSE Worked Hours` (ID 90) uses comma-separated `{ location: "...", name: "..." }` syntax on seven of its eight exclude clauses and duplicates `CURATED_SAFETY.DIM_RESPONSE_DATE` (all referenced nodes exist in the export). The analyzer found balanced braces overall; a Coalesce parse is still required to determine the runtime effect. Evidence: `inventory/jobs.csv` and `inventory/job_selector_issues.csv`.

**Coverage warning.** Literal/wildcard expansion matches 982 unique node IDs. This is not runtime scheduled coverage because Coalesce `+` operators and full selector semantics were not emulated. It is therefore invalid to call the remaining 1,416 nodes unscheduled.

### Subgraph integrity and coverage

| Check | Result |
| --- | --- |
| Total / unique step entries | 3,108 / 3,108 |
| Resolved memberships | 3,010 |
| Unique nodes covered | 1,981 |
| Nodes outside every subgraph | 417: 273 SQL and 144 source-input |
| Unresolved steps | 98: 97 UUIDs absent from the node export plus one literal 'empty' |
| Subgraphs with unresolved steps | 26 |
| Nodes in multiple subgraphs | 700 |
| Empty subgraphs | DAA-2765-ADMS-OMS-Current-state; daa-2533-enriched-oms-outage-table |

The two empty subgraphs are not referenced by a job. The largest uncovered concentrations are 212 nodes in `ENRICHED_DEFAULT` and 142 in `RAW_SAP`.

| Subgraph (highest unresolved counts) | Resolved nodes | Unresolved steps |
| --- | --- | --- |
| ADMS - Raw To Enhanced | 1 | 15 |
| DoneSafe | 61 | 12 |
| daa-1679-pi-to-mdp-feeder-load | 31 | 12 |
| daa-1679-pi-to-mdp-zonesub-load | 24 | 12 |
| zzzz Dev: MS-300 | 11 | 6 |
| SIEBEL | 251 | 5 |
| zzzz Dev: DSS-75 | 3 | 5 |
| NPC-2030-CAPITALDELIVERY | 87 | 4 |

Other notable unresolved counts include 12 each in `daa-1679-pi-to-mdp-zonesub-load` and `daa-1679-pi-to-mdp-feeder-load`. Evidence: `inventory/subgraphs.csv`.

## 7. Data governance, testing, and quality

| Measure | Count | Breakdown / interpretation |
| --- | --- | --- |
| Missing node description | 483 | 125 SQL; 358 source-input |
| Missing column description | 23,045 columns | Affects 820 nodes: 441 SQL and 379 source-input |
| Columns without source references | 20,215 columns | Incomplete coverage on 618 nodes: 225 SQL and all 393 source-input |
| Columns with transforms | 23,847 | Non-whitespace transforms only (excludes one newline-only entry); transform correctness was not tested |
| Business-key / surrogate-key columns | 687 / 141 | Declared key metadata |
| Missing classification | 1,040 nodes | 647 SQL; all 393 source-input |
| Missing data domain | 1,040 nodes | 647 SQL; all 393 source-input |
| No subgraph membership | 417 | Organizational/documentation gap; not necessarily an execution gap |
| Uses disabled node type | 3 | Three nodes; details below |

### Classification values

| Classification | Nodes |
| --- | --- |
| Internal Use Only | 1,043 |
| (missing) | 1,040 |
| Confidential | 266 |
| Confidential - Personal Information | 49 |

Of the 1,043 `Internal Use Only` nodes, 104 store literal embedded quotes (`"Internal Use Only"`) in raw YAML and were normalized here.

### Data domains

| Domain | Nodes |
| --- | --- |
| (missing) | 1,040 |
| Electricity | 969 |
| Customer | 240 |
| Legal & Assurance | 79 |
| Finance | 28 |
| Electricity - Build | 13 |
| Gas | 8 |
| Digital | 6 |
| Electricity - Operate and Maintain | 5 |
| Policy Insights Regulations & Sustainability | 5 |
| Electricity - Data | 3 |
| People & Communications | 2 |

### Test application

| Measure | Count | Interpretation |
| --- | --- | --- |
| Tests enabled | 753 SQL nodes | 37.6% of SQL nodes |
| Any applied node or column test | 49 SQL nodes | 2.4% of SQL nodes |
| Node-level tests | 33 nodes / 59 definitions | Declared tests |
| Column-level tests | 18 nodes / 23 active tested columns (28 active assertions) | Active (true) tests only; 741 additional columns carry false-only flags |
| Testing enabled but no applied tests | 712 SQL nodes | 94.6% of test-enabled nodes |

The 49 unique nodes are 33 with node-level tests plus 18 with active column-level tests, less two nodes in both groups. Across those 18 nodes, 764 columns contain a non-empty `appliedColumnTests` hash, but 741 contain only `false` flags (`hasNull: false` or `isDistinct: false`); only 23 columns have enabled (`true`) tests (14 `hasNull: true` and 14 `isDistinct: true`). Test presence is not evidence that tests passed or run in deployment.

### Security and retention metadata

| Measure | Count | Note |
| --- | --- | --- |
| Nodes with columnTaggingTabular structure | 344 | Structure alone does not prove a policy is applied |
| Column-tag item entries | 427 | Includes entries without a resolved column reference |
| Nodes with actual masking-policy tags | 40 | 123 policy-tag items |
| Tagged-column references | 106 | Only 10 include a column name; the remainder use column/step counters |
| Masking enabled | 16 | Static flag |
| Row-access policy enforcement | 64 | Static flag |
| Retention policy present | 822 | Static policy labels |

| Masking policy tag | Items |
| --- | --- |
| DATA_MASKING_POLICY=Customer | 82 |
| DATA_MASKING_POLICY=ONT | 22 |
| DATA_MASKING_POLICY=Standard | 19 |

### Retention review

| Policy pattern | Nodes | Assessment |
| --- | --- | --- |
| Duration of at least 100 years | 283 | Includes finite and indefinite labels |
| Duration of at least 999 years | 185 | Includes 999, 9999, and 6666-year labels |
| Indefinitely | 60 | All five policies containing 'Indefinitely' |
| Zero duration | 5 | All are 'Retain 0 Indefinitely' |
| Remove 9999 Years | 3 | Review possible placeholder/normalization issue |
| Remove 6666 Years | 1 | Review possible placeholder/normalization issue |
| Retain 666 Years | 2 | Review possible placeholder/normalization issue |

The full distribution is in `analysis_summary.json`; these values require business/policy validation rather than automatic normalization.

### Configuration and data-type review flags

| Configuration | Count | Distribution | Assessment |
| --- | --- | --- | --- |
| dev_wh_xs | 342 nodes | 260 Dynamic Table Work; 50 Persistent Stage; 32 View | Prioritize the 260 dynamic tables for environment/cost review; other node types may contain vestigial settings. |
| EGF_BI_DEV_DW | 16 View nodes | All 16 in ENRICHED_SIEBEL | Verify whether this is vestigial view configuration or an intentional environment reference. |
| {targetDynamicTableWarehouse} | 5 Dynamic Table Work nodes | Single-brace parameter | Check syntax/consistency in Coalesce. |
| {{ parameters.targetDynamicTableWarehouse }} | 6 View nodes | Parameter expression | Verify intended parameter resolution. |
| {{ parameters.searchServiceWarehouse }} | 1 Cortex node | Parameter expression | Verify intended parameter resolution. |
| Example external URI placeholder | 110 nodes | 109 Copy Into; one Persistent Stage | Check stage/load configuration before calling these broken. |
| Blank external URI | 2 Copy Into nodes | Two nodes | Confirm whether another stage mechanism supplies the source. |
| Copy Into formats | 111 nodes | 106 CSV; four XML; one JSON | Inventory only; format correctness was not tested. |

| Data-type pattern | Count | Evidence / assessment |
| --- | --- | --- |
| Blank data type | 70 columns | ENRICHED_DEFAULT.ENRICHED_SAP_CDC_COSS (33); ENRICHED_DEFAULT.ENRICHED_SAP_CDC_KSSK (3); ENRICHED_DEFAULT.ENRICHED_SAP_CURRENT_COSS (33); TRANSFORM_DEFAULT.STAGE_EIEP3_DETAIL_DATA_QUALITY_SUMMARY (1) |
| VARHCAR(5000) | One column | ENRICHED_DEFAULT.ENRICHED_POWAPLANNER_CURRENT_MSDYN_PROJECTTASKS.TRAVERSED_PATH; apparent typo requiring correction review |
| TIMESTAMPNTZ | 49 columns | Validate accepted alias/compilation rather than assuming failure |
| DATETIME | 39 columns | Validate accepted alias/compilation rather than assuming failure |

Evidence for this section: `inventory/nodes.csv`, `inventory/columns.csv`, and `inventory/quality_review.csv`. The local secret-pattern scan found no private-key blocks, AWS access-key patterns, or obvious hard-coded password/token assignments; it was not a dedicated secret scanner and is not a guarantee that no secrets exist.

## 8. Disabled node types and packages

| Node | SQL type | Disabled node type |
| --- | --- | --- |
| RAW_DEFAULT.RAW_REGULATORY_DOCS_TEXT | base-node-types-134:::204 | base-node-types-134 type 204 |
| TRANSFORM_DEFAULT.TRANSFORM_DIM_DATE_01 | 33 | Transform - Date |
| TRANSFORM_SMARTMETER.TRANSFORM_FACT_HALF_HOURLY_TRANSFORMER_SUMMARY_021 | 55 | Transform - Looped Load |

The base package explicitly disables types 173, 188, 194, 204, 205, and 248; type 204 is used by `RAW_DEFAULT.RAW_REGULATORY_DOCS_TEXT`. The local Transform - Date (33) and Transform - Looped Load (55) definitions are also marked disabled. Used package types `data-security-package:::455`, `external-data-package-120:::302`, and `cortex:::499` are not in their packages' disabled lists.

| Package | Release ID | Configured types | Disabled type IDs |
| --- | --- | --- | --- |
| @coalesce/snowflake/base-node-types | 0212bdf5-3463-41f2-b552-de7f44cf0ff5 | 6 | 173;188;194;204;205;248 |
| @coalesce/snowflake/data-security-package | 49964728-ac8a-4c74-bd9f-b58c90794d21 | 2 | None listed |
| @coalesce/external-data-package | c26af3cf-6c35-4e12-9936-dc215fd469bb | 10 | 298;299;303;323;324;327;346;347;372 |
| @coalesce/snowflake/cortex | 11b0cdb6-3f15-4af2-9f4b-13a90d6093cf | 7 | 261;262;271;279;337;429 |

## 9. Environments and isolation

| Environment | ID | Mappings | Target databases | Declared-location coverage |
| --- | --- | --- | --- | --- |
| EDW_INTEGRATION | 193 | 53 | EDW_INTEGRATION_BI; EDW_INTEGRATION_CURATED; EDW_INTEGRATION_DATA_PRODUCTS; EDW_INTEGRATION_PLATFORM; EDW_INTEGRATION_RAW; EDW_INTEGRATION_TRANSFORM; EDW_TEST_RAW | Complete |
| EDW_PREPROD | 105 | 53 | EDW_PREPROD_BI; EDW_PREPROD_CURATED; EDW_PREPROD_DATA_PRODUCTS; EDW_PREPROD_PLATFORM; EDW_PREPROD_RAW; EDW_PREPROD_TRANSFORM | Complete |
| EDW_PROD | 106 | 53 | EDW_PROD_BI; EDW_PROD_CURATED; EDW_PROD_DATA_PRODUCTS; EDW_PROD_PLATFORM; EDW_PROD_RAW; EDW_PROD_TRANSFORM | Complete |
| EDW_TEST | 104 | 53 | EDW_TEST_BI; EDW_TEST_CURATED; EDW_TEST_DATA_PRODUCTS; EDW_TEST_PLATFORM; EDW_TEST_RAW; EDW_TEST_TRANSFORM; RAW_TEST | Complete |
| EPHEMERAL_SLOT_1 | 309 | 53 | EPHEMERAL_SLOT_1_EDW_INTEGRATION_BI; EPHEMERAL_SLOT_1_EDW_INTEGRATION_CURATED; EPHEMERAL_SLOT_1_EDW_INTEGRATION_DATA_PRODUCTS; EPHEMERAL_SLOT_1_EDW_INTEGRATION_PLATFORM; EPHEMERAL_SLOT_1_EDW_INTEGRATION_RAW; EPHEMERAL_SLOT_1_EDW_INTEGRATION_TRANSFORM; EPHEMERAL_SLOT_1_EDW_TEST_RAW | Complete |

Every environment maps all 53 declared locations with no missing or undeclared mappings. This confirms mapping completeness, not isolation or correctness.

### Cross-environment mappings to verify

| Environment | Location(s) | Mapped target |
| --- | --- | --- |
| EDW_INTEGRATION | RAW_GIS, RAW_HVSPEC, RAW_POWAPLANNER, RAW_QUALTRICS, RAW_SAFETY, RAW_SAP, RAW_SIEBEL | EDW_TEST_RAW |
| EPHEMERAL_SLOT_1 | RAW_GIS, RAW_HVSPEC, RAW_POWAPLANNER, RAW_QUALTRICS, RAW_SAFETY, RAW_SAP, RAW_SIEBEL | EPHEMERAL_SLOT_1_EDW_TEST_RAW |
| EDW_TEST | RAW_ADMS | RAW_TEST.RAW_ADMS |
| EDW_TEST | RAW_SIEBEL | RAW_TEST.RAW_SIEBEL_UAT_20261019 |

Seven integration raw locations point to test raw, and the ephemeral slot similarly references its test-raw database. `EDW_TEST.RAW_SIEBEL` also includes a date-suffixed schema. These may be intentional shared-raw-source designs, but they weaken straightforward environment isolation and deserve explicit owner confirmation.

## 10. GitHub Actions and deployment

| Workflow file | Name | Triggers | COA version |
| --- | --- | --- | --- |
| SQL-Linting.yml | CI SQL Lint | pull_request | — |
| cancel-ci-on-closed-pr.yml | Cancel Workflows For Closed PRs | pull_request | — |
| coalesce-job-impact.yml | CI Job Impact Analysis | pull_request | 7.39.0 |
| deploy-coalesce.yml | Deploy Coalesce | pull_request | 7.52.1 |
| development-standards.yml | CI Development Standards | pull_request | 7.39.0 |
| nodetype-change-report.yml | Report on nodeType or Package changes as these require special review/approval | pull_request; workflow_dispatch | — |
| non-prod-informatica-s3-sync.yml | Non-Prod Informatica S3 Sync | workflow_dispatch; push | — |
| plan-deploymemt.yml | CI Deployment Plan | pull_request | 7.39.0 |
| process-deployment-steps.yml | Process Deployment Steps | workflow_call | — |
| prod-informatica-s3-sync.yml | Prod Informatica S3 Sync | workflow_dispatch; push | — |
| run-coa-refresh.yml | Run COA Refresh | workflow_dispatch | 7.52.1 |
| sync-branches.yml | Branch Sync Test | push | — |
| validate-coa-refresh.yml | Validate COA Refresh Command | pull_request_target; issue_comment | — |

No cron schedules were found in `.github`, so no UTC-to-New Zealand schedule conversion is required.

### Deployment behavior

| Aspect | Static finding |
| --- | --- |
| Branch/tag mapping | main or v* tags → prod; preprod → preprod; test → test; other refs → integration |
| Deployment trigger | Closed pull request targeting integration, test, preprod, or main; the resolve job additionally requires merged == true |
| Included paths | jobs/**, nodes/**, nodeTypes/**, packages/**, subgraphs/** |
| Omitted paths | macros/**, environments/**, locations.yml, data.yml |
| Potential consequence | Macro-, environment-, location-, or project-config-only changes may not trigger deployment |
| Version skew | Deploy/refresh COA 7.52.1 versus plan/job-impact/development-standards COA 7.39.0 |
| Change-history evidence | Deploy workflow comments include versions through 2026; comments are evidence of workflow intent, not successful runtime deployment |

Aligning plan and deploy CLI versions, or documenting why the skew is safe, would make pre-merge plans more representative of deployment. Adding omitted configuration paths requires care to avoid unintended deployments and should be reviewed with the workflow owners.

`.snowflake/cortex/plans/service-request-transform-standards.plan.md` is a proposed service-request refactor plan, not evidence that the refactor was implemented.

## 11. Prioritized remediation and validation plan

### Phase 0: preserve and establish a runtime baseline

1. Preserve the source ZIP and its SHA-256 (`279d4ea801b87d8b30dcc006c49277c4eb019997aea78961e92053c2a9e51797`). Do not treat the extracted directory as a Git working tree.
2. In a secure, authorized non-production checkout, configure the same `COALESCE_CONFIG` used by CI and run a plan with COA 7.52.1. Do not run `coa deploy` as part of this review.
3. Capture the plan/compile output by environment and map every failure to an inventory row before editing. This establishes which static flags are real runtime failures.

```bash
# Reproduce the local static inventory and validation
cd mdp-coalesce-analysis
unzip -t ./mdp-coalesce-repo-main.zip
ruby ./analyze.rb
ruby ./check_selectors.rb
ruby ./validate_inventory.rb

# Read-only Coalesce plan; requires the CI-equivalent CLI and authorized config
cd mdp-coalesce-analysis/extracted/mdp-coalesce-repo-main
npx coa plan --config COALESCE_CONFIG --enableCache --out /tmp/mdp-coa-plan-7.52.1 --debug
```

The bundle also contains `reproduce.sh`, which resolves paths relative to its own location.

### Phase 1: correctness and deployment gates

| Step | Action | Reason | Exit criterion |
| --- | --- | --- | --- |
| 1 | Compile the three smartmeter preSQL consumers first. | CURATED_SMARTMETER.FACTHALFHOURLYUSAGE, FACTHALFHOURLYESTIMATEDUSAGE, and FACTHALFHOURLYTRANSFORMERSUMMARY each reference an absent TRANSFORM_SMARTMETER stage. | A successful plan and inspected preSQL order; otherwise an owner-approved SQL correction. |
| 2 | Review DP_009 custom SQL and its ten absent targets. | These references bypass the exported dependency metadata; compilation or physical-object checks will distinguish intentional physical names from stale SQL. | Successful plan plus object/owner confirmation; do not blindly replace names with similarly named nodes. |
| 3 | Review all 13 unmatched job selectors and the terminal OR. | Include/exclude scope may differ from intent; seven jobs are affected. | Re-run selector audit; zero unexplained exact-selector misses and valid Coalesce parse. |
| 4 | Repair/validate 98 subgraph member steps and two empty subgraphs. | Subgraph names resolve, but membership can silently omit intended nodes. | All member UUIDs resolve or each exception is documented; empty subgraphs are populated or removed through review. |
| 5 | Review three disabled-node-type usages. | Disabled definitions can make behavior version- or upgrade-sensitive even if current deployment works. | Each node is migrated through an approved change or has documented support for its current type. |

### Phase 2: environment, runtime, and CI/CD reliability

| Action | Scope | Reason and validation |
| --- | --- | --- |
| Parameterize and validate warehouses | Review 260 dynamic tables using dev_wh_xs, 16 ENRICHED_SIEBEL views using EGF_BI_DEV_DW, and parameter-style variants. | Prevents environment-specific compute and inconsistent deployment behavior; validate cost/performance impact before changing. |
| Validate external locations | Review 110 example URI values and two blank Copy Into URIs against stage/storage-integration configuration. | Distinguishes placeholders from unused/vestigial settings and actual load failures. |
| Confirm environment isolation | Review seven integration raw mappings to test raw, ephemeral shared-raw mappings, and EDW_TEST RAW_ADMS/RAW_SIEBEL exceptions. | Shared sources may be intentional, but write/read isolation and refresh safety must be explicit. |
| Align or justify COA versions | Compare 7.39.0 plan/job-impact/development-standards behavior with 7.52.1 deployment behavior. | Reduces the risk that pre-merge checks and deployment interpret the project differently. |
| Review deployment path filters | Assess macros, environments, locations.yml, and data.yml omissions with workflow owners. | Prevents configuration-only changes from silently missing deployment; avoid broad triggers without testing deployment intent. |
| Correct obvious metadata defects | Review VARHCAR(5000), 70 blank data types, and extreme retention values. | Small metadata defects can cause compile failures or governance misinterpretation; aliases require validation, not blanket replacement. |

### Phase 3: tests, governance, and maintainability

| Workstream | Recommended action | Reasoning / sequencing |
| --- | --- | --- |
| Testing | Prioritize high-fan-out/fan-in nodes and the 712 test-enabled nodes with no tests. | Start with DIM_DATE, DIM_ICP, DIM_SERVICE_REQUEST, and complex network-asset/financial nodes; require node/column tests in change policy. |
| Classification and domains | Remediate 1,040 nodes missing each field, starting with Confidential/Personal Information candidates and internet-facing/regulatory data. | Improves masking, retention, access review, and ownership; do not infer sensitivity solely from column names. |
| Descriptions and lineage documentation | Remediate 483 node descriptions and 23,045 column descriptions; add 417 uncovered nodes to appropriate subgraphs where useful. | Improves impact analysis and handover; subgraph membership should reflect ownership rather than inflate coverage. |
| Security metadata | Reconcile 40 nodes with masking tags, 16 masking-enabled flags, and 64 row-access flags against deployed Snowflake policies. | Exported structures show intent but do not prove effective enforcement. |
| Retention | Review 185 values at least 999 years, 60 indefinite labels, and five zero-duration labels with data owners. | Prevents accidental permanent retention or unintended deletion. |
| Repository documentation | Replace the 25-byte README with architecture, ownership, local validation, environment, and deployment instructions. | The current export contains substantial custom behavior but almost no entry-point documentation. |

### Ready-to-run Snowflake existence checks

These read-only PROD examples check the unresolved names as tables/views. Replace the database/schema with the environment under review. They do not validate functions, stages, procedures, permissions, or SQL semantics; use the Coalesce plan for those checks.

```sql
-- DP_009 custom-SQL targets: EDW_PROD_DATA_PRODUCTS.DP_009_CAPITAL_PROJECT
SELECT e.object_name, t.table_catalog, t.table_schema, t.table_type
FROM (
  SELECT * FROM VALUES
    ('PROJECT'),
    ('CAPITAL_PROJECT_SAP_ACCRUAL'),
    ('SAP_PROJECT_TRANSACTION_ACTUAL'),
    ('SAP_PROJECT_TRANSACTION_BUDGET'),
    ('POWAPLANNER_COST_BASE'),
    ('POWAPLANNER_COST'),
    ('POWAPLANNER_COST_BASE_UNPIVOT'),
    ('POWAPLANNER_COST_SECOND_WORKING_DAY'),
    ('CAPITAL_PROJECT_STAGING'),
    ('POWAPLANNER_PROJECT_STATUS')
) AS e(object_name)
LEFT JOIN EDW_PROD_DATA_PRODUCTS.INFORMATION_SCHEMA.TABLES t
  ON t.table_schema = 'DP_009_CAPITAL_PROJECT'
 AND t.table_name = e.object_name
ORDER BY e.object_name;

-- Smartmeter preSQL targets: EDW_PROD_TRANSFORM.SMARTMETER
SELECT e.object_name, t.table_catalog, t.table_schema, t.table_type
FROM (
  SELECT * FROM VALUES
    ('STAGE_FACTHALFHOURLYUSAGE'),
    ('STAGE_FACTHALFHOURLYESTIMATEDUSAGE'),
    ('STAGE_FACTHALFHOURLYTRANSFORMERSUMMARY')
) AS e(object_name)
LEFT JOIN EDW_PROD_TRANSFORM.INFORMATION_SCHEMA.TABLES t
  ON t.table_schema = 'SMARTMETER'
 AND t.table_name = e.object_name
ORDER BY e.object_name;
```

For `BI_CORE.DIM_DATE`, the PROD mapping is `EDW_PROD_BI.CORE`; for `BI_SMARTMETER.FACT_LOOSE_NEUTRAL_DETECTION`, it is `EDW_PROD_BI.OUTDATED_SMARTMETER`. These physical checks supplement, but do not replace, Coalesce selector validation.

## 12. Limitations and unverified areas

- No Coalesce API, compiler, deployment plan, job execution, scheduler, or run history was available. Static absence is not proof of runtime failure.
- No Snowflake account metadata, query history, row counts, performance data, cost data, grants, or effective masking/row-access policies were queried.
- No .git metadata is present. Commit history, branch divergence, authorship, deployment revisions, and whether the archive matches a particular commit cannot be established.
- The SQL audit is a regular-expression discovery pass, not a full Jinja renderer or SQL parser. Dynamic SQL, macro expansion, quoting, and Coalesce-specific selector semantics may resolve differently.
- Job expansion is a lower-fidelity estimate only. Coalesce `+` operators and complete selector semantics were not emulated; 982 literal matches must not be interpreted as scheduled coverage.
- Structured noLinkRefs and ref_no_link() are intentionally outside normal lineage. Their targets may be functions, stages, external objects, or physical legacy names.
- Source-input files do not expose physical source connection details, so source connectivity and completeness cannot be audited.
- Data-quality findings concern metadata completeness, not correctness of transformations, business keys, tests, or data values.
- The secret scan used basic local patterns only. It was not a dedicated secret scanner and does not prove the absence of credentials or sensitive data.
- Large retention values and data-type variants are review flags. Some type names can be valid aliases; Coalesce/Snowflake compilation is required.

## 13. Inventory guide and data dictionary

| Artifact | Grain | Logical rows | Contents |
| --- | --- | --- | --- |
| files.csv | One row per extracted file | 2,618 | Path, area, extension, bytes, SHA-256 |
| nodes.csv | One row per Coalesce node | 2,398 | Identity, type, materialization, behavior, tests, governance, runtime config, lineage, subgraph and estimated job coverage |
| columns.csv | One row per node column | 85,836 | Ordinal, name, type, description, nullability, keys, tests, source references, transform presence |
| dependencies.csv | One row per unique declared metadata dependency edge | 3,266 | Downstream node, upstream reference, resolution status |
| jobs.csv | One row per job | 44 | Selectors, subgraph references, basic syntax flags, literal-match estimate |
| subgraphs.csv | One row per subgraph | 89 | Step counts, resolved nodes, unresolved UUIDs |
| environments.csv | One row per environment | 5 | ID, mapping completeness, target databases |
| storage_locations.csv | One row per declared location | 53 | Five environment mappings and exported node count |
| node_types.csv | One row per custom node-type directory | 15 | Definition ID/name, disabled flag, template count/path |
| packages.csv | One row per Coalesce package | 4 | Package/release IDs, configured and disabled types |
| workflows.csv | One row per GitHub Actions workflow | 13 | Name, triggers, jobs, COA version |
| external_dependencies.csv | One row per unresolved metadata dependency | 0 | Empty: all declared metadata dependencies resolved internally |
| quality_review.csv | One row per node with at least one review reason | 1,726 | Node identity and semicolon-separated reasons |
| job_selector_issues.csv | One row per unmatched literal job selector | 13 | Job, include/exclude kind, location/name, selector type |
| sql_text_references.csv | One row per distinct macro target/kind | 2,155 | Status, occurrence/consumer counts, contexts, source files |
| no_link_references.csv | One row per structured noLinkRefs entry | 254 | Consumer, target, source file, whether target is modeled in export |
| no_link_targets.csv | One row per unique structured noLinkRefs target | 183 | Status, occurrence/consumer counts and consumers |

Additional machine-readable outputs: `analysis_summary.json` (all aggregate metrics), `analysis_summary.pretty.json` (same readable summary), `run_summary.json` (run-level headline metrics), and `validation_results.json` (42 checks, all passing).

### Common fields and caveats

- **location/name:** Coalesce logical location and node name. This pair is unique for all 2,398 exported nodes and is the stable static join key used here.
- **status = internal:** The referenced location/name exists in the export. It does not prove the physical object exists or is deployable.
- **status = unresolved_in_export / not_modeled_in_export:** No exact exported location/name match. This is a validation queue, not an error verdict.
- **estimated_job_count / estimated_jobs:** Literal-selector estimate only, not Coalesce runtime scheduling.
- **topological_level:** Longest upstream path length from a root in the static metadata graph; meaningful only because no cycles were found.
- **quality reasons:** Semicolon-separated review categories, not severity scores. Use `node_type`, fan-in/out, classification, and owner knowledge to prioritize.
- **CSV quoting:** Descriptions can contain newlines. Always use a CSV parser, not `wc -l`, to count records.
- **Blank values:** Blank means absent/not applicable in the export; it does not distinguish why Coalesce omitted a value.

The companion `inventory/data_dictionary.md` lists every field in each CSV with its artifact-specific meaning.

## 14. Conclusion

The export is structurally substantial and its declared metadata lineage is internally coherent: 2,398 nodes, 85,836 columns, 3,266 unique resolved dependency edges (from 3,389 raw metadata references), no cycles, and complete environment location coverage. The principal risks are not duplicate IDs or broken declared edges. They are the gaps between declared metadata and actual execution scope: unmatched job selectors, stale subgraph steps, SQL-text references outside the metadata graph, disabled node types, environment-specific configuration, and CI path/version differences.

The largest maintainability exposure is test and governance coverage: only 49 SQL nodes have applied tests, 712 test-enabled nodes have none, and 1,040 nodes lack classification/domain metadata. These should be remediated after runtime validation of the P1 items, using business criticality and lineage fan-out to sequence the work.

---
Generated from the source archive identified above. No source repository files were modified. All counts are static inventory results; runtime statements are explicitly marked as requiring Coalesce or Snowflake validation.
