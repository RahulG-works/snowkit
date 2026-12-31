# MDP Data Model Methodology Assessment: Independent Verification

1 January 2027 | Review of the [Snowkit Coalesce export](https://github.com/RahulG-works/snowkit/blob/main/mdp-coalesce-repo-main.zip) | Static design review

**Keep the Kimball direction. Do not use the original assessment as a change list.** The export supports a dimensional presentation layer, not a central Inmon warehouse or a Data Vault. The earlier report missed configured retention policies, understated effective-dated history and treated several naming conventions as evidence of behaviour.

## Decision and scoring

| Approach | Original sum | Review score | What changed |
|---|---:|---:|---|
| Kimball | 13/20 | 13/20 (65%) | Strong dimensional structure. Several claims need correction, but the same partial scores are defensible. |
| Inmon | 8/20 | 7/20 (35%) | No evidence strong enough to award a point for a non-volatile integrated core. |
| Data Vault 2.0 | 6/20 | 4/20 (20%) | No demonstrated insert-only vault. Dimensional marts exist, but replay from complete history is unproven. |

All three original sums are arithmetically correct. I kept the original ten equally weighted criteria for each approach: 2 = substantially demonstrated, 1 = partial evidence and 0 = not demonstrated in the export. The last category includes unknowns, not only proven absences. This is a conservative judgement of visible alignment, not a compliance test, a percentage of work completed or a measure of production quality.

The three changed judgements are I5, V6 and V9. If other controls outside the export establish non-volatility, append-only capture and successful historical rebuilds, revisit those rows. No published standard mandates the weights, the original sensitivity estimate or the particular combination of criteria. The scores do not justify a platform rewrite.

## Findings that change the recommended work

### Retention exists. Verify the references and enforcement.

The original checker queried `config.retentionPolicy`. The actual field is `config.dataRetentionPolicy.items`. Of 238 Curated nodes, **196 (82.4%) have one policy**, including all 128 dimension nodes and all 43 fact nodes. Of the 42 without one, 41 are views and one is the export table `CURATED_DEFAULT.EXPORT_EA_INVESTMENT_PIPELINE_EXTRACT`. The Enriched layer has 485 policies, including 203 of the 317 CDC-named nodes.

| Curated retention date reference | Nodes | Interpretation |
|---|---:|---|
| Local match, unique across the ZIP | 181 | The step and column identifiers resolve to one local column. |
| Local match, also used by another node | 2 | The estimated-usage fact and its legacy view share an identifier pair. Resolve in node context. |
| Match on a different node only | 3 | Two legacy usage views and the daily loose-neutral fact. Verify whether references are intentionally inherited. |
| No matching column anywhere | 10 | Review first. The export does not establish that the references resolve when compiled. |
| No policy item | 42 | Check applicability or inheritance before adding anything. |

The 196 policies comprise 183 Remove and 13 Retain instructions. Fifty-two specify 999 years and three specify 9,999 years. Confirm whether those values encode an exception. The dimension and fact run templates set a retention tag; a tag does not prove an active disposal process, compliance or full CDC preservation. Inspect the compiled tag, its date column, the enforcement job and actual retained dates before changing policy.

### Historical modelling is broader than the change-tracking flag

The standard Dimension-25 code branches first on table materialisation and then on `isChangeTracking`. Three tables use its Type 2 branch: `DIM_ELECTRICITY_CONNECTION`, `DIM_FIBRE_BOX` and `DIM_ICP_VECTOR_HISTORY`. **124 tables use the Type 1 branch and one dimension is a view.** That is not evidence that 125 objects discard all history.

A direct counterexample is `CURATED_DEFAULT.DIM_ICP_REGISTRY_HISTORY`. It keys rows by `ICP_NUMBER` and `EFFECTIVE_START_DATE`, stores `EFFECTIVE_END_DATE` and explicitly calls for a date-range join. Its upstream transform reads electricity and gas registry CDC. The Type 1 merge can update an individual version without collapsing all versions of one ICP. This demonstrates a fourth history-oriented design, not a fourth native Type 2 flag or proof of complete history.

[Kimball’s Type 1 guidance](https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/type-1/) and [Type 2 guidance](https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/type-2/) describe different attribute-change treatments. Define which attributes require historic versus current reporting. Test overlaps, late corrections and as-of joins before adding another ICP history table.

### Grain, load keys and foreign keys answer different questions

- **Grain:** Eight facts lack a flagged business key, but four explicitly describe their grain: both half-hourly usage facts, distributed generation reservation and electricity network section. The other four need business review, not an automatic finding of mixed grain. Text searches match 10 or 13 descriptions depending on wording; neither is an upper bound. [Kimball defines grain](https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/grain/) by what one row represents.
- **Load behaviour:** Six of the eight use Fact-26, where adding a business-key flag changes the generated path from INSERT to MERGE. Three have explicit pre-load TRUNCATE statements. The two loop-loaded usage facts delete selected dates first. Do not mass-enable business keys. Test reruns, backfills and late corrections first.
- **Date coverage:** 35 facts map to a day dimension. Budget plan maps to a fiscal period and HSE statistics to reporting month, bringing broader calendar coverage to 37. Six lack all three inferred links. Review eight against the [day-grain date guidance](https://www.kimballgroup.com/2009/05/the-10-essential-rules-of-dimensional-modeling/), but do not invent daily precision for a monthly measure.
- **Key coverage:** The original 27 of 297 NOT NULL count is correct for names ending in `_KEY`. Among the 298 mapped fact columns, 28 are marked non-null, including `METERDATAPROVIDERKEY`. These flags do not show nulls or orphans in live data.
- **Unknown members:** 102 dimension nodes enable a zero key, 12 disable it and 14 leave it unset. The 313 fallback matches are project-wide: 282 COALESCE, 21 IFNULL and 10 NVL. They are not 313 fact foreign keys. The expected-livening date transformation uses 19000101 while its description says -1. Verify the intended date member and correct the contract before generalising a zero-key rule.

### Reuse is not proof of conformance or duplication

Seven previously proposed corrections have matching source expressions and parent dependencies. Five affect Curated facts and two affect data products. After applying them in memory, 298 mapped fact columns reduce to **260 logical fact–dimension pairs**, touching 110 dimensions. Of those, 41 serve multiple facts. Date serves 35, ICP 13 and time of day 8.

The 298 original evidence labels are 248 lineage, 21 exact-name and 29 convention. They describe the original method, not independent verification of each join. Four pairs have no declared path to the proposed parent: the expected-livening date on electricity connection unit, and date, time and trading period on power quality. The five underlying columns calculate keys directly. Missing dependencies therefore do not prove bad joins. Check their values against the proposed parent domains.

`CURATED_SMARTMETER.DIMTRADINGPERIOD` is already a view of `CURATED_DEFAULT.DIM_TRADING_PERIOD`. It changes names and converts flags to numbers. Retiring it on the assumption of duplicate storage could break consumers. Six legacy dimensions do read LEGACY_NDS directly, but overlap alone does not establish equivalence. Compare identity, domains, grain, history and consumers before consolidation, using [Kimball’s conformance definition](https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/conformed-dimension/).

### Change capture and dependency counts need narrower interpretations

| Earlier interpretation | ZIP check | Decision implication |
|---|---|---|
| 288 Raw nodes carry all three HVR fields | 288 have change time; 278 have time, operation and sequence together. | Check the combination, not one field. |
| 286 CDC nodes carry all four indicators | Each field occurs on 286 nodes; only 282 have all four. 312 have a latest flag. | Verify time, operation name, sequence and deletion together. |
| 317 CDC nodes store the full log | 114 views, 134 dynamic tables and 69 tables. All have a Raw parent. | A CDC name proves neither immutable storage nor replay. |
| 314 identical one-input filters | 314 CURRENT nodes read CDC. 312 have one input and two have another parent. Their join SQL mentions both latest and deleted flags in 127 cases, latest only in 183, neither in four. | Do not assume one deletion rule or combine every pair into one asset. Absence of a token does not rule out upstream filtering. |
| 593 Transform objects truncate | 593 type-31 objects have the flag, but 13 are views. Only 580 of 582 tables meet both template conditions. | Confirm execution before inferring load or recovery behaviour. |
| 32 dimensions and 39 facts integrate several sources themselves | Full ancestry reproduces 32 and 39. Stopping at any intervening Curated node gives 23 and 6. | Shared dimension lookups contribute to the totals. Neither count measures duplicated integration logic. |
| 293 edges are sequence-key lookups | 293 of 373 Curated-to-Transform edges start at dimension nodes. Only 223 target names beginning TRANSFORM_FACT. | Model actual dependencies. Neither names nor edges establish why a join exists. |
| 53 products bypass Curated | 53 read Enriched directly over 82 edges, 27 in DP_010. 61 have an Enriched path avoiding Curated when indirect routes are included. | Classify intended source products separately from governed marts. |

Transform has 561 declared edges from CURRENT and nine from CDC. Only six CDC nodes feed a non-Enriched node directly. These counts show a current-state preference, not the disappearance of history. Ninety-six nodes mention `ref_no_link` in join text, so the declared graph is not a complete SQL dependency inventory.

## Review of all 30 criteria

The following tables keep the previous criterion order. The first number is the original rating and the second is my review rating. The same rating can survive a correction to its rationale.

### Kimball: 13/20 retained

The [Kimball Group bus architecture](https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/kimball-data-warehouse-bus-architecture/) emphasises processes and shared dimensions. Its [role-playing guidance](https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/role-playing-dimension/) requires a distinct logical role, not merely a name prefix.

| ID | Criterion | Old | Review | Evidence and judgement |
|---|---|---:|---:|---|
| K1 | Dimensional presentation | 2 | 2 | 127 dimension tables, one dimension view, 43 fact tables and 260 candidate pairs. |
| K2 | Processes and atomic detail | 1 | 1 | Detailed processes and summaries coexist. Three of 25 report-like names are facts; categories overlap. A monthly roll-up is not itself a defect. |
| K3 | Declared grain | 1 | 1 | Explicit examples exist without key flags. No complete set of validated row definitions was demonstrated. |
| K4 | Calendar | 1 | 1 | 35 daily links, two period-only, six without either. |
| K5 | Surrogate keys | 2 | 2 | 109 flags and all 128 business keys support broad adoption. The other 19 have leading key-like names, not 19 proven substitutes. |
| K6 | Key integrity | 1 | 1 | Unknown members are common. Six flagged surrogate keys are marked non-null; 18 nodes have true column-test flags. Neither proves live integrity. |
| K7 | Conformance and bus matrix | 1 | 1 | 41 shared dimensions. No explicit bus matrix located. Reuse alone does not prove matching domains. |
| K8 | History strategy | 1 | 1 | Native and effective-dated patterns exist. Requirements and as-of correctness remain unverified. |
| K9 | Dimension techniques | 2 | 2 | Created/closed service-request dates and a bridge demonstrate techniques. All 29 DIM-prefixed type-32 objects are built as views; DIM_HOUR_OF_DAY is configured as a table, but its template creates a view. Not all are role-playing. |
| K10 | Consumer consistency | 1 | 1 | 53 direct Enriched readers and 14 legacy-style names. This is a local governance proxy, not a universal Kimball naming rule. |

### Inmon: 8/20 to 7/20

[Bill Inmon’s description of the corporate information factory](https://williaminmon.substack.com/p/a-tale-of-two-architectures-kimball) centres on integrated, granular, historical warehouse data feeding dependent marts. A staging area need not itself be normalised or immutable, and a dimensional presentation layer does not rule out an upstream warehouse.

| ID | Criterion | Old | Review | Evidence and judgement |
|---|---|---:|---:|---|
| I1 | Subject orientation | 1 | 1 | 237 Curated nodes have domains; Enriched is largely source-aligned. |
| I2 | Corporate integration | 1 | 1 | Multi-source entities exist, including ICP. Ancestry is not a test of canonical integration. |
| I3 | Normalised central warehouse | 0 | 0 | No distinct corporate core evident. This is not a formal test of normal forms or external systems. |
| I4 | Time variance | 1 | 1 | Registry history and native Type 2 paths exist. Completeness and effective intervals are not proven. |
| I5 | Non-volatility | 1 | 0 | No demonstrated protected integrated record. CDC labels and mutable staging operations are not adequate evidence either way. |
| I6 | Dependent marts | 1 | 1 | 171 products directly read only Curated or other products, but some indirect paths bypass Curated. Not every product is necessarily a mart. |
| I7 | Authoritative definitions | 1 | 1 | Reuse is evident. Equivalent business meanings and conflict-resolution rules remain unverified. |
| I8 | Enterprise-first model | 0 | 0 | Not demonstrated in this export. A missing Kimball bus matrix is not an Inmon failure. |
| I9 | Layered flow | 1 | 1 | No declared cycles. The 420 reverse edges use the reviewer's five-layer order, not an Inmon prohibition. |
| I10 | Governance | 1 | 1 | Classification and retention are extensive. Reference exceptions and enforcement remain open, so partial credit stands for a different reason. |

### Data Vault 2.0: 6/20 to 4/20

[Teradata’s Data Vault modelling guide](https://www.teradata.com/insights/data-architecture/what-is-data-vault-modeling) distinguishes key hubs, relationship links, historical satellites and row-level provenance from downstream presentation. [Data Vault Alliance](https://datavaultalliance.com/engineering/data-vault-2-0-an-introduction/) emphasises extensibility and reliable audit history. Conventional names are indicators, not necessary or sufficient evidence.

| ID | Criterion | Old | Review | Evidence and judgement |
|---|---|---:|---:|---|
| V1 | Hubs | 0 | 0 | No systematic business-key-only hub structures identified. |
| V2 | Links | 0 | 0 | No corresponding vault relationship layer identified. Fact keys alone are not links. |
| V3 | Satellites | 0 | 0 | No hub/link-dependent satellite pattern identified. A missing point-in-time helper is not itself disqualifying. |
| V4 | Independent key generation | 0 | 0 | Twelve name matches do not demonstrate a consistent vault key strategy. No assertion that every key uses a sequence. |
| V5 | Load date and record source | 1 | 1 | Some audit fields exist. The original regex includes file names and capture times, misses RECORDSOURCENAME and does not inspect values. |
| V6 | Insert-only historical record | 1 | 0 | No demonstrated insert-only historical core. CDC fields alone cannot establish immutability. |
| V7 | Separation of rules | 1 | 1 | Broad source-to-transform separation, but no verified raw-fidelity boundary. |
| V8 | Shared business identity | 0 | 0 | Evidence of integrated dimensions, not shared vault identities. |
| V9 | Rebuildable dimensional marts | 2 | 1 | Dimensional outputs and 218 product views exist. No complete historical replay or reconciliation shown. |
| V10 | Automation | 1 | 1 | Fifteen observed categories include source inputs. Reusable templates exist, but are not vault-specific loaders. |

## Recommended order of work

1. **Resolve the ten unmatched references.** Start with the ten empty global matches in the retention evidence, then inspect the three cross-node and two shared-ID cases. Confirm deployed tags and enforcement before changing any data policy.
2. **Review the eight unflagged facts.** Document grain independently of load behaviour. Reprocess the same input twice in a test environment, compare uniqueness and totals, then test late arrivals.
3. **Test history and conformance before redesign.** Pick an ICP with a known historical change, replay a report before and after the change and require exactly one dimension version per applicable event. Compare legacy and current domains before changing views.
4. **Use the 260 candidate pairs as a draft bus matrix.** Validate date sentinels and computed keys against actual members. Classify the direct and indirect product exceptions, then migrate dependencies by observed behaviour rather than a fixed layer order.

## Evidence, reproducibility and limits

I checked the archive integrity, extracted it into a temporary directory and parsed the YAML afresh without running the prior assessment scripts. Counts reconcile to 2,618 files, 2,398 nodes, 85,836 columns and 3,266 distinct declared edges. Layer counts are 514 Raw/Source, 806 Enriched, 614 Transform, 238 Curated and 226 Data Product.

For the relationship comparison only, I reused the previous candidate mapping CSV and conflict register. I checked source expressions and revised dependencies in the ZIP, checked child columns and parent nodes, applied the seven revisions in memory and recomputed the counts. This is not an independent rediscovery of every logical join. I did not inspect Snowflake rows, deployed constraints, actual purge jobs, replication settings, history retention, production tests or documents outside the supplied analysis.

The evidence bundle contains the audit program, machine-readable results, all 238 retention checks, 394 current-node checks, 43 fact profiles and 298 candidate key mappings. The rerun instructions identify the inputs. No original report, repository file or warehouse object was changed.

- **Archive SHA-256:** `279d4ea801b87d8b30dcc006c49277c4eb019997aea78961e92053c2a9e51797`
- **Reviewed assessment SHA-256:** `24204f25d5d8fedf0b074b83d431b7b5e871e8692489c6b5ac08fc101e824d66`
