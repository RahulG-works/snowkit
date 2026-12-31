# Pack 03: History and effective-date joins

Recommendation addressed: validate historical reporting and effective-date joins before introducing additional Type 2 dimensions.

## What the export shows

Seven dimensions hold history:

| Dimension | Style | Change-tracking columns | Consumers in the graph | Readers through `ref_no_link` |
| --- | --- | --- | --- | --- |
| `DIM_ELECTRICITY_CONNECTION` | Coalesce Type 2 | 20 | 4 | 0 |
| `DIM_FIBRE_BOX` | Coalesce Type 2 | 1 | 2 | 1 |
| `DIM_ICP_VECTOR_HISTORY` | Coalesce Type 2 | 99 | 1 | 0 |
| `DIM_NETWORK_ASSET_CHARACTERISTICS` | System version columns only | 0 | 1 | 0 |
| `DIM_ICP_REGISTRY_HISTORY` | Effective-dated | 0 | 0 | 1 |
| `DIMNETWORKICP` | Legacy validity range | 0 | 8 | 0 |
| `DIMICPREGISTRY` | Legacy validity range | 0 | 5 | 0 |

The 23 consumer joins fall into five patterns:

| Pattern | Joins | What it means |
| --- | --- | --- |
| Point-in-time join on a validity range | 10 | Correct only if ranges never overlap and never share a boundary; inclusive `BETWEEN` returns two versions when they do. |
| Current version only | 6 | The history is not used. Facts carry the version that was current at load time. |
| Surrogate key, no version filter | 4 | Returns the version stored on the row. Correct only if that key was resolved point-in-time. |
| No version predicate | 2 | Every version of a key is read. |
| Latest version through an end-date sentinel | 1 | Depends on the sentinel being used consistently. |

Specific findings:

- The fact transforms that look up `DIM_ELECTRICITY_CONNECTION` and `DIM_FIBRE_BOX` join on business key plus current flag. A late-arriving fact therefore gets today's version, not the version that was valid on the event date.
- `CCR_APPLICATION_DETAIL` filters on the current flag again, so fact rows that point at a superseded version drop out of that data product.
- `TRANSFORM_EIEP3_DEFAULT_PROFILES_01` joins the two legacy dimensions on ICP only, which can multiply versions.
- `TRANSFORM_EXPECTED_HALF_HOURLY_ICP_COUNT_010` references `DIMNETWORKICP.ROWISCURRENT`; the node defines `NDSROWISCURRENT`. Check the compiled SQL.
- The Coalesce Type 2 template closes the old version at the current timestamp minus one millisecond, so boundaries should not be shared for those three dimensions. The legacy dimensions have no such guarantee.

## Files

| File | Purpose |
| --- | --- |
| `history_dimension_inventory.csv` | The seven dimensions with version key, start, end, version and current columns. |
| `history_join_review.csv` | 23 consumer joins: join key, version predicate, columns used, assessment, note. |
| `sql/<ENV>/history_consistency.sql` | One summary row per dimension (version rows, business keys, current rows, start after end, overlaps, shared boundaries, gaps over one day, most versions per key) and a boundary profile showing the step from one version's end to the next start. |
| Pack 05, `03_history.sql` and `03_history_heavy.sql` | The same rules as 54 individual checks, including fact rows on superseded versions and point-in-time agreement. |

## Preconditions before adding another Type 2 dimension

Kimball's Type 2 technique adds a new row with its own surrogate key and effective dates for each change (https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/type-2/). That only helps reporting if facts are tied to the right version. Treat every item as a gate:

- [ ] `history_consistency.sql` shows zero overlaps and zero start-after-end rows for the seven existing dimensions.
- [ ] Shared boundaries are zero, or every range join uses a half-open comparison (`>= start AND < end`) instead of `BETWEEN`.
- [ ] Each key has exactly one current row (`CURRENT_ROWS` equals `BUSINESS_KEYS`) and the current row is the latest version.
- [ ] A written rule exists for which version a fact row takes: the version valid on the event date, or the version current at load. Today the fact transforms use the second.
- [ ] Fact lookups for the new dimension join on business key plus event date within the validity range, not on the current flag, if as-was reporting is wanted.
- [ ] Late-arriving facts and reloads have a defined behaviour and a test.
- [ ] Data products that filter on the current flag are reviewed, because they silently drop rows tied to older versions.
- [ ] The grain of each consuming fact is confirmed (pack 02), since a version cross-product shows up as a grain duplicate.
- [ ] The new dimension has history checks generated in pack 05 before its first production load.

The SQL was parsed for syntax and has not been run.
