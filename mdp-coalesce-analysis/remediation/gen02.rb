# Pack 02: fact grain register and grain SQL.
require_relative "gen_common"
nodes = load_nodes; pmap = env_map; fks = fk_rows(nodes)
facts = nodes.values.select { |n| n.layer == "Curated" && n.fact? }.sort_by(&:key)
REVIEW = { # statement against flagged key, reviewed by reading both
  "FACT_CUSTOMER_COMMUNICATION" => ["differs", "statement names channel; the key is communication + customer account and the fact has no channel column"],
  "FACT_CORRECTIVE_MAINTENANCE_BUDGET" => ["wrong description", "the description text describes a raw CSV extraction step, not this fact"],
  "FACT_FIXED_ASSET" => ["consistent", ""], "FACT_FIXED_ASSET_REGULATORY" => ["consistent", ""], "FACT_TAG_READING" => ["consistent", ""], "FACT_POWER_QUALITY" => ["consistent", ""],
  "FACT_ICP_ZERO_CONSUMPTION_PERIODS" => ["consistent", "one zero-usage run per ICP, keyed by its start date and start trading period"],
  "FACT_CONTRACTOR_SURVEY" => ["differs", "statement says one row per response and question; the key is question + contractor + survey email + response date, and RESPONSE_ID is not part of it"],
  "FACT_NETWORK_CONSUMPTION" => ["differs", "statement says ICP per month with extra rows on retailer change; the key also includes PRICE_PLAN_KEY"] }
human = lambda { |c| c.sub(/\ADIM_/, "").sub(/_KEY\z/, "").downcase.tr("_", " ") }
DISCOVERY = {
  "CURATED_SMARTMETER.FACT_HALF_HOURLY_USAGE" => [%w[ICP_NUMBER READING_DATE TRADING_PERIOD_NUMBER], %w[ENERGY_FLOW_DIRECTION_INDICATOR DATA_STREAM_ID UNIQUE_FILE_ID]],
  "CURATED_SMARTMETER.FACT_HALF_HOURLY_ESTIMATED_USAGE" => [%w[ICP_NUMBER READING_DATE TRADING_PERIOD_NUMBER], %w[ENERGY_FLOW_DIRECTION_INDICATOR DATA_STREAM_ID UNIQUE_FILE_ID]],
  "CURATED_DEFAULT.FACT_MATERIAL_DOCUMENTS" => [%w[DIM_MATERIAL_DOCUMENT_KEY], %w[DIM_MATERIAL_KEY DIM_MOVEMENT_TYPE_KEY DIM_PLANT_KEY DIM_STORAGE_LOCATION_KEY]],
  "CURATED_SAFETY.FACT_HSE_STATISTICS" => [%w[INCIDENT_ID], %w[INJURY_ID DIM_CONTRACTOR_KEY DIM_REPORTING_MONTH_KEY]],
  "CURATED_DEFAULT.FACT_DISTRIBUTED_GENERATION_EVENT" => [%w[EVENT_AUDIT_NUMBER], %w[DIM_ICP_KEY GENERATING_UNIT_CODE DIM_DISTRIBUTED_GENERATION_FUEL_TYPE_KEY]],
  "CURATED_CUSTOMER.FACT_CUSTOMER_PROJECT_VARIATION" => [%w[VARIATION_ID], %w[DIM_CUSTOMER_PROJECT_KEY VARIATION_NUMBER]],
  "CURATED_DEFAULT.FACT_DISTRIBUTED_GENERATION_RESERVATION" => [%w[DIM_SERVICE_REQUEST_KEY], %w[DIM_DISTRIBUTED_GENERATION_RESERVATION_GENERATING_UNIT_KEY]],
  "CURATED_DEFAULT.FACT_ELECTRICITY_NETWORK_SECTION" => [%w[DIM_ELECTRICITY_NETWORK_SECTION_KEY], %w[DIM_ELECTRICITY_NETWORK_PROTECTION_SECTION_KEY]] }
reg = facts.map do |f|
  g = grain_sentence(f.desc); lp = load_pattern(f); keys = fks.select { |r| r[:fact] == f.key }.map { |r| r[:column] }
  if f.bk.empty?
    gc, st, note = GRAIN_OVERRIDE.fetch(f.key)
    status = g ? "Stated only (load does not enforce it)" : "Neither stated nor keyed"; basis = st; finding = note
    prop = gc.nil? ? "To be defined by the owner (no column set on the fact expresses the source line grain)" : (st == "description" ? "Keep the existing statement; add the grain columns: #{gc.join(', ')}" : "Grain: one row per #{gc.map(&human).join(', ')} (candidate; owner to confirm)")
  else
    gc = f.bk; rv = REVIEW[f.name]; basis = "flagged business key (merge key)"
    if g && rv then status = rv[0] == "consistent" ? "Stated and keyed, consistent" : (rv[0] == "wrong description" ? "Keyed; description does not describe this fact" : "Stated and keyed, statement differs from key"); finding = rv[1]
    elsif g then abort "unreviewed statement #{f.key}"
    else status = "Keyed only (no grain statement)"; finding = "" end
    prop = status == "Stated and keyed, consistent" ? "Keep the existing statement" : "Grain: one row per #{gc.map(&human).join(', ')} (derived from the merge key; owner to confirm it is the business grain)"
  end
  risks = []
  risks << "appends on every run as exported (INSERT with no key and no pre-SQL)" if f.sql == "26" && f.bk.empty? && f.cfg["preSQL"].to_s.strip.empty?
  sk = (gc || []).select { |c| keys.include?(c) }
  risks << "#{sk.length} of #{gc.length} grain columns are dimension keys: rows whose lookups fail share key 0 and can collide" if gc && !sk.empty? && !f.bk.empty?
  [f.key, physn(f, pmap).delete('"'), f.sql, lp, f.bk.join(" + "), (g || ""), (gc || []).join(" + "), basis, status, finding, risks.join("; "), prop, keys.length]
end
hdr = %w[fact prod_object node_type load_pattern flagged_business_key grain_statement_in_description grain_columns_checked grain_basis status finding risks proposed_grain_text dimension_key_columns]
write_csv(File.join(pdir("02"), "fact_grain_register.csv"), hdr, reg)
File.write(File.join(pdir("02"), "fact_grain_register.md"), "# Fact grain register\n\nOne row per Curated fact (43). Static metadata only; the proposed text is not applied to the repository.\n\n" +
  mdt(["Fact", "Load pattern", "Grain columns checked", "Status", "Finding and risks", "Proposed grain text"], reg.map { |r| [r[0].sub("CURATED_", ""), r[3], r[6], r[8], [r[9], r[10]].reject(&:empty?).join("; "), r[11]] }) + "\n")
ENVS.each do |env, file|
  map = env_map(file); d = pdir("02", "sql", env)
  parts = { "light" => [], "heavy" => [] }
  facts.each do |f|
    gc = f.bk.empty? ? GRAIN_OVERRIDE.fetch(f.key)[0] : f.bk; next unless gc
    parts[f.key =~ HEAVY ? "heavy" : "light"] << "SELECT #{lit(f.key)} AS FACT, #{lit(gc.join(' + '))} AS GRAIN_COLUMNS, SUM(C) AS TOTAL_ROWS, COUNT(*) AS DISTINCT_GRAIN_VALUES, COUNT_IF(C > 1) AS DUPLICATED_GRAIN_VALUES, MAX(C) AS MAX_ROWS_PER_GRAIN_VALUE FROM (SELECT COUNT(*) AS C FROM #{physn(f, map)} GROUP BY #{cols(gc)})"
  end
  parts.each { |k, sel| File.write(File.join(d, "fact_grain_uniqueness#{k == 'heavy' ? '_heavy' : ''}.sql"), [sql_header("Fact grain uniqueness report#{k == 'heavy' ? ' (objects assumed to be high volume)' : ''}", env, ["DUPLICATED_GRAIN_VALUES > 0 means the stated or keyed grain does not hold in the data."]), "", sel.join("\nUNION ALL\n") + "\nORDER BY DUPLICATED_GRAIN_VALUES DESC, FACT;"].join("\n") + "\n") }
  disc = [sql_header("Grain discovery for the eight facts without a flagged business key", env, ["Each row tests one candidate column set; the first set with DUPLICATED_VALUES = 0 is the narrowest candidate grain.", "The two half-hourly facts are sampled on their latest READING_DATE to limit cost."]), ""]
  DISCOVERY.each do |fk, (base, extra)|
    f = nodes[fk]; (base + extra).each { |c| abort "missing #{fk}.#{c}" unless f.colnames.include?(c) }
    t = physn(f, map); w = fk =~ /HALF_HOURLY/ ? " WHERE \"READING_DATE\" = (SELECT MAX(\"READING_DATE\") FROM #{t})" : ""
    sets = (0..extra.length).map { |i| base + extra[0, i] }
    disc << "-- #{fk}"
    disc << sets.each_with_index.map { |s, i| "SELECT #{lit(fk)} AS FACT, #{i + 1} AS STEP, #{lit(s.join(' + '))} AS CANDIDATE_GRAIN, SUM(C) AS TOTAL_ROWS, COUNT(*) AS DISTINCT_VALUES, COUNT_IF(C > 1) AS DUPLICATED_VALUES, MAX(C) AS MAX_ROWS_PER_VALUE FROM (SELECT COUNT(*) AS C FROM #{t}#{w} GROUP BY #{cols(s)})" }.join("\nUNION ALL\n") + "\nORDER BY STEP;\n"
  end
  File.write(File.join(d, "fact_grain_discovery.sql"), disc.join("\n"))
end
puts mdt(%w[Status Facts], freq(reg.map { |r| r[8] }).to_a); puts "append risk: #{reg.select { |r| r[10] =~ /appends/ }.map { |r| r[0] }.inspect}"; puts "dimension-key grain facts: #{reg.count { |r| r[10] =~ /dimension keys/ }}"
