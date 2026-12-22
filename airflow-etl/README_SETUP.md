# E-commerce incremental Airflow pipelines

## Files
Copy all six `.py` files into the same Airflow `dags/` directory:
- `ecommerce_pipeline_common.py` (shared extraction/upload logic)
- `ecommerce_oms_pipeline.py`
- `ecommerce_payment_pipeline.py`
- `ecommerce_warehouse_pipeline.py`
- `ecommerce_logistics_pipeline.py`
- `ecommerce_etl_monitoring.py`

## Airflow Connections
Create four Microsoft SQL Server connections:
- `ecommerce_oms_sql` -> database `ecommerce_oms_db`
- `ecommerce_payment_sql` -> database `ecommerce_payment_db`
- `ecommerce_warehouse_sql` -> database `ecommerce_warehouse_db`
- `ecommerce_logistics_sql` -> database `ecommerce_logistics_db`

For each: host `host.docker.internal`, port `1433`, SQL login/password, database as above. Configure the connection for the Microsoft SQL Server provider. Test `SELECT 1` in Airflow.

GCP connection:
- `google_cloud_default` using the ADC setup already configured.

## Environment variables
Set these on all Airflow components (at least worker and scheduler):
- `ECOMMERCE_GCS_BUCKET=your-real-bucket-name`
- `ECOMMERCE_GCP_CONN_ID=google_cloud_default`
- `ECOMMERCE_OMS_MSSQL_CONN_ID=ecommerce_oms_sql`
- `ECOMMERCE_PAYMENT_MSSQL_CONN_ID=ecommerce_payment_sql`
- `ECOMMERCE_WAREHOUSE_MSSQL_CONN_ID=ecommerce_warehouse_sql`
- `ECOMMERCE_LOGISTICS_MSSQL_CONN_ID=ecommerce_logistics_sql`
- `ECOMMERCE_EXTRACT_CHUNK_SIZE=100000` (adjust down if worker memory is limited)
- `ECOMMERCE_WATERMARK_OVERLAP_MINUTES=5`
- `ECOMMERCE_ALERT_EMAILS=team@example.com,owner@example.com` (real addresses only)

Configure Airflow SMTP settings before expecting email alerts.

## Python packages
The Airflow image must include compatible versions of:
- `apache-airflow-providers-microsoft-mssql`
- `apache-airflow-providers-google`
- `pandas`
- `pyarrow`

Install providers using constraints matching the exact Airflow version and Python version in your image. Rebuild/recreate containers after changing the image.

## Behaviour
- Each pipeline reads its table list from `dbo.etl_table_watermarks`; it does not hardcode the table list.
- It reads rows where `updated_at > previous_watermark - overlap` and `updated_at <= fixed_upper_watermark`.
- It writes Snappy Parquet files to:
  `bronze/<db_folder>/<table>/load_date=YYYY-MM-DD/window=<start>_<end>/part-xxxxx.parquet`
- Each uploaded object is checked in GCS before advancing that table's watermark.
- A failed table retains its old watermark; successful tables are checkpointed. The next run therefore reprocesses failed tables and skips unchanged tables.
- Re-running the same Airflow task for the same run/window overwrites the deterministic object names rather than creating new filenames.
- Schema fingerprint changes fail that table before extraction and preserve its watermark; inspect the error, update/approve the schema handling, then clear that table's failed state / allow the next run to retry.
- The overlap window intentionally re-reads a small number of recent rows. This avoids timestamp boundary loss but can create duplicate logical records across different windows in Bronze. Deduplicate downstream using the table primary key and latest `updated_at`.
- Hard deletes are not captured by a timestamp watermark. Use SQL Server CDC or soft-delete columns if deletes must flow to the lake.
- Tables with no `updated_at` or no SELECT permission fail with an audit record.
- The monitoring DAG runs every 15 minutes and checks failures in the previous 24 hours. Email requires SMTP and `ECOMMERCE_ALERT_EMAILS`.

## Important validation
1. Run your four source schema scripts.
2. Run the metadata setup SQL script.
3. Confirm the four metadata tables exist and are seeded.
4. Create/test all four Airflow SQL connections and the GCP connection.
5. Set the bucket environment variable.
6. Copy the six Python files into dags/ and restart/recreate Airflow.
7. Run the OMS DAG first with a small dataset. Check GCS objects and the watermark/audit rows before enabling the other pipelines.

This is a code template grounded in the uploaded schemas and metadata-table layout. Test with a small run before production-sized ingestion.
