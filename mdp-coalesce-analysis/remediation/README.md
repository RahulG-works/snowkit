# MDP remediation working folder

- `MDP_Remediation_Pack_Summary.md`: summary of points 1 to 5, how to run, corrections and limitations.
- `06-dagster-migration/MDP_Coalesce_to_Dagster_Migration_Guidelines.md`: migration guidelines and checklist.
- `01-retention` to `06-dagster-migration`: one pack per recommendation, each with its own `README.md`.
- `gen01.rb` to `gen06.rb`, `lib.rb`, `resolve.rb`, `checks.rb`, `checks_ret.rb`, `gen_common.rb`, `fk_map.csv`: generators. They read the extracted export and write only into this folder.
- `scratch`: exploration, recount and test scripts.

Nothing here modifies the Coalesce repository or Snowflake.
