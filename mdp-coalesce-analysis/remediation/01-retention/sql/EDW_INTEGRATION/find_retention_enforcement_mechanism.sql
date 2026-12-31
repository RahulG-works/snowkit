-- Search for whatever acts on the RETENTION_POLICY tag (the export contains no purge logic)
-- Environment: EDW_INTEGRATION. Generated from the Coalesce export (static metadata). Read-only: SELECT statements only, plus a session-scoped temporary results table where stated.
-- Not executed by the generator. Run with a role that can read the listed objects; an object-not-found or invalid-identifier error is itself a finding.
-- SHOW TASKS lists only tasks the current role can see; use a role with broad visibility.

-- 1. The tag itself.
SHOW TAGS LIKE 'RETENTION_POLICY' IN SCHEMA "EDW_INTEGRATION_PLATFORM"."DATA_GOVERNANCE";

-- 2. Tasks whose definition mentions retention, purging or deletes.
SHOW TASKS IN ACCOUNT;
SELECT "database_name", "schema_name", "name", "schedule", "state", "definition" FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()))
WHERE "definition" ILIKE ANY ('%RETENTION%', '%PURGE%', '%TAG_REFERENCES%', '%DELETE FROM%');

-- 3. Stored procedures that read the tag or tag references.
SELECT PROCEDURE_CATALOG, PROCEDURE_SCHEMA, PROCEDURE_NAME, PROCEDURE_LANGUAGE, CREATED, LAST_ALTERED FROM SNOWFLAKE.ACCOUNT_USAGE.PROCEDURES
WHERE DELETED IS NULL AND (PROCEDURE_DEFINITION ILIKE '%RETENTION_POLICY%' OR PROCEDURE_DEFINITION ILIKE '%TAG_REFERENCES%')
ORDER BY PROCEDURE_CATALOG, PROCEDURE_SCHEMA, PROCEDURE_NAME;

-- 4. Deletes actually issued against the curated database in the last 90 days, by user and role.
SELECT USER_NAME, ROLE_NAME, QUERY_TYPE, COUNT(*) AS STATEMENTS, SUM(ROWS_DELETED) AS ROWS_DELETED, MIN(START_TIME) AS FIRST_SEEN, MAX(START_TIME) AS LAST_SEEN, ANY_VALUE(LEFT(QUERY_TEXT, 200)) AS SAMPLE_TEXT
FROM SNOWFLAKE.ACCOUNT_USAGE.QUERY_HISTORY
WHERE START_TIME >= DATEADD(DAY, -90, CURRENT_TIMESTAMP()) AND DATABASE_NAME = 'EDW_INTEGRATION_CURATED' AND QUERY_TYPE IN ('DELETE', 'TRUNCATE_TABLE') AND EXECUTION_STATUS = 'SUCCESS'
GROUP BY USER_NAME, ROLE_NAME, QUERY_TYPE ORDER BY ROWS_DELETED DESC NULLS LAST;

-- 5. Statements that read the tag value in the last 90 days (a purge job has to read it somewhere).
SELECT USER_NAME, ROLE_NAME, COUNT(*) AS STATEMENTS, MAX(START_TIME) AS LAST_SEEN, ANY_VALUE(LEFT(QUERY_TEXT, 200)) AS SAMPLE_TEXT
FROM SNOWFLAKE.ACCOUNT_USAGE.QUERY_HISTORY
WHERE START_TIME >= DATEADD(DAY, -90, CURRENT_TIMESTAMP()) AND QUERY_TEXT ILIKE '%RETENTION_POLICY%' AND QUERY_TEXT NOT ILIKE '%SET TAG%' AND QUERY_TEXT NOT ILIKE '%WITH TAG%'
GROUP BY USER_NAME, ROLE_NAME ORDER BY STATEMENTS DESC;
