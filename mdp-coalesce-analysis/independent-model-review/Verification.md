# MDP Coalesce model and lineage | Independent verification

**Verdict: the node graph reconciles; the logical model needs corrections.** The original 19 checks establish internal consistency, not the correctness of every join. Seven published mappings conflict with explicit SQL. Use the dependency graph for impact analysis, but review the mappings before generating joins or relationship tests.

Snapshot: [original Snowkit export](https://github.com/RahulG-works/snowkit/blob/main/mdp-coalesce-repo-main.zip), SHA-256 `279d4ea801b87d8b30dcc006c49277c4eb019997aea78961e92053c2a9e51797`. Paths below are relative to the extracted project. This review does not change the original outputs.

## Corrections supported by SQL

| Affected column(s) | Published target | SQL target | Evidence under nodes/ |
|---|---|---|---|
| CURATED_CUSTOMER.FACT_CUSTOMER_ACTIVITY.DIM_ICP_KEY | DIM_DATE | CURATED_DEFAULT.DIM_ICP.DIM_ICP_KEY | TRANSFORM_CUSTOMER-TRANSFORM_FACT_CUSTOMER_ACTIVITY.yml:186,569 |
| CURATED_CUSTOMER.FACT_SERVICE_REQUEST.DIM_ICP_KEY | DIM_DATE | CURATED_DEFAULT.DIM_ICP.DIM_ICP_KEY | TRANSFORM_CUSTOMER-TRANSFORM_FACT_SERVICE_REQUEST.yml:141,424 |
| CURATED_CUSTOMER.FACT_ORDER_LINE.DIM_ICP_KEY | DIMNETWORKICP | CURATED_DEFAULT.DIM_ICP.DIM_ICP_KEY | TRANSFORM_CUSTOMER-TRANSFORM_FACT_ORDER_LINE.yml:78,461–462 |
| DP_008_CUSTOMER_EXP.FACT_SALES_ORDER_LINE and FACT_SERVICE_ORDER_LINE, each DIM_ICP_KEY | DIMNETWORKICP | CURATED_DEFAULT.DIM_ICP.DIM_ICP_KEY | Both DP_008_CUSTOMER_EXP-FACT_*_ORDER_LINE.yml files:227–230 read the order-line fact |
| CURATED_SMARTMETER.FACT_ICP_ZERO_CONSUMPTION_PERIODS, OUTAGE_START_TRADING_PERIOD_KEY and OUTAGE_END_TRADING_PERIOD_KEY | DIMTRADINGPERIOD | CURATED_DEFAULT.DIM_TRADING_PERIOD.DIM_TRADING_PERIOD_KEY | TRANSFORM_SMARTMETER-TRANSFORM_FACT_ICP_ZERO_CONSUMPTION_PERIODS.yml:98,143,326–329 |

Five of these seven rows were labelled high confidence; the two outage keys were low. The order-line transform illustrates why: the stored reference names dbo.dimNetworkICP, but its expression uses COALESCE on DIM_ICP.DIM_ICP_KEY and its join uses DIM_ICP. Retain the raw path for audit and record a separate SQL-resolved target. This is a documentation conflict, not evidence of incorrect deployed data.

**Impact if only these mappings change:** 318 → 320 curated entity pairs, 258 → 260 fact-to-dimension pairs, 13 → 16 curated consumers of DIM_ICP, and 6 → 5 of DIMNETWORKICP. DIM_DATE remains at 56 because both affected facts have genuine date columns. The 358 curated column mappings remain 358. These are scenario totals, not a certified count of physical foreign keys.

## Other findings requiring correction

| Prior statement | Independent result |
|---|---|
| 1,700 missing of 55,911 source references | Counting every sourceColumnReferences → columnReferences entry without overwriting repeated definitions gives 63,029 occurrences. 1,804 do not resolve to a declared (stepCounter, columnCounter) pair: 1,318 are (0,0) placeholders and 486 are nonzero (187 known step, 299 unknown step). Do not call all 1,804 broken links. |
| Column identifiers provide unambiguous paths | 85,836 definitions have 85,823 distinct composite identifiers. Thirteen pairs are each declared twice, with 35 incoming references to those IDs. The legacy estimated-usage view and the looped fact share identifiers. RAW_SAP.ADRC also repeats HVR_CHANGE_SEQUENCE by name. Preserve each occurrence and qualify by owning node and ordinal. |
| All 373 Curated → Transform edges read dimensions | 293 originate in Dimension nodes, 52 in views, 19 in facts including looped loads, 7 in persistent stages and 2 in dynamic tables. Dependency direction alone cannot establish a key lookup. |
| 124 Type 1 and 4 Type 2 dimensions | Four have version-related fields. The table template uses isChangeTracking, not those fields (nodeTypes/Dimension-25/run.sql.j2:41,53,136). Three tables have tracking flags: DIM_ELECTRICITY_CONNECTION, DIM_FIBRE_BOX and DIM_ICP_VECTOR_HISTORY. 124 tables lack them, including DIM_NETWORK_ASSET_CHARACTERISTICS. DIMTRADINGPERIOD is a view. These are template indicators, not demonstrated runtime history behaviour. |
| Eight facts have no declared grain | Eight lack flagged business keys. Both half-hourly usage facts describe ICP per trading period per date in their node descriptions. A documented grain is not a uniqueness test. |
| No upstream path means no lookup | DIM_ICP_REGISTRY_HISTORY reads DIM_ICP through ref_no_link in TRANSFORM_DEFAULT-TRANSFORM_DIM_ICP_REGISTRY_HISTORY_010.yml:1485,1520. Keep SQL-only reads separate from scheduling edges. Its description calls for an effective-date range as well as ICP when joining history. |
| All key paths prove foreign keys | Paths show column provenance only. A transformation can change values or refer to a different alias. Model roles, one-to-many symbols, enforced constraints, uniqueness, role-playing semantics and conformance across subjects require separate verification. |

## What reconciled

| Area | Result |
|---|---|
| Integrity | Both ZIP integrity tests passed. All 2,618 source file hashes matched inventory. The bundled data-model directory and three scripts matched the working copies. |
| Inventory | 2,398 node identities/counts, 85,836 column names/types/ordinals and business/surrogate flags matched. 687 business-key and 141 surrogate-key flags overall. |
| Dependency graph | 3,389 declarations, 3,266 distinct edges. All nodes topologically sorted, maximum depth 33 edges, 524 roots, 362 leaves, 20 isolated. 496 raw plus 18 legacy, 806 enriched, 614 transform, 238 curated, 226 product nodes. |
| Diagrams | 121 location pairs and 19 layer pairs reconciled. All 28 grouped nodes and 56 forward bands matched: 1,616 forward, 1,230 same-layer, 420 backward. All 258 ER connectors match the published fact-pair logic, including its errors. This checks diagram data, not rendering. |
| Model | 238 curated objects and 6,734 columns, including 128 dimensions, 41 regular facts, 2 looped facts and 67 other objects. 109 flagged dimension keys, 16 leading-key candidates and 3 without a selected key. Eight unmatched key-like fields reproduced. Model ordinals start at zero, inventory at one. |
| Lineage | All 171 entity reach summaries and 226 product input boundaries matched. 62 product objects reach non-curated inputs directly or through other products. The 82 Enriched → Product edges are not 82 distinct objects. |
| Published relationships | 792 rows: 358 curated and 434 product. All 668 recorded paths reproduced by forward traversal. Curated: 301 paths, 25 exact matches and 32 naming inferences. Of 318 pairs, 272 have at least one path and 46 do not. Of 258 fact pairs, 219 have a path and 39 do not. Seven dimension pairs and 53 other pairs complete the curated total. |
| Shared objects | DIM_DATE, DIM_ICP and DIM_SERVICE_REQUEST have 70, 33 and 22 immediate downstream nodes, and 305, 184 and 87 descendants. These are not counts of logical joins. Financial actuals, commitments and material documents have 20, 18 and 18 candidate dimensions respectively. |

## Scope and reproducibility

The audit used a fresh extraction and a separate implementation, not the original generators or validator. It propagated ancestor and descendant sets in topological order, traced keys forward, and followed child expressions back to named aliases. It found explicit dimension targets for 349 distinct child fields. Seven contradictions are a lower bound: the scan is not a SQL compiler and does not certify the remaining mappings. Repeated identifiers can merge paths. The 19 prior PASS statuses are not an independent sign-off. No Snowflake data, compiled deployment, live Coalesce run, or diagram renderer was tested.

The evidence ZIP contains the audit program and log, published targets with evidence, SQL expression review, the seven exceptions, duplicate identifiers and all unresolved occurrences. To reproduce from the analysis directory with the audit ZIP extracted as independent-model-review and the existing inventory present, use a new empty working directory:

```bash
set -eu
base="$PWD"
work=$(mktemp -d)
mkdir "$work/review"
cp independent-model-review/audit.rb "$work/review/"
ln -s "$base/inventory" "$work/inventory"
ln -s "$base/mdp-coalesce-repo-main.zip" "$work/mdp-coalesce-repo-main.zip"
unzip -q mdp-coalesce-repo-main.zip -d "$work/review/source"
unzip -q mdp-data-model-bundle.zip -d "$work/review/bundle"
ruby "$work/review/audit.rb"
```
