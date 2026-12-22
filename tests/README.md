# Testing and reconciliation

Testing is staged. The repository includes the plan; automated end-to-end tests will be added as each downstream component is implemented.

## Source / generator tests
- Four database schemas exist.
- Expected 40 business tables exist.
- Primary keys are unique and non-null.
- Shared IDs are consistent across source domains.
- Generator run metadata and table audit rows are populated.

## Airflow ETL tests
- Four SQL Server connections pass a simple query.
- GCP connection can access the configured bucket.
- A small extract creates readable Parquet objects.
- Object verification succeeds before watermark advancement.
- Failed tables retain their previous watermark.
- Retry does not duplicate the same deterministic object path.
- Schema fingerprint changes are detected.

## Silver tests
- No duplicate business keys after deduplication.
- Watermark and audit columns are present.
- Null/type/status validation rules pass.
- Delta snapshot and transaction log are valid.

## Gold tests
- Dimension business keys and surrogate keys are valid.
- SCD Type 2 intervals do not overlap for the same business key.
- Exactly one current row exists per applicable business key.
- Fact foreign keys resolve to the correct dimension versions.
- Source-to-Gold counts and financial totals reconcile within documented rules.
