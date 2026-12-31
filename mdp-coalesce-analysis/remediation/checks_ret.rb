# Retention tag expectation helpers (required by checks.rb).
def sqlstr(v); v.nil? || v.to_s.empty? ? "NULL" : "'" + v.to_s.gsub("'", "''") + "'"; end
def retention_expected(ret, map)
  ret.select { |r| r[:policy] && r[:tag_applied] == "yes" }.map do |r|
    m = map[r[:node].loc]; [m["database"], m["schema"], r[:node].name, r[:node].key, "#{r[:disposal]}:#{r[:duration]}:#{r[:period]}", r[:local_col], (r[:name_stored].empty? ? "N" : "Y")]
  end
end
def retention_tag_sql(ret, map)
  tag = map["TAG"]; vals = retention_expected(ret, map).map { |v| "(" + v.map { |x| sqlstr(x) }.join(", ") + ")" }.join(",\n")
  <<~SQL.strip
    WITH EXPECTED (OBJECT_DATABASE, OBJECT_SCHEMA, OBJECT_NAME, NODE, EXPECTED_POLICY, EXPECTED_DATE_COLUMN, NAME_STORED_IN_EXPORT) AS (
    SELECT * FROM VALUES
    #{vals}
    ), ACTUAL AS (
    SELECT OBJECT_DATABASE, OBJECT_SCHEMA, OBJECT_NAME, TAG_VALUE FROM SNOWFLAKE.ACCOUNT_USAGE.TAG_REFERENCES
    WHERE TAG_DATABASE = #{sqlstr(tag["database"])} AND TAG_SCHEMA = #{sqlstr(tag["schema"])} AND TAG_NAME = 'RETENTION_POLICY' AND COLUMN_NAME IS NULL AND OBJECT_DELETED IS NULL
    )
    SELECT E.NODE, E.OBJECT_DATABASE, E.OBJECT_SCHEMA, E.OBJECT_NAME, E.EXPECTED_POLICY, E.EXPECTED_DATE_COLUMN, E.NAME_STORED_IN_EXPORT, A.TAG_VALUE,
    CASE WHEN A.TAG_VALUE IS NULL THEN 'TAG_MISSING'
    WHEN SPLIT_PART(A.TAG_VALUE, ':', 1) || ':' || SPLIT_PART(A.TAG_VALUE, ':', 2) || ':' || SPLIT_PART(A.TAG_VALUE, ':', 3) <> E.EXPECTED_POLICY THEN 'POLICY_MISMATCH'
    WHEN SPLIT_PART(A.TAG_VALUE, ':', 4) = '' THEN 'DATE_COLUMN_BLANK'
    WHEN E.EXPECTED_DATE_COLUMN IS NULL THEN 'DATE_COLUMN_UNRESOLVED_IN_EXPORT'
    WHEN SPLIT_PART(A.TAG_VALUE, ':', 4) <> E.EXPECTED_DATE_COLUMN THEN 'DATE_COLUMN_MISMATCH'
    ELSE 'OK' END AS STATUS
    FROM EXPECTED E LEFT JOIN ACTUAL A ON A.OBJECT_DATABASE = E.OBJECT_DATABASE AND A.OBJECT_SCHEMA = E.OBJECT_SCHEMA AND A.OBJECT_NAME = E.OBJECT_NAME
  SQL
end
