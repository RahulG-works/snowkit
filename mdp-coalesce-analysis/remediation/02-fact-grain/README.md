# Pack 02: Fact grain register

Recommendation addressed: document fact grain independently of business-key configuration.

## Why grain is documented separately from the key

The fact template decides how to load from the business-key flags: it merges when a key is flagged and inserts when none is. That makes the flag a load setting, not a statement of what one row means. Kimball treats declaring the grain as a step that comes before choosing dimensions and facts (https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/grain/). The register therefore records the grain as text plus an explicit column list, and the checks test that column list whether or not it is the merge key.

## What the export shows (43 facts)

| Status | Facts |
| --- | --- |
| Keyed only, no grain statement in the description | 26 |
| Stated and keyed, consistent | 5 |
| Stated only, load does not enforce it | 4 |
| Neither stated nor keyed | 4 |
| Stated and keyed, statement differs from the key | 3 |
| Keyed, but the description does not describe this fact | 1 |

- Statement differs from key: `FACT_CUSTOMER_COMMUNICATION`, `FACT_CONTRACTOR_SURVEY`, `FACT_NETWORK_CONSUMPTION`.
- Append risk as exported (plain INSERT, no key, no pre-SQL): `FACT_DISTRIBUTED_GENERATION_EVENT`, `FACT_MATERIAL_DOCUMENTS`, `FACT_HSE_STATISTICS`. Whether something further upstream limits the rows is not visible in the export.
- 28 keyed facts have grain columns that are dimension surrogate keys. Rows whose lookups fail share key 0 and can collide, so a grain made only of dimension keys is weaker than it looks.
- The two half-hourly facts are looped loads with a pre-SQL DELETE; the stated grain is probably coarser than the physical one.
- Probable mapping defect: `FACT_HALF_HOURLY_ESTIMATED_USAGE.ICP_REGISTRY_KEY` is mapped from the upstream `NETWORK_ICP_KEY`.

## Files

| File | Purpose |
| --- | --- |
| `fact_grain_register.csv` and `.md` | One row per fact: load pattern, flagged key, grain statement found, grain columns checked and their basis, status, finding, risks, proposed grain text. |
| `sql/<ENV>/fact_grain_uniqueness.sql` and `_heavy.sql` | Report with one row per fact: total rows, distinct grain values, duplicated grain values and the largest group. The same rules run as pass or fail checks in pack 05 (`02_fact_grain.sql`). |
| `sql/<ENV>/fact_grain_discovery.sql` | For the eight facts without a flagged key: tests candidate column sets from narrow to wide. The first set with no duplicates is the narrowest candidate grain. |

## Order of work

1. Run `fact_grain_discovery.sql` for the eight unkeyed facts and record the result in the register.
2. Run `fact_grain_uniqueness.sql`; a duplicate on a merge key means the merge is not protecting the grain (usually NULL or zero-key collisions).
3. Have each fact owner confirm or correct the proposed grain text, then paste it into the node description in Coalesce. The proposed text is not applied to the repository.
4. Fix the three append-risk facts before any retry or backfill behaviour is introduced.

The SQL was parsed for syntax and has not been run.
