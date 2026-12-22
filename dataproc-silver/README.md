# Dataproc and Silver layer

This stage is planned for implementation after SQL Server → GCS Bronze is validated.

## Architecture diagram

![Dataproc Silver processing](architecture/silver-processing.png)

[Mermaid source](architecture/silver-processing.mmd)

## Responsibilities

- Read Bronze Parquet from GCS.
- Apply schema and data-quality checks.
- Deduplicate using each table's business primary key and latest `updated_at`.
- Standardize types, timestamps, status values and monetary fields.
- Apply domain-specific joins only where needed.
- Write curated Silver Delta Lake tables to GCS.
- Preserve Delta transaction logs and validate the active table snapshot.

## Suggested project structure

```text
dataproc-silver/
├── notebooks/
│   ├── 01_orders_cleaning.ipynb
│   ├── 02_payments_cleaning.ipynb
│   ├── 03_warehouse_cleaning.ipynb
│   └── 04_logistics_cleaning.ipynb
├── jobs/
├── transformations/
├── data_quality/
└── delta_config/
```

The notebooks are not yet implemented. They will be authored and tested against the actual Bronze sample data in a later stage.

## Cluster setup checklist

1. Enable the Dataproc API.
2. Select `asia-south1` and a zone.
3. Choose a small cluster for the 1 GB pilot.
4. Attach a dedicated runtime service account.
5. Grant read access to Bronze and write access to Silver.
6. Configure Spark and Delta Lake versions that are mutually compatible.
7. Run a small read-transform-write job.
8. Verify the Delta transaction log and current table snapshot.
9. Delete the cluster after the test to avoid idle compute charges.

## Delta Lake compatibility

BigQuery BigLake Delta Lake external tables require supported Delta Lake table features and a compatible integration configuration. Validate a small table first. Do not assume every Delta feature, protocol version or column type is supported. BigLake external tables are read-only from BigQuery; perform writes/merges to Delta through Spark, not BigQuery.

## Initial quality checks

- Primary-key null and duplicate checks.
- Watermark null checks.
- Record counts by source table and load date.
- Latest `updated_at` per business key.
- Referential consistency checks across shared IDs.
- Monetary totals and reconciliation checks where applicable.
