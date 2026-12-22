# End-to-end architecture

This repository implements the following project flow. **Airflow is the ETL component for SQL Server → GCS Bronze. It is not the orchestrator for the entire platform.**

```mermaid
flowchart TD
    SQL[(SQL Server<br/>OMS · Payment · Warehouse · Logistics)]
    AF[Docker + Apache Airflow 3.4<br/>Extract · Incremental load · Parquet]
    BR[(GCS Bronze<br/>Raw Parquet)]
    DP[Dataproc<br/>PySpark]
    SI[(GCS Silver<br/>Delta Lake)]
    ST[BigLake external staging<br/>Delta Lake external tables]
    GO[(BigQuery Gold<br/>Native dimensions and facts)]
    MB[Metabase dashboards]

    SQL --> AF --> BR --> DP --> SI --> ST --> GO --> MB
```

## Responsibilities

| Stage | Service / technology | Responsibility |
|---|---|---|
| Source | SQL Server Developer Edition | Four related source databases |
| ETL | Docker + Apache Airflow 3.4 | Extract source tables, track watermarks, write Parquet, upload to GCS |
| Bronze | Google Cloud Storage | Preserve raw source extracts as Parquet |
| Processing | Dataproc + PySpark | Clean, validate, deduplicate and standardize data |
| Silver | GCS + Delta Lake | Curated Delta tables with transaction logs |
| Staging | BigLake external tables | Query Silver Delta snapshots without making a second staging copy |
| Gold | BigQuery native tables | Dimensional modelling, SCD, facts and aggregations |
| BI | Metabase | Business dashboards |

## Navigation

- [Data generation and source schemas](../data-generation/README.md)
- [Airflow ETL and Docker](../airflow-etl/README.md)
- [GCP, IAM and GCS setup](../gcp-infrastructure/README.md)
- [Dataproc and Silver](../dataproc-silver/README.md)
- [BigQuery Gold](../bigquery-gold/README.md)
- [Metabase](../metabase/README.md)

## Design decisions

1. Start with a small pilot (1 GB) and validate each stage before scaling.
2. Bronze uses Parquet; Silver uses Delta Lake.
3. BigLake external tables expose Silver Delta tables to BigQuery, subject to supported Delta features and version compatibility.
4. Gold fact and dimension tables are native BigQuery tables.
5. Gold transformations use BigQuery SQL. A second PySpark Gold layer is not planned unless a specific requirement justifies it.
6. Airflow only handles source extraction and Bronze ingestion in this design. Dataproc and BigQuery execution can be submitted/run independently during the initial implementation.
7. Region target: `asia-south1` (Mumbai), subject to service availability and actual project configuration.
