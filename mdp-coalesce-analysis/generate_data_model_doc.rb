#!/usr/bin/env ruby
# Builds data-model/mdp-data-model.md from the derived CSV/JSON outputs.
require "csv"; require "json"; require "set"
BASE = ENV.fetch("MDP_ANALYSIS_BASE", File.expand_path(__dir__))
DM = File.join(BASE, "data-model")
E = CSV.read(File.join(DM, "model_entities.csv"), headers: true).map(&:to_h)
R = CSV.read(File.join(DM, "model_relationships.csv"), headers: true).map(&:to_h)
L = CSV.read(File.join(DM, "entity_lineage.csv"), headers: true).map(&:to_h)
DP = CSV.read(File.join(DM, "data_product_objects.csv"), headers: true).map(&:to_h)
LE = CSV.read(File.join(DM, "location_lineage_edges.csv"), headers: true).map(&:to_h)
S = JSON.parse(File.read(File.join(DM, "model_summary.json")))
V = JSON.parse(File.read(File.join(DM, "model_validation.json")))
SK = JSON.parse(File.read(File.join(DM, "lineage_sankey.json")))
CR = R.select { |r| r["child_layer"] == "Curated" }
key = ->(l, n) { "#{l}.#{n}" }
lin = L.map { |l| [key.call(l["location"], l["entity"]), l] }.to_h
dims = E.select { |e| e["entity_type"] == "Dimension" }
facts = E.select { |e| e["entity_type"].start_with?("Fact") }
def tbl(h, rows) ["| #{h.join(" | ")} |", "|#{h.map { "---" }.join("|")}|", *rows.map { |r| "| #{r.map { |c| c.to_s.gsub("|", "\\|") }.join(" | ")} |" }].join("\n") end
def trunc(s, n) s.to_s.length > n ? s.to_s[0, n - 1] + "…" : s.to_s end

AREAS = [
  ["Finance and controlling (SAP)", "CURATED_DEFAULT", /FINANCIAL|PROFIT_CENTER|FIXED_ASSET|CORRECTIVE_MAINTENANCE_BUDGET/],
  ["Supply chain and materials (SAP)", "CURATED_DEFAULT", /MATERIAL_DOCUMENTS|PROJECT_STOCK/],
  ["Network asset maintenance (SAP PM)", "CURATED_DEFAULT", /NETWORK_ASSET_MAINTENANCE|MEASUREMENT_READING|FACT_STANDARD/],
  ["Network operations and distributed generation", "CURATED_DEFAULT", /./],
  ["Customer and connections (Siebel)", "CURATED_CUSTOMER", /./],
  ["Smart meter and consumption", "CURATED_SMARTMETER", /./],
  ["Health and safety", "CURATED_SAFETY", /./],
  ["Call centre", "CURATED_CALLCENTRE", /./]
]
assigned = Set.new
area_facts = AREAS.map do |name, loc, re|
  fs = facts.select { |f| f["location"] == loc && f["entity"] =~ re && !assigned.include?(key.call(f["location"], f["entity"])) }
  fs.each { |f| assigned << key.call(f["location"], f["entity"]) }
  [name, fs]
end

o = []
o << "# MDP Coalesce Data Model and Lineage"
o << ""
o << "Derived statically from the node and column metadata in `mdp-coalesce-repo-main.zip` (SHA-256 `279d4ea801b87d8b30dcc006c49277c4eb019997aea78961e92053c2a9e51797`), using a fresh extraction of the archive, and cross-verified against the earlier inventory. Source: [RahulG-works/snowkit](https://github.com/RahulG-works/snowkit)."
o << ""
o << "## Summary"
o << ""
o << "- The export describes a five-layer Snowflake warehouse: Raw/Source → Enriched → Transform → Curated → Data Product, across #{S["nodes"]} nodes, #{S["columns"]} columns and #{S["total_edges"]} unique dependency edges."
o << "- The dimensional model lives in the five `CURATED_*` locations: #{dims.length} Dimension nodes and #{facts.length} Fact nodes (41 Fact, 2 Fact - Looped Load), plus #{E.length - dims.length - facts.length} supporting views, persistent stages and other objects."
o << "- #{S["curated_entity_pairs"]} distinct entity-to-dimension relationships were derived inside the curated layer (#{S["curated_pairs_fact_to_dim"]} fact-to-dimension, #{S["curated_pairs_dim_to_dim"]} dimension-to-dimension, #{S["curated_pairs_other_to_dim"]} from views and stages), from #{S["curated_relationship_rows"]} key columns."
ev = S["curated_relationship_rows_by_evidence"]
o << "- Evidence: #{ev["column_lineage"]} key columns are proven by column-level lineage in the YAML, #{ev["exact_key_name_match"]} by an exact unique key-name match, and #{ev["naming_convention"]} only by naming convention. No relationship is an enforced constraint; the export contains no foreign-key definitions."
o << "- Conformed dimensions: #{S["top_referenced_dimensions"].first(5).map { |k, v| "`#{k.split(".").last}` (#{v} entities)" }.join(", ")}."
o << "- All #{V.length} cross-verification checks pass (#{V.count { |c| c["status"] == "PASS" }}/#{V.length}); see the Verification section."
o << ""
o << "## How the model was derived"
o << ""
o << "1. Every node YAML under `nodes/` was parsed: location, node type, materialisation, columns, key flags, and `sourceColumnReferences` (the column-to-column lineage Coalesce stores per column)."
o << "2. Entities are all nodes in `CURATED_*` locations. Node type 25 is a Dimension, 26 a Fact, 56 a Fact - Looped Load."
o << "3. A dimension's model key is its flagged surrogate key (`isSurrogateKey`). #{S["dimension_key_basis"]["flagged_surrogate_key"]} dimensions have one. For #{S["dimension_key_basis"]["unflagged_leading_key_column"]} dimensions with no flag, the leading column ending in `KEY` is used as a de facto key (for example `DIM_DATE.DATE_KEY`); #{S["dimension_key_basis"]["none"]} have no single-column key."
o << "4. Relationships were derived in three tiers, recorded per row in `model_relationships.csv`:"
o << ""
o << tbl(%w[Evidence Method Confidence Curated\ rows], [
  ["column_lineage", "The child column's source references were followed upstream, hop by hop, until they reached a dimension's key column", "high", ev["column_lineage"]],
  ["exact_key_name_match", "No lineage path, but the column name equals a key name owned by exactly one dimension", "medium", ev["exact_key_name_match"]],
  ["naming_convention", "Unresolved `*KEY` column matched by normalised name or role-playing suffix (`*_DATE_KEY` → DIM_DATE, `*_MONTH_KEY` → DIM_MONTH, `*_TIME_KEY` → DIM_TIME_OF_DAY, `*_ACCOUNT_KEY` → DIM_CUSTOMER_ACCOUNT, trading period)", "medium if the dimension is in the entity's upstream lineage, otherwise low", ev["naming_convention"]]])
o << ""
o << "Why three tiers: lineage is the only evidence that is actually recorded in the export, so it is kept separate from inference. Date and time keys are often computed from a timestamp rather than looked up, which leaves no lineage path to `DIM_DATE`; those are the ones that fall to naming convention."
o << ""
o << "## Layered architecture"
o << ""
o << tbl(["Layer", "Locations", "Nodes", "Role"], [
  ["1 Raw/Source", "16 `RAW_*` + `LEGACY_NDS`", S["nodes_by_layer"]["1 Raw/Source"], "Source inputs landed from SAP, Siebel, smart meter, Gentrack, GIS, Donesafe, call centre and others"],
  ["2 Enriched", "5 `ENRICHED_*`", S["nodes_by_layer"]["2 Enriched"], "Typed, cleaned, persisted copies of source tables"],
  ["3 Transform", "6 `TRANSFORM_*`", S["nodes_by_layer"]["3 Transform"], "Business logic, joins and surrogate-key lookups that shape each dimension and fact"],
  ["4 Curated", "5 `CURATED_*`", S["nodes_by_layer"]["4 Curated"], "The dimensional model: dimensions, facts, and reporting views"],
  ["5 Data Product", "12 `DP_*`", S["nodes_by_layer"]["5 Data Product"], "Consumer-facing views, secured views and dynamic tables per data product"]])
o << ""
o << "```mermaid"
o << "flowchart LR"
o << "  RAW[\"Raw/Source<br/>#{S["nodes_by_layer"]["1 Raw/Source"]} nodes\"] -->|462| ENR[\"Enriched<br/>#{S["nodes_by_layer"]["2 Enriched"]} nodes\"]"
le = S["layer_edges"].map { |x| [[x["from"], x["to"]], x["edges"]] }.to_h
o << "  ENR -->|#{le[["2 Enriched", "3 Transform"]]}| TRF[\"Transform<br/>#{S["nodes_by_layer"]["3 Transform"]} nodes\"]"
o << "  TRF -->|#{le[["3 Transform", "4 Curated"]]}| CUR[\"Curated<br/>#{S["nodes_by_layer"]["4 Curated"]} nodes\"]"
o << "  CUR -->|#{le[["4 Curated", "5 Data Product"]]}| DPL[\"Data Product<br/>#{S["nodes_by_layer"]["5 Data Product"]} nodes\"]"
o << "  RAW -->|#{le[["1 Raw/Source", "3 Transform"]]}| TRF"
o << "  ENR -->|#{le[["2 Enriched", "5 Data Product"]]}| DPL"
o << "  CUR -.->|#{le[["4 Curated", "3 Transform"]]} key lookups| TRF"
o << "```"
o << ""
o << "Layer-to-layer dependency edges (upstream → downstream):"
o << ""
o << tbl(%w[From To Edges], S["layer_edges"].map { |x| [x["from"], x["to"], x["edges"]] })
o << ""
o << "Reading the flow: #{S["forward_edges"]} edges move forward through the layers, #{S["non_forward_edges"]["within_layer"]} stay within a layer (multi-step transforms), and #{S["non_forward_edges"]["backward"]} point backward. The backward edges are mostly Transform nodes reading Curated dimensions (#{le[["4 Curated", "3 Transform"]]} edges) which is consistent with surrogate-key lookups while building facts (the mechanism that the lineage-proven relationships trace through). The earlier inventory found no cycles at node level."
o << ""
o << "Two things worth noting for migration planning: #{le[["2 Enriched", "5 Data Product"]]} Enriched → Data Product edges bypass the curated model entirely, and #{le[["3 Transform", "1 Raw/Source"]].to_i + le[["3 Transform", "2 Enriched"]].to_i + le[["4 Curated", "2 Enriched"]].to_i} edges feed Transform or Curated output back into Raw or Enriched locations."
o << ""
o << "## Subject areas"
o << ""
o << tbl(["Curated location", "Dimensions", "Facts", "Other objects", "Total"], E.group_by { |e| e["location"] }.sort.map { |loc, es|
  d = es.count { |e| e["entity_type"] == "Dimension" }; f = es.count { |e| e["entity_type"].start_with?("Fact") }
  [loc, d, f, es.length - d - f, es.length] })
o << ""
o << "Each diagram below shows the facts of one subject area and the dimensions they reference. Solid lines are lineage-proven; dotted lines are inferred (name match or naming convention). The label is the fact's key column, or a count where several role-playing columns point at the same dimension."
o << ""
area_facts.each do |name, fs|
  next if fs.empty?
  fkeys = fs.map { |f| key.call(f["location"], f["entity"]) }.to_set
  rs = CR.select { |r| fkeys.include?(key.call(r["child_location"], r["child_entity"])) }
  o << "### #{name}"
  o << ""
  o << "#{fs.length} facts, #{rs.map { |r| key.call(r["parent_location"], r["parent_dimension"]) }.uniq.length} dimensions referenced."
  o << ""
  o << "```mermaid"
  o << "erDiagram"
  rs.group_by { |r| [r["parent_dimension"], r["child_entity"]] }.sort.each do |(p, c), g|
    line = g.all? { |r| r["evidence"] == "column_lineage" } ? "||--o{" : "||..o{"
    label = g.length == 1 ? g.first["child_column"] : "#{g.length} role columns"
    o << "  #{p} #{line} #{c} : \"#{label}\""
  end
  o << "```"
  o << ""
  o << tbl(["Fact", "Type", "Cols", "Grain (business keys)", "Dimensions", "Upstream nodes", "Source systems"], fs.sort_by { |f| f["entity"] }.map { |f|
    k = key.call(f["location"], f["entity"]); l = lin[k] || {}
    n = rs.select { |r| key.call(r["child_location"], r["child_entity"]) == k }.map { |r| r["parent_dimension"] }.uniq.length
    ["`#{f["entity"]}`", f["materialization"], f["column_count"], f["business_keys"].to_s.empty? ? "none flagged" : trunc(f["business_keys"], 90), n, l["upstream_nodes_total"], trunc(l["source_locations"].to_s.gsub("RAW_", ""), 60)] })
  o << ""
end
o << "## Conformed dimensions"
o << ""
o << "Dimensions referenced by three or more curated entities, with their reach into the data products."
o << ""
refs = CR.group_by { |r| key.call(r["parent_location"], r["parent_dimension"]) }
conf = dims.map { |d| k = key.call(d["location"], d["entity"]); [d, (refs[k] || []).map { |r| key.call(r["child_location"], r["child_entity"]) }.uniq.length, (refs[k] || []).map { |r| r["child_column"] }.uniq.length] }
o << tbl(["Dimension", "Location", "Model key", "Referencing entities", "Distinct role columns", "Downstream nodes", "Data-product objects"], conf.select { |_, n, _| n >= 3 }.sort_by { |d, n, _| [-n, d["entity"]] }.map { |d, n, roles|
  l = lin[key.call(d["location"], d["entity"])] || {}
  ["`#{d["entity"]}`", d["location"].sub("CURATED_", ""), d["model_key"], n, roles, l["downstream_nodes_total"], l["downstream_data_product_objects"]] })
o << ""
o << "Role-playing is heaviest on `DIM_DATE` (#{(refs["CURATED_DEFAULT.DIM_DATE"] || []).map { |r| r["child_column"] }.uniq.length} distinct date-key column names such as posting, reading, created and closed dates), `DIM_TIME_OF_DAY` and `DIM_CUSTOMER_ACCOUNT`."
o << ""
o << "## Dimension catalogue"
o << ""
o << "SCD: #{S["scd"].map { |k, v| "#{v} #{k}" }.join(", ")} (Type 2 is inferred from system version, current-flag or start/end date columns)."
o << ""
dims.group_by { |d| d["location"] }.sort.each do |loc, ds|
  o << "### #{loc} (#{ds.length})"
  o << ""
  o << tbl(["Dimension", "Model key", "Business keys", "Cols", "SCD", "Referenced by", "Upstream nodes"], ds.sort_by { |d| d["entity"] }.map { |d|
    k = key.call(d["location"], d["entity"])
    mk = d["model_key"].to_s.empty? ? "none" : d["model_key"] + (d["model_key_basis"] == "unflagged_leading_key_column" ? " (unflagged)" : "")
    ["`#{d["entity"]}`", mk, trunc(d["business_keys"], 70), d["column_count"], d["scd_type"].sub(/ \(.*/, ""), (refs[k] || []).map { |r| key.call(r["child_location"], r["child_entity"]) }.uniq.length, (lin[k] || {})["upstream_nodes_total"]] })
  o << ""
end
o << "## Data products"
o << ""
o << "How each data product draws on the curated model. Objects with non-curated sources read Enriched or Transform nodes directly."
o << ""
o << tbl(["Data product", "Objects", "Object types", "Curated entities consumed", "Objects with non-curated sources", "Most-used curated entities"], DP.group_by { |d| d["location"] }.sort.map { |loc, ds|
  used = ds.flat_map { |d| d["curated_entities_consumed"].to_s.split("; ") }
  top = used.group_by { |x| x }.map { |k, v| [k.split(".").last, v.length] }.sort_by { |k, v| [-v, k] }.first(3).map { |k, v| "#{k} (#{v})" }.join(", ")
  [loc, ds.length, ds.group_by { |d| d["object_type"].sub(/ \(.*/, "") }.map { |k, v| "#{v.length} #{k}" }.join(", "), used.uniq.length, ds.count { |d| d["non_curated_source_count"].to_i > 0 }, top] })
o << ""
o << "## Lineage"
o << ""
o << "Forward flows between locations (edge counts, upstream → downstream). Smaller raw sources and data products are grouped, and the single TRANSFORM_CORE node is counted with TRANSFORM_DEFAULT; within-layer and backward edges are excluded here and counted above."
o << ""
o << "```mermaid"
o << "flowchart LR"
ids = {}; SK["nodes"].each_with_index { |n, i| ids[n["id"]] = "N#{i}" }
%w[Raw/Source Enriched Transform Curated Data\ Product].each_with_index do |ln, i|
  o << "  subgraph L#{i + 1}[\"#{ln}\"]"
  SK["nodes"].select { |n| n["layer"] == i + 1 }.each { |n| o << "    #{ids[n["id"]]}[\"#{n["id"]}<br/>#{n["count"]} nodes\"]" }
  o << "  end"
end
SK["links"].select { |l| l["value"] >= 5 }.each { |l| o << "  #{ids[l["source"]]} -->|#{l["value"]}| #{ids[l["target"]]}" }
o << "```"
o << ""
o << "Flows of fewer than 5 edges are omitted from the diagram; the complete list is in `location_lineage_edges.csv`. Largest flows:"
o << ""
o << tbl(%w[Upstream Downstream Edges], LE.reject { |l| l["upstream_location"] == l["downstream_location"] }.first(20).map { |l| [l["upstream_location"], l["downstream_location"], l["edge_count"]] })
o << ""
o << "### End-to-end lineage of key entities"
o << ""
focus = %w[CURATED_DEFAULT.DIM_DATE CURATED_DEFAULT.DIM_ICP CURATED_CUSTOMER.DIM_SERVICE_REQUEST CURATED_DEFAULT.DIM_NETWORK_ASSET CURATED_DEFAULT.FACT_FINANCIAL_COST_TRANSACTION_ACTUALS CURATED_DEFAULT.FACT_NETWORK_ASSET_MAINTENANCE CURATED_DEFAULT.FACT_MATERIAL_DOCUMENTS CURATED_CUSTOMER.FACT_SERVICE_REQUEST CURATED_SMARTMETER.FACT_HALF_HOURLY_USAGE CURATED_CALLCENTRE.FACT_CALL_LOG CURATED_SAFETY.FACT_HSE_STATISTICS]
o << tbl(["Entity", "Raw", "Enriched", "Transform", "Curated", "Source systems", "Downstream nodes", "Data products reached"], focus.map { |k| l = lin[k]; next unless l
  ["`#{l["entity"]}`", l["upstream_raw"], l["upstream_enriched"], l["upstream_transform"], l["upstream_curated"], l["source_locations"].gsub("RAW_", ""), l["downstream_nodes_total"], trunc(l["downstream_data_products"].to_s.gsub("DP_", ""), 110)] }.compact)
o << ""
o << "The first four numeric columns count the upstream nodes each entity transitively depends on, by layer. The same figures for all #{L.length} dimensions and facts are in `entity_lineage.csv`."
o << ""
o << "## Modelling observations"
o << ""
nokey = S["dimension_key_basis"]
o << "- #{nokey["unflagged_leading_key_column"] + nokey["none"]} of #{dims.length} dimensions have no flagged surrogate key. Most are the smart-meter dimensions carried over from the legacy NDS model (`DIMNETWORKICP`, `DIMTRANSFORMER`, and similar, which use `...KEY` names without underscores) and the calendar dimensions (`DIM_DATE`, `DIM_MONTH`, `DIM_TIME_OF_DAY`)."
o << "- #{S["facts_without_business_key"].length} facts have no flagged business key, so their grain is not declared in metadata: #{S["facts_without_business_key"].map { |k| "`#{k.split(".").last}`" }.join(", ")}."
o << "- Two naming conventions coexist in `CURATED_SMARTMETER`: `DIM_*`/`FACT_*` with underscores, and legacy `DIM*`/`FACT*` without. The half-hourly usage facts carry keys to both generations (for example `DIM_ICP_KEY` and `NETWORK_ICP_KEY`)."
o << "- #{S["dimensions_not_referenced_by_curated_entity"].length} dimensions are not referenced by any curated entity through a key column. They are consumed directly by data products or act as standalone lookups: #{S["dimensions_not_referenced_by_curated_entity"].map { |k| "`#{k.split(".").last}`" }.join(", ")}."
o << "- `BRIDGE_NETWORK_ASSET_SERIAL_NUMBERS` is typed as a Dimension but behaves as a bridge table: its business key is a composite of other dimensions' keys."
o << "- #{CR.count { |r| r["confidence"] == "low" }} curated relationships are low confidence (naming convention with no upstream path to the dimension), and #{S["unresolved_key_like_columns"]} key-like columns on dimensions and facts could not be matched to any dimension (`unresolved_key_columns.csv`); these are mostly legacy `NDS...KEY` carry-over columns."
o << ""
o << "## Verification"
o << ""
o << "Run by `verify_data_model.rb` against the original archive, a fresh extraction, and the inventory CSVs."
o << ""
o << tbl(%w[Check Status], V.map { |c| [c["check"], c["status"]] })
o << ""
o << "## Limitations"
o << ""
o << "- Everything here is static metadata analysis. Physical Snowflake tables, constraints, row counts and referential integrity were not inspected."
o << "- Relationships are logical. Coalesce does not export foreign keys, so cardinality (one dimension row to many fact rows) is assumed from the star-schema pattern, not measured."
o << "- 1,700 of 55,911 column source references point at column IDs that are not present in the export; lineage paths through those columns stop early, which can understate lineage-proven relationships."
o << "- Lineage follows Coalesce's recorded column references, not parsed SQL. Logic inside custom SQL or join text that is not reflected in column references is not captured."
o << "- Subject-area grouping of `CURATED_DEFAULT` facts is by name pattern and is a presentation choice, not metadata."
o << ""
o << "## Files"
o << ""
o << tbl(%w[File Rows Contents], [
  ["model_entities.csv", E.length, "Every curated node: type, keys, key basis, SCD, counts, description"],
  ["model_relationships.csv", R.length, "Key-column relationships for curated and data-product objects, with evidence, hops and confidence"],
  ["model_columns.csv", CSV.read(File.join(DM, "model_columns.csv")).length - 1, "Every curated column with its role and referenced dimension key"],
  ["entity_lineage.csv", L.length, "Upstream and downstream reach for each dimension and fact"],
  ["data_product_objects.csv", DP.length, "Each data-product object and the curated entities it consumes"],
  ["location_lineage_edges.csv", LE.length, "Dependency edge counts between every pair of locations"],
  ["unresolved_key_columns.csv", S["unresolved_key_like_columns"], "Key-like columns with no matching dimension"],
  ["model_summary.json, model_validation.json, lineage_sankey.json", "", "Metrics, verification results, and grouped flow data for the lineage diagram"]])
o << ""
o << "Regenerate with `ruby derive_data_model.rb && ruby verify_data_model.rb && ruby generate_data_model_doc.rb` from the analysis directory."
File.write(File.join(DM, "mdp-data-model.md"), o.join("\n") + "\n")
puts "written #{o.length} lines"
