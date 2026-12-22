# E-commerce Data Engineering on GCP

A hands-on data engineering project that simulates a multi-domain e-commerce marketplace and migrates data from SQL Server into a GCP lakehouse and analytics platform.

**Project pipeline:** SQL Server → Docker/Airflow ETL → GCS Bronze (Parquet) → Dataproc/PySpark → GCS Silver (Delta Lake) → BigLake external staging → BigQuery Gold (facts, dimensions, SCD) → Metabase.

> Airflow is used as the ETL tool for SQL Server-to-Bronze ingestion. It is not used as the overall orchestrator for every downstream service.

## Architecture

![End-to-end architecture](docs/architecture.png)

[Open the architecture source (Mermaid)](docs/architecture.mmd) · [Detailed architecture and navigation](docs/architecture.md)

## Installation

Start with the [staged installation guide](docs/installation-guide.md).

## Project goals

- Generate realistic, linked synthetic e-commerce data across four SQL Server databases.
- Maintain consistent business identifiers such as `order_id`, `product_id`, `seller_id`, `shipment_id` and payment references across domains.
- Support initial and incremental data generation and extraction.
- Track extraction progress with watermarks, metadata and audit tables.
- Land source extracts in GCS Bronze as Parquet.
- Clean and standardize data using PySpark on Dataproc.
- Store curated Silver data as Delta Lake tables in GCS.
- Expose Silver Delta tables through BigLake external staging tables.
- Build BigQuery Gold fact and dimension tables, including SCD Type 1 and Type 2.
- Build Metabase dashboards for orders, payments, refunds, logistics, inventory and seller settlements.
- Start small and scale only after measuring performance and cost.

## Repository navigation

| Area | What it contains | Quick link |
|---|---|---|
| Data generation | Existing Python generator, SQL schemas, run instructions and table map | [data-generation](data-generation/README.md) |
| Airflow ETL | Existing Airflow 3.4 DAGs, Docker setup, SQL Server and GCP connections | [airflow-etl](airflow-etl/README.md) |
| GCP infrastructure | GCS, ADC, service accounts, IAM and CLI setup | [gcp-infrastructure](gcp-infrastructure/README.md) |
| Dataproc Silver | Cluster setup, Delta configuration and PySpark notebook plan | [dataproc-silver](dataproc-silver/README.md) |
| BigQuery Gold | BigLake external staging, dimensions, facts, SCD and aggregations | [bigquery-gold](bigquery-gold/README.md) |
| Metabase | Connection and dashboard plan | [metabase](metabase/README.md) |
| Tests | Source, data-quality and reconciliation test plan | [tests](tests/README.md) |

## Source databases and business tables

The generator package defines **40 business tables** across four databases:

| Database | Business tables |
|---|---:|
| `ecommerce_oms_db` | 11 |
| `ecommerce_payment_db` | 14 |
| `ecommerce_warehouse_db` | 7 |
| `ecommerce_logistics_db` | 8 |
| **Total** | **40** |

The OMS database additionally contains generator-control metadata tables. The Airflow ETL design uses separate ETL watermark, pipeline-run and audit metadata tables in each source database.

See the [40-table inventory](data-generation/README.md#40-business-table-inventory) and [uploaded relationship diagram](data-generation/architecture/table-relationships-uploaded.webp).

## Current implementation status

| Component | Status |
|---|---|
| SQL Server schemas and 40-table generator | Existing code integrated from the uploaded generator ZIP; validate on your SQL Server |
| Airflow 3.4 Docker project and four domain DAGs | Existing code integrated from the uploaded Airflow ZIP; local setup still requires environment-specific values |
| GCS Bronze ingestion | Implemented in the uploaded Airflow common module; requires configured connections, bucket and metadata tables |
| Dataproc Silver notebooks | Planned next implementation stage |
| Delta Lake / BigLake interoperability | Planned; validate compatibility with a small Delta table before scaling |
| BigQuery Gold fact/dimension/SCD SQL | Planned next implementation stage |
| Metabase dashboards | Planned next implementation stage |

This status distinction is intentional: a folder or design document is not represented as a tested implementation.

## Recommended build sequence

1. Run the generator with a 1 GB pilot.
2. Validate the four SQL Server databases and their 40 business tables.
3. Configure Docker networking so Airflow containers can reach SQL Server on Windows.
4. Configure local Google ADC and the Airflow GCP connection.
5. Create the four SQL Server Airflow connections and ETL metadata tables.
6. Run one domain DAG and verify Bronze Parquet objects and audit/watermark updates.
7. Create a small Dataproc cluster and develop Silver Delta transformations.
8. Create BigLake external staging tables over Silver Delta.
9. Build BigQuery Gold dimensions, facts, SCD Type 2 and aggregations.
10. Connect Metabase to BigQuery and build dashboards.

## Security

Never commit `.env`, passwords, service-account JSON keys, ADC files, private keys, local Airflow logs, generated datasets or local database files. Use `.env.example` for placeholders. Prefer attached service accounts for workloads running on GCP and least-privilege IAM.

## Disclaimer

This is a learning and portfolio project using synthetic data. It is not an implementation of any real marketplace's accounting or settlement policy. Validate all scripts against a development database and a small dataset before large runs.
