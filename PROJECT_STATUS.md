# Project status

## Integrated from the uploaded archives
- SQL Server schema scripts for four source databases.
- Python generator modules, configuration, main entry point and loaders.
- Airflow 3.4.0 Docker Compose and custom Dockerfile.
- Four domain ETL DAGs, shared extraction/upload module and monitoring DAG.
- User-uploaded table relationship diagram.

## Added while preparing this repository
- Project architecture and navigation documentation.
- Sanitized `.env.example` and `.gitignore`.
- GCP ADC / service-account / GCS setup guide.
- Windows-to-Docker SQL Server troubleshooting guide.
- Airflow ETL metadata DDL and table-seed SQL templates (because the uploaded Airflow README referred to a metadata setup script that was not included in the archive).
- Dataproc/Silver, BigQuery/Gold, Metabase and testing implementation plans.

## Not yet implemented or end-to-end validated
- Dataproc cluster deployment scripts.
- PySpark Silver notebooks and Delta writes.
- BigLake external Delta table creation tested against a real GCS Delta table.
- BigQuery Gold dimension/fact/SCD SQL.
- Metabase dashboard exports.
- Full end-to-end test against the user's GCP project and SQL Server instance.

These are planned next steps, not completed features.
