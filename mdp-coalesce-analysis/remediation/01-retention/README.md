# Pack 01: Retention references and enforcement

Recommendation addressed: investigate unresolved retention references and verify enforcement.

## What the export shows

- 238 Curated nodes: 196 carry a retention policy, 42 carry none.
- 183 of the 196 date-column references resolve to a column on the same node; 13 do not (10 match no column anywhere on the node, 3 point at a column on another node).
- The templates apply the policy as a Snowflake tag for 188 nodes. 6 policies sit on view nodes whose template has no retention logic, and 2 are unconfirmed (a dimension view and a dynamic table).
- 178 of the 196 policies store no column name, so the fourth part of the tag value depends on the name being filled in at run time and may be blank.
- No purge, delete-by-age or tag-driven clean-up logic exists anywhere in the export. The tag records intent only; whatever enforces it lives outside this repository or does not exist.

## Files

| File | Purpose |
| --- | --- |
| `retention_policy_inventory.csv` | One row per Curated node (238): policy, reference status, resolved date column and data type, whether the template applies the tag, expected tag value. |
| `retention_exceptions.csv` | 423 exception rows with a priority (ACTION 19, CONFIRM 222, INFO 182) and a proposed action. |
| `sql/<ENV>/verify_retention_tags.sql` | Expected tag per table against `SNOWFLAKE.ACCOUNT_USAGE.TAG_REFERENCES`. Status values: OK, TAG_MISSING, POLICY_MISMATCH, DATE_COLUMN_BLANK, DATE_COLUMN_MISMATCH, DATE_COLUMN_UNRESOLVED_IN_EXPORT. |
| `sql/<ENV>/verify_retention_enforcement.sql` and `_heavy.sql` | Per table: row count, oldest date, removal cut-off and a status (ROWS_PAST_POLICY, WITHIN_POLICY, NO_DATED_ROWS). Rows past the policy mean nothing is purging. |
| `sql/<ENV>/find_retention_enforcement_mechanism.sql` | Looks for the enforcing mechanism: the tag, tasks, stored procedures, deletes issued in the last 90 days, and statements that read the tag. |

## Exceptions by type

| Exception | Rows | Priority |
| --- | --- | --- |
| DATE_COLUMN_NAME_NOT_STORED | 178 | CONFIRM |
| RETENTION_CLOCK_IS_LOAD_AUDIT_COLUMN | 97 | INFO |
| EFFECTIVELY_INDEFINITE (Remove after 99 years or more) | 63 | INFO |
| NO_POLICY | 42 | CONFIRM |
| DATE_COLUMN_UNRESOLVED | 13 | ACTION |
| RETAIN_DISPOSAL | 13 | INFO |
| DATE_COLUMN_NOT_A_DATE | 9 | INFO |
| POLICY_NOT_APPLIED | 6 | ACTION |
| TAG_APPLICATION_UNCONFIRMED | 2 | CONFIRM |

## Order of work and reasoning

1. Run `verify_retention_tags.sql`. It tells you whether the tags that the templates should set are actually on the tables, which is the precondition for any enforcement. The Account Usage view can lag by up to 120 minutes (https://docs.snowflake.com/en/sql-reference/account-usage/tag_references); the last statement in the file uses the Information Schema table function for a real-time check of one table (https://docs.snowflake.com/en/sql-reference/functions/tag_references).
2. Run `find_retention_enforcement_mechanism.sql`. If it finds no task, procedure or delete activity, the policies are not enforced and the question becomes a design decision rather than a defect.
3. Run `verify_retention_enforcement.sql`. Rows past the policy confirm the answer from step 2 with data.
4. Fix the 13 unresolved references and the 6 unapplied policies in Coalesce. For 97 removal policies the age is measured on a load audit column such as `SYSTEM_UPDATE_DATE`, so an update or reload restarts the clock; decide whether that is intended before building a purge job on it.

Nothing in this pack changes data. The SQL was parsed for syntax and has not been run.
