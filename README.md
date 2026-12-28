# E-commerce Data Engineering on Google Cloud

<p align="center">
  <strong>End-to-end synthetic e-commerce data platform</strong><br/>
  SQL Server · Apache Airflow · Google Cloud Storage · Dataproc · PySpark · Delta Lake · BigLake · BigQuery · Metabase
</p>

<p align="center">
  <em>A portfolio and learning project for building a multi-domain batch data platform, from operational source databases to business-facing analytics.</em>
</p>

---

## Project overview

This repository demonstrates how data from a multi-seller e-commerce marketplace can be generated, ingested, transformed, modelled and presented for analytics.

The simulated marketplace has four operational SQL Server databases:

- **OMS** — customers, sellers, products, orders and order lifecycle.
- **Payment** — gateway transactions, UTR references, refunds, bank statements, commissions and seller settlements.
- **Warehouse** — warehouses, inventory, stock movements and fulfilment.
- **Logistics** — carriers, shipments, delivery attempts, COD collection/remittance and reverse logistics.

A single customer order can touch all four systems. The project brings those related records into a common analytics platform so business users can investigate order performance, payment reconciliation, seller profitability, inventory, delivery and returns.

For a detailed explanation of the project, including the business problem, objectives, architecture, data flow, technologies, and implementation details, refer to:

👉 **[Read the Complete Project Overview](Project-Overview.md)**

### Business problems this project explores

| Business problem | Questions the platform is designed to answer |
|---|---|
| Fragmented operational data | Can an order be followed across OMS, payment, warehouse and logistics? |
| Payment reconciliation | Do order amounts, gateway transactions, UTRs and bank records agree? |
| Refund and cancellation control | Are refunds complete, delayed, duplicated or inconsistent with order events? |
| COD reconciliation | How much should a carrier collect, how much was collected, and how much was remitted? |
| Seller settlement and profitability | What remains payable after commissions, fees, taxes, refunds and adjustments? |
| Inventory and fulfilment | Was stock available, reserved, moved, picked and packed correctly? |
| Delivery performance | Which carriers have delays, failed attempts or return-to-origin events? |
| Data quality | Can nulls, duplicates, missing references, invalid statuses and amount mismatches be identified? |

The data is synthetic and intended for engineering practice. It does not represent a real marketplace's financial or settlement policy.

---

## End-to-end architecture

![End-to-end e-commerce data architecture](docs/architecture.png)

```mermaid
flowchart LR
    A["Four SQL Server databases<br/>OMS · Payment · Warehouse · Logistics"]
    B["Python synthetic data generator"]
    C["Apache Airflow 3.4<br/>Docker-based extraction"]
    D[("GCS Bronze<br/>Raw Parquet")]
    E["Dataproc + PySpark"]
    F[("GCS Silver<br/>Delta Lake")]
    G["BigLake external tables"]
    H[("BigQuery Gold<br/>Dimensions and facts")]
    I["Metabase dashboards"]

    B --> A
    A --> C --> D --> E --> F --> G --> H --> I
```

**Pipeline responsibility:** Airflow is used for SQL Server-to-GCS Bronze extraction and ingestion. Dataproc/PySpark handles Bronze-to-Silver transformations. BigQuery SQL builds and validates the Gold analytical model. Metabase connects to Gold for reporting. Airflow is not described as the orchestrator for every downstream GCP service.

### Data layers

| Layer | Technology | Purpose |
|---|---|---|
| Source | SQL Server | Four related operational databases |
| Ingestion | Apache Airflow 3.4 in Docker | Incremental extraction, Parquet creation, GCS upload and ingestion metadata |
| Bronze | Google Cloud Storage | Raw source-aligned Parquet files |
| Processing | Dataproc + PySpark | Validation, standardisation, deduplication and incremental processing |
| Silver | GCS + Delta Lake | Curated Delta tables and transaction logs |
| External access | BigLake | External access to supported Silver Delta tables |
| Gold | BigQuery | Native dimensional/fact model and business analysis |
| BI | Metabase | Dashboards, saved questions, filters and role-based access |

---

## Repository navigation

Use this table as the main entry point. Each folder has its own README or setup guide with implementation details.

| Area | What you'll find | Start here |
|---|---|---|
| **Data generation** | SQL Server schemas, Python generators, configuration, loaders, validation and data lifecycle notes | [`data-generation/README.md`](data-generation/README.md) |
| **Airflow ETL** | Airflow 3.4 Docker environment, DAGs, SQL Server/GCP connections, metadata SQL, monitoring and troubleshooting | [`airflow-etl/README.md`](airflow-etl/README.md) |
| **GCP infrastructure** | GCP project preparation, APIs, GCS, local ADC, service accounts and IAM guidance | [`gcp-infrastructure/README.md`](gcp-infrastructure/README.md) |
| **Dataproc Silver** | Four PySpark notebooks, cluster guidance, Spark concepts, Delta Lake and Silver processing | [`dataproc-silver/README.md`](dataproc-silver/README.md) |
| **BigQuery Gold** | BigLake external-table SQL, Gold DDL/load/analysis/validation SQL, dimensional model and ER diagrams | [`bigquery-gold/README.md`](bigquery-gold/README.md) |
| **Metabase** | BigQuery service account and IAM, Ubuntu/Docker deployment, database connection, users and dashboard operations | [`metabase/README.md`](metabase/README.md) |
| **Project documentation** | Business overview, end-to-end architecture, installation sequence and troubleshooting | [`docs/`](docs/) |
| **Tests** | Source validation, data-quality checks and reconciliation test plan | [`tests/README.md`](tests/README.md) |

### Recommended reading order

1. [Business overview](docs/README_Ecommerce_Project_Business_Overview.md) — understand the marketplace, business problems and use cases.
2. [Architecture](docs/architecture.md) — understand the responsibilities and data flow of each service.
3. [Installation guide](docs/installation-guide.md) — follow the staged build sequence.
4. [Data generation](data-generation/README.md) — create a small, relationally consistent source dataset.
5. [GCP infrastructure](gcp-infrastructure/README.md) — prepare project, APIs, bucket, identity and permissions.
6. [Airflow ETL](airflow-etl/README.md) — ingest SQL Server data into Bronze.
7. [Dataproc Silver](dataproc-silver/README.md) — process Bronze Parquet into Silver Delta tables.
8. [BigQuery Gold](bigquery-gold/README.md) — expose Silver data and build the Gold model.
9. [Metabase](metabase/README.md) — connect to Gold, configure access and create dashboards.
10. [Testing and reconciliation](tests/README.md) — validate each stage and compare source-to-target results.

---

## Source systems and data model

The generator documentation describes **40 business tables** across the four SQL Server databases:

| Source database | Business domain | Business tables |
|---|---|---:|
| `ecommerce_oms_db` | Customers, sellers, catalog and order lifecycle | 11 |
| `ecommerce_payment_db` | Payments, refunds, bank and seller finance | 14 |
| `ecommerce_warehouse_db` | Inventory and warehouse fulfilment | 7 |
| `ecommerce_logistics_db` | Shipments, delivery and COD operations | 8 |
| **Total** | | **40** |

The OMS database also contains generator/control metadata. ETL watermark, pipeline-run and audit metadata are separate operational tracking structures described in the Airflow documentation; they should not be counted as business-domain tables.

### Shared business identifiers

The project uses related business keys across source domains, including:

- `order_id`
- `order_item_id`
- `product_id`
- `seller_id`
- `customer_id`
- `payment_id`
- `shipment_id`

The generator and downstream transformations should preserve and validate these relationships. See the [source table relationship diagram](data-generation/architecture/table-relationships.png).

### Gold analytical model

The BigQuery folder documents **40 external/staging table definitions** and a **38-table native Gold model**. These are different layers and different counts:

- `ecommerce_external` exposes source-aligned Silver data through BigLake.
- `ecommerce_gold` contains the curated analytical model used by reporting.

Open the [complete 38-table Gold ERD](bigquery-gold/er-diagrams/gold_layer_38_tables_erd.png) or browse the [dashboard-specific ER diagrams](bigquery-gold/er-diagrams/).

---

## Key capabilities represented in the repository

### 1. Synthetic source data

- Four SQL Server schemas and corresponding Python generator modules.
- Business-linked data across orders, payments, inventory and logistics.
- Initial and incremental generation options documented in the generator guide.
- Bulk loading, database monitoring and business-data validation utilities.

### 2. Incremental Airflow ingestion

- Airflow 3.4 Docker Compose project.
- Separate DAGs for OMS, Payment, Warehouse and Logistics.
- Shared extraction/upload logic.
- Watermark and audit metadata SQL templates.
- Parquet landing in GCS Bronze and monitoring DAG.

### 3. Silver transformation

- Four domain-specific PySpark notebooks:
  - OMS
  - Payment
  - Warehouse
  - Logistics
- Dataproc cluster and Spark UI guidance.
- Delta Lake output design for GCS Silver.

### 4. BigQuery Gold warehouse

The five numbered SQL scripts provide the Gold workflow:

| SQL file | Purpose |
|---|---|
| [`01_create_biglake_external_tables.sql`](bigquery-gold/01_create_biglake_external_tables.sql) | Create BigLake external tables over Silver data |
| [`02_create_gold_table_structures.sql`](bigquery-gold/02_create_gold_table_structures.sql) | Create Gold dimensions, facts and related structures |
| [`03_initial_load_and_incremental_merge.sql`](bigquery-gold/03_initial_load_and_incremental_merge.sql) | Populate and incrementally maintain Gold tables |
| [`04_cross_table_business_analysis.sql`](bigquery-gold/04_cross_table_business_analysis.sql) | Cross-domain business analysis queries |
| [`05_gold_validation_checks.sql`](bigquery-gold/05_gold_validation_checks.sql) | Post-load and data-quality validation queries |

Review [`bigquery-gold/README.md`](bigquery-gold/README.md) before executing SQL. Confirm project ID, region, bucket, connection and dataset names against the resources in your own GCP project.

### 5. Metabase analytics

The Metabase folder contains separate guides for:

- GCP APIs, service account, IAM roles, organization policy and JSON key handling.
- Ubuntu Server preparation and Docker deployment.
- Connecting Metabase to BigQuery Gold.
- User/group permissions, dashboard operations, backups and troubleshooting.

Seven dashboard themes are documented as a build plan: Executive Overview; Payments & Reconciliation; Seller & Marketplace Performance; Product & Category Performance; Inventory & Warehouse Operations; Logistics & Delivery Performance; Returns, COD & Customer Experience.

---

## Prerequisites

Exact versions and resource sizes should be confirmed in the relevant stage guide before deployment.

| Area | Required tools / access |
|---|---|
| Local development | Windows or Linux workstation, Git and terminal/PowerShell |
| Source database | SQL Server Developer Edition or compatible SQL Server instance, SSMS, network/TCP access |
| Python generator | Python and packages listed in `data-generation/requirements.txt` |
| Airflow | Docker Engine/Desktop with Docker Compose support |
| Google Cloud | GCP project with billing configured for billable services and required APIs enabled |
| Storage and compute | GCS bucket; Dataproc resources when running Silver transformations |
| Warehouse | BigQuery datasets and BigLake connection configured as documented |
| BI | Ubuntu Server VM or another supported host, Docker Compose, Metabase and BigQuery access |

---

## Quick start: build in small validated stages

Do not start by generating the full target volume or provisioning large clusters. First prove the data and permissions at a small scale.

### Stage 1 — Generate and validate a pilot

1. Follow [`data-generation/README.md`](data-generation/README.md).
2. Create/verify the four existing source databases.
3. Generate a small pilot dataset (the project guide recommends starting around 1 GB).
4. Run the business-data validation script.
5. Confirm key relationships and expected source tables.

### Stage 2 — Ingest to GCS Bronze

1. Follow [`gcp-infrastructure/README.md`](gcp-infrastructure/README.md) and prepare the GCP project and bucket.
2. Follow [`airflow-etl/README.md`](airflow-etl/README.md).
3. Configure local credentials, Airflow connections and SQL Server reachability.
4. Set up the ETL metadata tables in the four source databases.
5. Run one domain DAG first.
6. Verify uploaded Parquet objects and audit/watermark results before running the other domains.

### Stage 3 — Transform to Silver

1. Follow [`dataproc-silver/README.md`](dataproc-silver/README.md).
2. Create a small Dataproc cluster using the documented configuration.
3. Confirm the notebooks can read the expected Bronze paths.
4. Run and validate one domain notebook at a time.
5. Confirm Delta data files and `_delta_log` exist in the Silver paths.

### Stage 4 — Build BigQuery Gold

1. Follow [`bigquery-gold/README.md`](bigquery-gold/README.md).
2. Configure the BigLake connection and its access to the Silver bucket.
3. Run the external-table SQL for the supported Silver Delta tables.
4. Create Gold structures, load/merge data and run validation SQL.
5. Validate table counts, key uniqueness, relationships and business totals.

### Stage 5 — Connect Metabase

1. Follow [`metabase/README.md`](metabase/README.md).
2. Deploy Metabase and its application database.
3. Configure the BigQuery service account and least-privilege access.
4. Add the `ecommerce_gold` database connection.
5. Configure collections and user/group permissions.
6. Build and validate the planned dashboards.

---

## Configuration and security

This repository uses placeholders such as `PROJECT_ID`, `YOUR_BUCKET` and example passwords. Replace them with your own values only in local runtime configuration.

**Never commit:**

- `.env` files containing real credentials.
- Google service-account JSON keys or Application Default Credentials files.
- Database passwords, API tokens, private keys or encryption keys.
- Generated production-sized datasets, Parquet/Delta data or local database files.
- Metabase or Airflow application secrets and backups.

Use the supplied `.env.example` files as templates. Keep service accounts separate by workload and grant only the IAM permissions required for that workload. Prefer attached identities or keyless authentication for workloads running on Google Cloud where supported. Restrict public network access to Airflow, Metabase, database and administration ports.

See the root [`.gitignore`](.gitignore), [GCP infrastructure guide](gcp-infrastructure/README.md) and [Metabase security guidance](metabase/01-gcp-bigquery-setup.md).

---

## Cost and operational guardrails

GCP resources can incur charges even in a learning project. Before provisioning:

- Configure a billing budget and alerts.
- Select the intended region consistently; the documentation commonly targets `asia-south1` (Mumbai), but verify actual resource locations.
- Use small Dataproc clusters for pilot runs and stop/delete them when not in use.
- Remember that GCS storage, BigQuery query processing, Dataproc compute and VM runtime are separate cost categories.
- Use BigQuery partition filters where appropriate and inspect bytes processed.
- Avoid frequent dashboard auto-refresh during development.
- Review logs and clean up temporary resources and test data deliberately.

See the cost and troubleshooting sections in the individual stage guides.

---

## Implementation status and validation boundary

The repository contains code, notebooks, SQL, diagrams and setup documentation for the stages above. **Presence of an artifact does not mean it has been successfully executed against your live SQL Server or GCP resources.**

| Component | Repository contents | Validation boundary |
|---|---|---|
| Data generation | Four source schemas, Python generator modules, loaders and validation utility | Run against your SQL Server and validate counts/relationships |
| Airflow to Bronze | Docker Compose, custom image, DAGs, shared module and metadata SQL templates | Requires environment-specific connections, network access, IAM and GCS bucket; verify successful runs |
| Dataproc Silver | Four PySpark notebooks and cluster/processing guide | Execute against actual Bronze data and verify Delta outputs |
| BigLake / BigQuery Gold | External table, Gold DDL, load/merge, analysis and validation SQL; ERDs | Validate connection access, Delta compatibility, SQL execution and data reconciliation in your GCP project |
| Metabase | Docker Compose, environment template and deployment/connection/permission guides | Deploy, connect to BigQuery and build/test dashboards; dashboard themes are plans, not completed dashboard exports |

The repository's [`PROJECT_STATUS.md`](PROJECT_STATUS.md) records the current project status and known gaps. The [testing guide](tests/README.md) describes the checks to complete as each stage is implemented.

---

## Testing strategy

Use the [testing and reconciliation guide](tests/README.md) as the test checklist. At minimum, validate:

- Source primary-key uniqueness and required fields.
- Shared business-key consistency across the four source databases.
- Airflow extraction counts, file verification, watermark advancement and retry behavior.
- Silver duplicate handling, null/type/status rules and Delta transaction-log validity.
- Gold dimension keys, SCD Type 2 intervals, fact-to-dimension joins and source-to-Gold reconciliation.
- Metabase dashboard calculations and user-level access restrictions.

---

## Troubleshooting and contribution

- Start with [`docs/troubleshooting.md`](docs/troubleshooting.md).
- Check the relevant component README and container/cluster logs.
- Change one layer at a time and preserve the last known-good pilot.
- Review [`CONTRIBUTING.md`](CONTRIBUTING.md) before changing shared code or documentation.
- Do not commit credentials, generated data or unverified claims of successful execution.

## License

See [`LICENSE`](LICENSE).

---

<p align="center">
  <strong>Build small · Validate every layer · Scale with evidence</strong>
</p>
