# Project installation and implementation guide

This is a staged setup guide. Complete and validate one stage before moving to the next.

## Stage 0 — Prepare the repository

- Extract this repository ZIP.
- Review `.gitignore`.
- Keep `.env`, ADC credentials, service-account keys and data files out of Git.
- Create a GitHub repository and push the source tree after reviewing secrets.

## Stage 1 — SQL Server and data generation

1. Install SQL Server Developer Edition and SSMS on Windows.
2. Install ODBC Driver 18 for SQL Server and Python.
3. Follow [data-generation setup](../data-generation/README.md).
4. Confirm SQL Server service and TCP/IP configuration.
5. Run schema creation and a 1 GB pilot.
6. Validate 40 business tables, relationships and generator audit rows.

## Stage 2 — Docker and Airflow ETL

1. Install Docker Desktop and enable Linux containers.
2. Follow [Airflow ETL setup](../airflow-etl/README.md).
3. Copy `.env.example` to `.env` and set local values.
4. Build the Airflow image and start the stack.
5. Create the four SQL Server Airflow connections.
6. Configure local ADC and `google_cloud_default`.
7. Run metadata setup and seed scripts in each of the four source databases.
8. Run the OMS DAG first and validate GCS Bronze objects and source audit/watermark rows.

## Stage 3 — GCP resources

Follow [GCP infrastructure setup](../gcp-infrastructure/README.md):
- GCP project and API enablement.
- GCS bucket in the selected region.
- Local ADC for development.
- Dedicated workload service accounts and least-privilege IAM.

## Stage 4 — Dataproc and Silver

Follow [Dataproc Silver plan](../dataproc-silver/README.md). Create a small cluster, verify Spark can read Bronze, and implement the Delta Lake transformations. Do not scale until a small Delta table can be read and validated.

## Stage 5 — BigQuery Gold

Follow [BigQuery Gold plan](../bigquery-gold/README.md). Create a BigLake external staging table over a supported Silver Delta table. Then implement native dimensions, facts, SCD and aggregations.

## Stage 6 — Metabase

Follow [Metabase setup](../metabase/README.md), connect to BigQuery Gold and build dashboards.

## Pilot and scale

Start at 1 GB. Measure actual output size, Spark runtime, BigQuery bytes processed and GCS storage. Increase to 5 GB, 10 GB and larger only after cost and correctness checks.
