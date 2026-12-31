# MDP Data Model Methodology Assessment

Comparison of the MDP Coalesce data model against the Kimball, Inmon and Data Vault approaches.

- Subject: `mdp-coalesce-repo-main.zip` (SHA-256 `279d4ea801b87d8b30dcc006c49277c4eb019997aea78961e92053c2a9e51797`), 2,398 nodes, 85,836 columns.
- Basis: the derived data model, with the seven relationship corrections from the independent verification applied (260 curated fact-to-dimension pairs).
- Prepared: 1 January 2027 (Pacific/Auckland).
- Evidence scripts and outputs: `methodology-assessment/evidence.rb`, `evidence2.rb`, `evidence3.rb`, `evidence4.rb` and their `.json` outputs. No source repository file was modified.

## Summary verdict

The model is a Kimball-style dimensional warehouse sitting on a source-aligned, change-capturing staging layer. It was not built as an Inmon corporate information factory or as a Data Vault, so the two lower ratings measure distance from those designs, not build quality.

| Methodology | Score | Rating | One-line reading |
|---|---|---|---|
| Kimball (dimensional, bus architecture) | 13 / 20 (65%) | Partial fit, recognisably Kimball | Star schemas, surrogate keys, unknown members and role-playing views are in place; history, conformance discipline, declared grain and key testing are the weak points. |
| Inmon (corporate information factory) | 8 / 20 (40%) | Weak fit | There is a layered flow and a history-bearing layer, but no integrated, normalised, subject-oriented warehouse between the sources and the marts. |
| Data Vault 2.0 | 6 / 20 (30%) | Not a Data Vault | No hubs, links, satellites or hash keys. Only the change-capture layer and the rebuildable marts resemble Data Vault ideas. |

How to read the scores: each methodology has ten criteria, each scored 0 (absent), 1 (partly met) or 2 (substantially met). The criteria come from the cited sources; the scores are my judgement applied to static metadata. A different reviewer could reasonably move individual criteria by one point, which would shift a total by two or three points. That would not change Kimball being the closest fit, but the Inmon and Data Vault totals are close enough that their order could swap.

## What the model actually is

| Layer | Nodes | What the metadata shows |
|---|---|---|
| Raw / Source | 514 | Source tables as delivered. 288 carry HVR change columns (`HVR_CHANGE_TIME`, `HVR_CHANGE_OP`, `HVR_CHANGE_SEQUENCE`). |
| Enriched | 806 | Source-aligned, named by source system (SAP 405, Siebel 120, GIS 65, Gentrack 26). 317 `_CDC_` nodes hold change records: 286 carry source change time, operation, sequence and a deleted flag, and 312 carry a latest-row flag. 394 `_CURRENT_` nodes, 314 of which read a `_CDC_` node and filter to latest, non-deleted rows. 92.7% of Enriched nodes have at most one dependency. |
| Transform | 614 | Shaped for the target: 229 `TRANSFORM_DIM*`, 138 `TRANSFORM_FACT*`. 593 of 599 stage nodes truncate before load. |
| Curated | 238 | 128 dimensions (127 tables, 1 view), 43 facts, 29 role-playing dimension views, 25 report or summary style objects, 34 other non-star objects. |
| Data Product | 226 | 218 views. 171 read only Curated or other data products; 53 read Enriched directly. |

Two facts about this shape drive most of the ratings:

1. Integration happens late and per target. 32 dimensions and 39 facts combine two or more source locations, but they do so inside their own Transform chains, not from a shared integrated layer.
2. History is captured early and then dropped. The change records exist in the 317 Enriched `_CDC_` nodes, yet Transform reads `_CURRENT_` nodes 561 times and `_CDC_` nodes 9 times, and only 6 `_CDC_` nodes have any consumer outside Enriched.

## Kimball scorecard: 13 / 20

Reference points: the Kimball Group's [10 Essential Rules of Dimensional Modeling](https://www.kimballgroup.com/2009/05/the-10-essential-rules-of-dimensional-modeling/) call for atomic data in dimensional structures, models built around business processes, a date dimension on every fact table, one grain per fact table, fact foreign keys that are never null, and surrogate keys on dimensions. The [bus architecture page](https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/kimball-data-warehouse-bus-architecture/) defines conformed dimensions as master dimensions managed once and reused by multiple fact tables, with the bus matrix as the architectural blueprint. The [techniques index](https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/) lists role-playing dimensions, bridge tables and slowly changing dimension types 0 to 7.

| # | Criterion | Score | Evidence |
|---|---|---|---|
| 1 | Dimensional structures are the presentation layer | 2 | 127 dimension tables, 43 fact tables, 260 fact-to-dimension pairs; 141 data product objects are DIM or FACT named. |
| 2 | Facts organised around business processes, atomic first | 1 | Facts are named for processes (orders, service requests, half-hourly usage) with summaries alongside. Curated also holds 25 report or summary style objects and 34 other non-star objects, and one fact reads another fact (`FACT_HALF_HOURLY_USAGE_SUMMARY_MONTH`). |
| 3 | Grain declared for every fact | 1 | 35 of 43 facts flag a business key. 8 do not (including `FACT_HALF_HOURLY_USAGE` and `FACT_MATERIAL_DOCUMENTS`). At most 13 of 43 fact descriptions state the grain in words. |
| 4 | Date dimension on every fact | 1 | 37 of 43 facts link to `DIM_DATE`, `DIM_MONTH` or `DIM_FISCAL_PERIOD`. No calendar link was found for `FACT_CUSTOMER_COMMUNICATION`, `FACT_ELECTRICITY_NETWORK_SECTION`, `FACT_FIXED_ASSET`, `FACT_FIXED_ASSET_REGULATORY`, `FACT_PROJECT_STOCK`, `FACT_STANDARD`. |
| 5 | Surrogate keys on dimensions | 2 | 109 of 128 dimensions flag a surrogate key, 16 more lead with an unflagged key column, 3 have none. All 128 flag a business key. |
| 6 | Fact foreign keys never null, referential integrity assured | 1 | Good intent: unknown-member rows enabled on 102 dimensions and 313 key columns use `COALESCE(..., 0)`. Weak assurance: 12 dimensions disable the unknown member, 14 leave it unset, only 6 dimension surrogate keys and 27 of 297 fact key columns are declared NOT NULL, there are no foreign keys in the export, and active column tests exist on 18 nodes. |
| 7 | Conformed dimensions and a bus matrix | 1 | `DIM_DATE` serves 35 facts across 5 curated locations, `DIM_ICP` 13 facts across 3, `DIM_TIME_OF_DAY` 8 across 4; 41 of 110 referenced dimensions serve two or more facts. Against that: duplicate entities (`DIM_TRADING_PERIOD` and `DIMTRADINGPERIOD`, `DIM_TRANSFORMER` and `DIMTRANSFORMER`, `DIM_ICP` alongside `DIMNETWORKICP` and `DIMICPREGISTRY`), 69 dimensions used by one fact only, and no bus matrix in the export. |
| 8 | Deliberate slowly changing dimension strategy | 1 | 3 of 128 dimensions track history as Type 2 (`DIM_ELECTRICITY_CONNECTION`, `DIM_FIBRE_BOX`, `DIM_ICP_VECTOR_HISTORY`). The rest overwrite. |
| 9 | Dimension design techniques | 2 | 29 role-playing views (for example `DIM_ORDER_DATE`, `DIM_READING_TIME`), flattened dimensions with only 7 dimension-to-dimension links, one bridge table. Watch item: `DIM_NETWORK_ASSET` has 511 columns and `DIM_ICP` 189. |
| 10 | Consumers read only the dimensional layer, with one naming standard | 1 | 53 of 226 data product objects read Enriched directly (27 in `DP_010`). Two naming styles coexist: `DIM_*` / `FACT_*` and legacy `DIMNETWORKICP` style (14 curated objects). |

### Where it falls short of Kimball

- History is the largest gap. With 125 overwrite dimensions, a fact row is re-described whenever a dimension attribute changes, so past reports are not reproducible for those attributes.
- Conformance is achieved in practice for date, time and ICP, but it is not governed. The legacy smart-meter dimensions (six of them read `LEGACY_NDS` directly) duplicate entities that already exist in `CURATED_DEFAULT`. This ambiguity is what produced the seven mis-mapped relationships corrected in the verification.
- Grain is implied by keys, not stated. Eight facts have no flagged business key at all.
- Null-safe keys rely on convention (`COALESCE` to zero) with little testing behind it.

## Inmon scorecard: 8 / 20

Reference points: in [A Tale of Two Architectures](https://williaminmon.substack.com/p/a-tale-of-two-architectures-kimball), Inmon defines a data warehouse as a subject oriented, integrated, non volatile, time variant collection of data, describes the warehouse as granular, integrated, historical data in a normalised relational format that is only lightly denormalised, states that application data must be recast into a corporate form, and says the data warehouse is the only source of data for the data marts.

| # | Criterion | Score | Evidence |
|---|---|---|---|
| 1 | Subject oriented | 1 | Curated is split by subject (5 locations; data domain tagged on 237 of 238 nodes, Electricity 175, Customer 48). The layer that holds granular data, Enriched, is organised by source system instead. |
| 2 | Integrated into corporate form in one place | 1 | Integration exists (32 dimensions and 39 facts draw on two or more source locations) but is done per target in Transform. 92.7% of Enriched nodes have at most one dependency. |
| 3 | Normalised, granular warehouse at the centre | 0 | No such layer. Enriched mirrors source tables; Transform is shaped for specific dimensions and facts. |
| 4 | Time variant | 1 | 317 Enriched `_CDC_` nodes keep change records, but in source shape. Curated keeps history on 3 dimensions. |
| 5 | Non volatile | 1 | 593 of 599 Transform stage nodes truncate before load and 125 dimensions overwrite. The `_CDC_` layer is the only place earlier states survive. |
| 6 | Data marts fed only from the warehouse | 1 | 171 data product objects read only Curated or other data products. 53 read Enriched directly (82 edges bypass Curated). |
| 7 | Single version of the truth | 1 | Duplicate dimension definitions for trading period, transformer and ICP; a parallel `LEGACY_NDS` feed into `CURATED_SMARTMETER`. |
| 8 | Top-down enterprise data model | 0 | No enterprise model, subject-area model or bus matrix is present in the export. One may exist outside the repository. |
| 9 | One-directional layered flow | 1 | Five clear layers and no cycles. 420 edges run backward, 373 of them Curated to Transform (293 are dimension key lookups, which are a normal consequence of sequence keys). |
| 10 | Metadata and retention governance | 1 | Classification is on 100% of Enriched and 99.6% of Curated nodes and descriptions exceed 95% from Enriched onward. Retention policy is blank on all 238 curated nodes. |

### Where it falls short of Inmon

- There is no layer in which "customer", "ICP" or "network asset" exists once, in corporate form, independent of any report. Each dimension pipeline re-derives its own view of the entity from SAP, Siebel, GIS and other sources.
- The model therefore has no single place to settle disagreements between sources, which is the purpose Inmon assigns to the warehouse.
- Time variance and non-volatility hold only in a source-shaped staging layer whose retention is undefined in the metadata.

## Data Vault scorecard: 6 / 20

Reference points: [Teradata's Data Vault explainer](https://www.teradata.com/insights/data-architecture/what-is-data-vault-modeling) describes hubs for business keys, links for relationships and insert-only satellites for descriptive history; a record source and load date on every row; hash keys computed from the business key so hubs, links and satellites can load in parallel; hard rules applied on the way in and soft rules downstream; and information marts exposed as star schemas. The [Data Vault Alliance introduction](https://datavaultalliance.com/engineering/data-vault-2-0-an-introduction/) frames the goal as a platform that absorbs new sources while keeping audit trails and trustworthy history.

| # | Criterion | Score | Evidence |
|---|---|---|---|
| 1 | Hubs of business keys | 0 | No `HUB_` nodes. Business keys are flagged (112 Enriched, 176 Curated nodes) but are not held in shared key tables. |
| 2 | Links for relationships | 0 | No `LNK_` nodes. Relationships live as key columns on facts and dimensions. |
| 3 | Satellites split by source or rate of change | 0 | No `SAT_` nodes and no point-in-time tables. The only bridge is `BRIDGE_NETWORK_ASSET_SERIAL_NUMBERS`. |
| 4 | Hash keys, parallel loading | 0 | 12 hash-named columns are source fields, not keys. Surrogate keys are sequence style, which forces 293 dimension-to-Transform lookup edges. |
| 5 | Load date and record source on every row | 1 | A load or create date column is on 82.3% of Raw and 85.3% of Curated nodes but 22.2% of Enriched. A record-source column is on 1.8% to 8.4% of nodes per layer. |
| 6 | Insert-only, full auditable history | 1 | Present in the `_CDC_` nodes (286 of 317 carry change time, operation, sequence and deleted flag). Absent downstream, where tables are truncated or overwritten. |
| 7 | Hard rules in, soft rules downstream | 1 | Broadly followed: Enriched renames, types and filters source tables; business logic sits in Transform. Some filtering in Enriched (for example by SAP client) goes beyond hard rules. |
| 8 | Same entity from many sources meets on one business key | 0 | Enriched is single-source per node. Cross-source matching is done by joins inside each Transform chain. |
| 9 | Marts are rebuildable star schemas over the history layer | 2 | Curated is a star schema, Transform is truncate-and-rebuild, and 218 of 226 data product objects are views. |
| 10 | Pattern-based, automated loading | 1 | 2,398 nodes are generated from 15 node types, so loading is template driven, but none of the templates are Data Vault patterns. |

### Where it falls short of Data Vault

- The structural elements are entirely absent, so the model does not get Data Vault's main benefit: adding a source without touching existing structures.
- Record source is rarely carried forward, so a value in Curated cannot be traced to its originating system from the row itself. Lineage relies on Coalesce metadata instead.
- Sequence keys make fact loads depend on dimension loads. Data Vault hash keys remove that ordering constraint.

## Consolidated gaps, in priority order

| # | Gap | Affects | Why it matters |
|---|---|---|---|
| 1 | History is captured in Enriched `_CDC_` nodes but only 3 of 128 dimensions keep it | Kimball, Inmon, Data Vault | Point-in-time reporting is not possible for most attributes, even though the raw material exists. |
| 2 | Duplicate and legacy dimensions; no bus matrix | Kimball, Inmon | Two definitions of trading period, transformer and ICP undermine drill-across and a single version of the truth. |
| 3 | No integrated, source-independent entity layer | Inmon, Data Vault | Integration logic is repeated per target and can drift between pipelines. |
| 4 | Grain not declared on every fact | Kimball | 8 facts have no flagged business key; double counting is hard to detect. |
| 5 | Key integrity rests on convention | Kimball | Few NOT NULL keys, no foreign keys, column tests on 18 nodes. |
| 6 | 53 data product objects read Enriched directly | Kimball, Inmon | Consumers see source-shaped data that bypasses conformed dimensions. |
| 7 | Record source and load metadata are inconsistent | Data Vault, Inmon | Weak row-level auditability. |
| 8 | Retention policy blank on all 238 curated nodes | Inmon | Time variance cannot be guaranteed without a stated retention period. |
| 9 | Report-style and non-star objects stored in Curated | Kimball | Blurs the boundary between the conformed layer and consumption. |
| 10 | 6 facts with no calendar dimension link found | Kimball | Limits consistent time analysis; may be a metadata detection limit, so confirm before acting. |

## Recommendations

The reasoning behind the overall direction: the model is already about two-thirds of the way to Kimball and less than half way to the other two. Closing the Kimball gaps is incremental work on existing objects. Reaching Inmon or Data Vault conformance would mean inserting a new layer under 171 dimensional objects, and doing that during a Coalesce-to-Dagster migration would change the model and the orchestrator at the same time, making regressions hard to attribute.

1. Publish a bus matrix from the 260 verified fact-to-dimension pairs and name one conformed dimension per entity. Alias or retire `DIMTRADINGPERIOD`, `DIMTRANSFORMER`, `DIMNETWORKICP` and `DIMICPREGISTRY` in favour of their `CURATED_DEFAULT` equivalents. Reason: lowest effort, and it removes the ambiguity behind the mapping errors found in verification.
2. Declare the grain on all 43 facts, in the description and by flagging business keys, starting with the 8 that have none. Reason: grain is the contract every other check depends on.
3. Set a history policy per dimension and build Type 2 dimensions from the existing `_CDC_` nodes where the business needs point-in-time answers (ICP, customer account and network asset are the likely first candidates given their reuse). Reason: the change data is already captured, so the cost is modelling, not ingestion.
4. Add uniqueness and not-null tests on dimension surrogate keys and relationship tests from fact keys to dimensions; review the 26 dimensions where the unknown member is off or unset and enable it wherever facts reference them. Reason: `COALESCE(..., 0)` only protects the join if the zero row exists.
5. Route the 53 Enriched-reading data product objects through Curated, or label them explicitly as source-aligned products. Start with `DP_010` (27 objects).
6. Borrow two inexpensive Data Vault habits without adopting the model: carry a record-source column and a load timestamp on every Enriched and Curated table.
7. Set retention on Curated and on the `_CDC_` layer, since that layer is the only historical record.
8. For the few entities fed by several systems, add shared integrated intermediate tables that every dependent dimension and fact reads, instead of a full normalised warehouse. Reason: this delivers the Inmon benefit where it matters while keeping scope small.
9. Move report-style objects out of Curated into the data product layer.

Consider a Data Vault layer only if the trigger conditions apply. Teradata notes that the approach costs more tables, more joins and automation tooling, and [pays off with multiple changing sources and audit requirements](https://www.teradata.com/insights/data-architecture/what-is-data-vault-modeling).

## Implications for the Dagster migration

- The 293 dimension-to-Transform lookup edges mean fact-transform assets must depend on dimension assets, so the asset graph cannot be ordered purely by layer.
- 314 `_CURRENT_` nodes are a filter over one `_CDC_` node each, so each pair can be one asset or two; deciding this early fixes the asset grain for the 711 `_CDC_` and `_CURRENT_` nodes.
- Gaps 4 and 5 map directly to Dagster asset checks (grain uniqueness, key not-null, fact-to-dimension relationship), so they can be closed as part of the migration instead of as separate work.

## Limitations

- All findings come from static Coalesce metadata. No Snowflake objects, constraints, row counts, run history or actual retention were inspected.
- The export contains no foreign keys. Relationships are logical, derived from column lineage (248 fact key columns), exact key-name match (21) and naming convention (29).
- Whether the Raw and `_CDC_` tables really retain every change depends on the HVR replication mode and Snowflake retention settings, which were not inspected.
- History type is inferred from node configuration and version columns. A dimension counted as overwrite could keep history by custom SQL not visible to these checks.
- Counts based on name patterns (grain wording, report-style objects, record-source and load-date columns, `_CDC_` and `_CURRENT_` naming) are indicative.
- An enterprise model, bus matrix or modelling standard may exist outside the repository; the scores for those criteria reflect only what the export contains.
- Scores are judgement-based, as explained under the summary table.

## Sources

- Kimball Group, The 10 Essential Rules of Dimensional Modeling: https://www.kimballgroup.com/2009/05/the-10-essential-rules-of-dimensional-modeling/
- Kimball Group, Enterprise Data Warehouse Bus Architecture: https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/kimball-data-warehouse-bus-architecture/
- Kimball Group, Dimensional Modeling Techniques: https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/
- William Inmon, A Tale of Two Architectures - Kimball vs Inmon: https://williaminmon.substack.com/p/a-tale-of-two-architectures-kimball
- Teradata, What Is Data Vault Modeling? Hubs, Links, and Satellites Explained: https://www.teradata.com/insights/data-architecture/what-is-data-vault-modeling
- Data Vault Alliance, Your Data Vault 2.0 Introduction: https://datavaultalliance.com/engineering/data-vault-2-0-an-introduction/
