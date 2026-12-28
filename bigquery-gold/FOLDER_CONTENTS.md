# BigQuery Gold folder contents

- `README.md` — complete beginner guide, architecture, API setup, two connection-creation methods (BigQuery Explorer UI and BigQuery Studio SQL), GCS Silver bucket IAM, connection smoke test, SQL execution order, troubleshooting and dashboard plan.
- `01_create_biglake_external_tables.sql` — original external-table SQL (renamed only).
- `02_create_gold_table_structures.sql` — original Gold DDL SQL (renamed only).
- `03_initial_load_and_incremental_merge.sql` — original Gold MERGE SQL (renamed only).
- `04_cross_table_business_analysis.sql` — new 14-query cross-table business analysis pack.
- `05_gold_validation_checks.sql` — new post-load validation SQL.
- `architecture/` — original architecture diagram and Mermaid source.
- `er-diagrams/` — one complete 38-table Gold ERD, seven dashboard-specific Gold ERDs, four source database ERDs and one integrated source overview. Each diagram is provided as PNG, SVG and editable Mermaid source.
- `create_connection_bq.png` — existing BigQuery connection screenshot.

Execution order: 01 -> 02 -> 03 -> 05 -> 04.
