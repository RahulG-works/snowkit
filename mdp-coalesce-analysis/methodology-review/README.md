# MDP Methodology Verification Evidence

Run from the unpacked review folder. The program reads the original analysis folder and writes only to the review folder and an automatically removed temporary extraction. Use a fresh copy of the review folder to preserve the supplied results. Ruby 2.6 with the standard libraries and unzip was used for this review.

```bash
ruby audit.rb "$HOME/Perplexity/snowkit-analysis" && ruby check.rb
```

The argument must contain these existing inputs. They are not changed or redistributed here.

- `mdp-coalesce-repo-main.zip`: source with the SHA-256 in the report.
- `methodology-assessment/mdp-methodology-assessment.md`: original ratings and report hash.
- `data-model/model_relationships.csv`: previous candidate mappings, not ground truth.
- `independent-model-review/conflicts.csv`: seven revisions checked against the ZIP.

## Reading the output

- **retention.csv:** filter reference_status to "not matched locally". An empty global_matches cell means neither step-plus-column identifier pair was found anywhere in the parsed nodes. A nonempty cell identifies an external target. Semicolons separate multiple matches. No policy means no item in the checked field, not a finding of noncompliance.
- **fact_review.csv:** key flags, daily and broader calendar indicators, date-like names and full descriptions for human grain review.
- **fact_mappings.csv:** inferred parent per column after corrections. The original basis label is retained. A false upstream value can reflect a computed key.
- **current.csv:** declared parent counts and literal flag mentions in join SQL. This is not an evaluation of every filter or the source data.
- **score_review.csv:** 30 reviewer decisions extracted from the Markdown table. Scores are judgement calls, not calculations from metadata.
- **results.json:** counters and selected template and expression checks. For compact arrays, use the corresponding assignment in audit.rb as the field definition. Layer order is Raw, Enriched, Transform, Curated, Data Product. The second ancestry run stops at intermediate Curated objects.

The original score extraction depends on the assessed Markdown structure. The checks compare original criterion values with the verification report, confirm the revised totals and reconcile the CSV counts. No Snowflake access is required. Treat these files as internal metadata.
