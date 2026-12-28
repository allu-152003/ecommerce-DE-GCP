# BigQuery Gold Layer — Complete Beginner Setup and Execution Guide

> This folder documents and contains the SQL for the e-commerce Gold layer. Follow the steps in order. The three SQL scripts supplied with the project are preserved; their filenames have been numbered to make the execution order clear. Two additional SQL files provide cross-table business analysis and post-load validation.

---

## 1. What is BigQuery?

**Google BigQuery** is Google Cloud's serverless data warehouse. It is designed to store and analyse large datasets using SQL without asking you to manage database servers, disks or database clusters.

In simple terms:
- Cloud Storage stores your Bronze and Silver files.
- Dataproc + Spark transforms Bronze Parquet into curated Silver Delta tables.
- BigQuery reads the Silver Delta tables through BigLake external tables.
- BigQuery SQL creates and maintains the Gold dimensional model.
- Metabase connects to Gold to build business dashboards.

BigQuery is used here because the business needs to combine order, payment, seller, inventory, warehouse and logistics data and answer questions across all four source databases.

## 2. What business problem does this Gold layer solve?

An e-commerce marketplace has several connected operational systems. An order may be created in OMS, paid through a gateway, picked in a warehouse, delivered by a logistics partner, refunded later, and finally included in a seller settlement. Each system stores only part of the business event.

Without a unified analytical model, the business cannot reliably answer questions such as:

- How much did each marketplace sell?
- Which products and categories generate the most revenue and gross profit?
- Which sellers are profitable after product cost, commission, fees, taxes and refunds?
- Do successful payment transactions match the order amount?
- Which refunds are pending or completed?
- Was COD collected by the courier and fully remitted to the marketplace?
- Do bank statement lines match internal fund-account transactions?
- Are seller settlements paid in full?
- Which warehouses have low stock or damaged stock?
- Which logistics partners deliver late or have repeated failed attempts?
- Which products/categories have higher return and replacement rates?

The Gold layer creates a consistent, queryable model for these cross-system questions. It is the trusted analytics layer for Metabase dashboards.

## 3. End-to-end project architecture

![Gold dimensional model](architecture/gold-dimensional-model.png)

```text
SQL Server
  ├── ecommerce_oms_db
  ├── ecommerce_payment_db
  ├── ecommerce_warehouse_db
  └── ecommerce_logistics_db
           |
           v
      Airflow ETL
           |
           v
      GCS BRONZE
      Raw Parquet
           |
           v
   Dataproc + PySpark
           |
           v
      GCS SILVER
      Delta Lake tables
           |
           v
   BigLake connection
   BigQuery external tables
      ecommerce_external
           |
           v
      BigQuery SQL
    dimensions + facts
      ecommerce_gold
           |
           v
       Metabase
       Dashboards
```

**Important distinction:** Dataproc is responsible for Bronze-to-Silver transformations. This Gold layer uses BigQuery SQL; there is no separate Gold PySpark notebook stage in the current design.

## 4. BigQuery architecture concepts

| Concept | Simple meaning | Use in this project |
|---|---|---|
| Project | Main Google Cloud resource boundary | Holds datasets, connections, jobs and IAM. |
| Dataset | A logical container for tables | `ecommerce_external` and `ecommerce_gold`. |
| Native table | Data stored in BigQuery managed storage | Gold dimensions and facts. |
| External table | BigQuery table metadata that points to data outside BigQuery | BigLake tables over GCS Silver Delta tables. |
| BigLake | BigQuery capability for governed access to external data | Reads Delta tables in GCS through a connection. |
| Connection | A managed identity used by BigQuery to access GCS | `ecommerce_gcs_connection`. |
| Query job | A SQL execution submitted to BigQuery | Runs external table creation, MERGE and analysis queries. |
| Partitioning | Divides a large table by a column such as date | Used by selected Gold fact tables. |
| Clustering | Organises data by selected columns to improve query efficiency | Used by selected dimensions/facts. |
| INFORMATION_SCHEMA | Metadata views about datasets and tables | Used to validate table counts and names. |

### External vs native tables

- The `ecommerce_external` tables are BigLake external tables. Their data remains in GCS Silver; creating the table does not copy the whole dataset into BigQuery.
- The `ecommerce_gold` tables are native BigQuery tables. The `MERGE` statements populate them with analytical records.
- BigQuery query processing can incur charges when you query external or native data. GCS storage charges continue for the Silver files.

## 5. Exact resources used by the supplied SQL

The uploaded SQL files already contain these project-specific values:

| Resource | Value in supplied SQL |
|---|---|
| Google Cloud project | `project-d4c8338f-55fd-48a5-813` |
| Region | `asia-south1` |
| GCS bucket | `ecommerce-data-lake-shaik-2026` |
| Silver root | `gs://ecommerce-data-lake-shaik-2026/silver/` |
| BigLake connection | `ecommerce_gcs_connection` |
| Connection location | `asia-south1` |
| External dataset | `ecommerce_external` |
| Gold dataset | `ecommerce_gold` |
| External table count | 40 |
| Gold native table count | 38 |

The SQL scripts reference `ecommerce_external`, not `ecommerce_staging`. Do not create a second external dataset just because another document or tutorial uses the name `ecommerce_staging`.

**Before running:** confirm the project ID, bucket name, region and connection ID match your live resources. If any differ, replace the old value consistently in all SQL scripts in this folder. Do not change table names casually; the three scripts depend on one another.

## 6. BigQuery datasets and GCS location

The bucket and BigQuery datasets should use compatible locations. The supplied configuration expects `asia-south1`.

### Required datasets

| Dataset | Purpose | Location |
|---|---|---|
| `ecommerce_external` | 40 BigLake external tables over Silver Delta tables | `asia-south1` |
| `ecommerce_gold` | 38 native dimensions, bridge and fact tables | `asia-south1` |

If the datasets already exist in `asia-south1`, do not create duplicates.

### Create a dataset in Google Cloud Console

1. Open Google Cloud Console and select the project shown in Section 5.
2. Open **BigQuery** from the Navigation menu.
3. In the Explorer pane, select the project.
4. Click the three-dot menu beside the project and choose **Create dataset**.
5. Dataset ID: enter `ecommerce_external`.
6. Dataset location type: choose **Region**.
7. Region: choose `asia-south1`.
8. Leave other settings at the project defaults unless your organisation requires a specific policy.
9. Click **Create dataset**.
10. Repeat for `ecommerce_gold`.

Do not create a dataset in `US`, `EU` or another region when the connection and bucket are configured for `asia-south1`.

## 7. Enable the APIs

Open **Navigation menu → APIs & Services → Library**. Search each API, open it and click **Enable** if it is not already enabled.

| API | Service name | Purpose |
|---|---|---|
| BigQuery API | `bigquery.googleapis.com` | BigQuery datasets, tables and query jobs. |
| BigQuery Connection API | `bigqueryconnection.googleapis.com` | Creates and manages BigQuery connections. |
| BigLake API | `biglake.googleapis.com` | BigLake functionality for governed external data access. |
| Cloud Storage API | `storage.googleapis.com` | Silver Delta files are stored in GCS. |
| IAM API | `iam.googleapis.com` | IAM and service-account administration. |
| Cloud Resource Manager API | `cloudresourcemanager.googleapis.com` | Project metadata and project-level IAM workflows. |
| Service Usage API | `serviceusage.googleapis.com` | Enables and checks Google Cloud APIs. |

The BigQuery API and BigQuery Connection API are required for the BigQuery workflow. Cloud Storage API is used for GCS operations. The BigLake API may be enabled where required by the features exposed in your project; the core Cloud resource connection + Delta Lake external-table workflow is driven by BigQuery and BigQuery Connection APIs. The last three support administration and permissions. You do not need the Dataproc API to query Silver after the Delta tables have already been written.


## 8. Create the BigLake Cloud resource connection — two Console methods

This project uses a **Cloud resource connection** so BigQuery can read the Delta Lake tables in the GCS Silver layer through a Google-managed connection service account. The connection is not a copy operation: Silver data stays in GCS. BigQuery uses the connection identity to access the files on behalf of authorised query users.

Project values used in this guide:

| Setting | Project value |
|---|---|
| Project ID | `project-d4c8338f-55fd-48a5-813` |
| GCS bucket | `ecommerce-data-lake-shaik-2026` |
| Silver root | `gs://ecommerce-data-lake-shaik-2026/silver/` |
| Region | `asia-south1` |
| Connection ID | `ecommerce_gcs_connection` |
| Connection type | Cloud resource |
| External dataset | `ecommerce_external` |

Use the exact bucket and project shown in your own Cloud Console if they differ. Do not create a new bucket just for BigQuery.

### 8.1 Before creating the connection

1. Sign in to [Google Cloud Console](https://console.cloud.google.com/).
2. Use the project selector at the top of the page and select `project-d4c8338f-55fd-48a5-813`.
3. Open **Navigation menu → APIs & Services → Enabled APIs & services**.
4. Confirm **BigQuery Connection API** (`bigqueryconnection.googleapis.com`) is enabled. If not, click **+ ENABLE APIS AND SERVICES**, search for **BigQuery Connection API**, open it and click **Enable**.
5. Confirm the BigQuery API is enabled too.
6. Confirm the `ecommerce_external` dataset exists in `asia-south1`. The connection and dataset must be in the same location.
7. Confirm the Silver table folders already exist in Cloud Storage. For example, open **Cloud Storage → Buckets → ecommerce-data-lake-shaik-2026 → silver → oms_db → customers**. A Delta table folder should contain `_delta_log/` and data files. Do not point BigQuery at the bucket root or at the `silver/` root; each Delta external table URI must point to that table's own folder.

### 8.2 Method A — create the connection from BigQuery Explorer (Console UI)

This is the recommended beginner method.

1. In Google Cloud Console, open **BigQuery**.
2. If the Explorer pane is hidden, click **Expand left pane**.
3. In the Explorer pane, expand the project `project-d4c8338f-55fd-48a5-813`.
4. Find and click **Connections** under the project.
5. On the Connections page, click **Create connection**.
6. In **Connection type**, choose **Cloud resource**. Depending on the current Console wording, it may appear under a combined option for Cloud Resource / remote functions / BigLake / Spanner. Choose the option whose connection type is Cloud resource.
7. In **Connection ID**, enter `ecommerce_gcs_connection`.
8. In **Location type**, choose **Region**.
9. In **Location**, choose `asia-south1`.
10. Optionally enter a friendly name such as `E-commerce Silver GCS BigLake connection`.
11. Click **Create connection**.
12. When creation finishes, click **Go to connection**.
13. In the **Connection info** panel, copy the **Service account ID**. Keep it available for the next section. It is generated by Google; do not create a service account manually and do not guess its email address.
14. Verify the connection page shows the correct project, region and connection ID.

Expected fully qualified connection name:

```text
project-d4c8338f-55fd-48a5-813.asia-south1.ecommerce_gcs_connection
```

Expected connection resource path format:

```text
projects/project-d4c8338f-55fd-48a5-813/locations/asia-south1/connections/ecommerce_gcs_connection
```

### 8.3 Method B — create the connection using SQL in BigQuery Studio

This is still done in the Google Cloud Console, but creates the connection by running SQL rather than using the Connections form.

1. Open **BigQuery → SQL query** (or **Compose new query**).
2. Confirm the active project is `project-d4c8338f-55fd-48a5-813`.
3. Paste the statement below into the query editor:

```sql
CREATE CONNECTION IF NOT EXISTS
  `project-d4c8338f-55fd-48a5-813.asia-south1.ecommerce_gcs_connection`
OPTIONS (
  connection_type = 'CLOUD_RESOURCE',
  friendly_name = 'E-commerce Silver GCS BigLake connection',
  description = 'Read access from BigQuery to the e-commerce Silver Delta Lake tables in GCS'
);
```

4. Click **Run**.
5. In Explorer, expand the project and **Connections**.
6. Open `ecommerce_gcs_connection`.
7. Copy the generated **Service account ID** from Connection info.
8. If the connection already exists, check that its location and type match the values above. `IF NOT EXISTS` does not change an existing connection's settings.

**Do not run Method A and Method B to create two different connections.** They are alternative ways to create the same connection ID. If Method A succeeded, skip Method B.

### 8.4 Grant the connection service account access to the GCS Silver bucket

This is the critical link between BigQuery and your Silver files. Creating the connection alone does not grant it access to GCS.

1. Copy the generated connection **Service account ID** from the connection details page.
2. Open **Cloud Storage → Buckets**.
3. Click the bucket `ecommerce-data-lake-shaik-2026`.
4. Open the **Permissions** tab.
5. Click **Grant access**.
6. In **New principals**, paste the exact connection service account email you copied. Do not use your personal Gmail identity here.
7. Add the Cloud Storage permissions required for BigLake Delta access. For the documented Cloud Storage BigLake connection setup, grant the connection service account the following bucket-level roles:
   - **Storage Object User** (`roles/storage.objectUser`) — allows the connection to access objects.
   - **Storage Viewer** (`roles/storage.viewer`) — allows it to view bucket/object metadata.
   - **Storage Legacy Bucket Reader** (`roles/storage.legacyBucketReader`) — allows bucket listing needed by the external-data workflow.
8. Click **Save**.
9. Return to the bucket **Permissions** tab and confirm the connection service account appears with those roles.
10. If your organisation uses a custom least-privilege role or managed-folder IAM, ask the GCP administrator to scope equivalent required permissions to the Silver prefix. Do not grant project Owner or Editor to the connection service account.

**Permission boundary:** the connection only needs to read Silver data for this project. Do not grant it Storage Admin, Storage Object Admin, bucket creation, or write access. Airflow/Dataproc identities that write Silver are separate identities and are configured in their own folders.

> Google Cloud documentation currently recommends `roles/storage.objectUser` for the connection and documents the additional Storage Viewer and Storage Legacy Bucket Reader permissions for structured Cloud Storage BigLake tables. Follow your organisation's IAM policy if it uses a reviewed custom role with the same required permissions.

### 8.5 Allow your human user to use the connection

The connection service account reads GCS. Your own user account needs permission to create/use BigLake tables.

1. Open **BigQuery → Explorer → project → Connections**.
2. Select `ecommerce_gcs_connection`.
3. In the connection details pane, click **Share** (or **Permissions**).
4. Click **Add principal**.
5. Enter your Google account email (the account you use to run the SQL).
6. Grant **BigQuery Connection User** (`roles/bigquery.connectionUser`).
7. Save.
8. Separately, make sure your user has **BigQuery Job User** on the project and permission to create tables in `ecommerce_external` (for setup, BigQuery Data Editor on that dataset is sufficient).
9. To create BigLake tables, the caller also needs the permission to delegate the connection (`bigquery.connections.delegate`). The BigQuery Connection Admin role includes connection-management permissions; ask your administrator for the narrowest role/custom permission set that includes table creation and connection delegation if you do not have it.

Do not give dashboard viewers Connection Admin, Data Editor or project-wide Editor. Dashboard viewers should receive only the read permissions needed for the Gold dataset and Metabase collection.

### 8.6 Confirm the Silver paths before creating 40 external tables

Your Silver layout is partitioned by source database and table, for example:

```text
gs://ecommerce-data-lake-shaik-2026/
└── silver/
    ├── oms_db/
    │   ├── customers/
    │   │   ├── _delta_log/
    │   │   └── created_at_date=.../
    │   ├── orders/
    │   └── order_items/
    ├── payment_db/
    ├── warehouse_db/
    └── logistics_db/
```

For a Delta Lake table, the external-table URI must be the table root (the folder that contains `_delta_log/`), not a particular date partition folder and not the `_delta_log/` folder itself. For example:

```text
gs://ecommerce-data-lake-shaik-2026/silver/oms_db/customers/
```

Your SQL file `01_create_biglake_external_tables.sql` already contains the table paths. Compare those paths against the actual GCS Silver folders before execution. If a table's actual folder differs, update only that table's URI in the SQL after confirming the correct path; do not alter the PySpark notebook output layout casually.

### 8.7 Test the connection and GCS access before running all 40 DDL statements

1. Open the connection details and verify its service account has the bucket roles above.
2. In BigQuery Studio, run a small test external-table statement for one known Silver Delta table. Use a temporary test dataset/table name if you do not want to create a permanent object.
3. Example pattern (replace the path with a real Delta table root that exists in your bucket):

```sql
CREATE OR REPLACE EXTERNAL TABLE
  `project-d4c8338f-55fd-48a5-813.ecommerce_external._connection_test_customers`
WITH CONNECTION
  `project-d4c8338f-55fd-48a5-813.asia-south1.ecommerce_gcs_connection`
OPTIONS (
  format = 'DELTA_LAKE',
  uris = ['gs://ecommerce-data-lake-shaik-2026/silver/oms_db/customers/']
);
```

4. Run a simple query:

```sql
SELECT *
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external._connection_test_customers`
LIMIT 10;
```

5. If the test succeeds, delete the temporary test table from Explorer (or keep it only if your team wants a documented smoke-test table).
6. If it fails with access denied, re-check the **connection service account** bucket IAM roles. If it fails with not found, compare the URI to the actual Silver table root. If it fails with location mismatch, compare the dataset and connection locations.
7. Once the test succeeds, run `01_create_biglake_external_tables.sql`.

### 8.8 Optional: inspect the connection using Cloud Shell

Cloud Shell is optional; the Console UI steps above are sufficient.

```bash
gcloud config set project project-d4c8338f-55fd-48a5-813

bq show --connection \
  project-d4c8338f-55fd-48a5-813.asia-south1.ecommerce_gcs_connection
```

Inspect the returned `serviceAccountId`. It must match the identity granted access to the Silver bucket. Do not paste service-account keys into the repository; this connection uses a Google-managed service identity and does not require downloading a JSON key.


## 9. Create the external and Gold datasets — final pre-flight

Before SQL execution, verify:
- [ ] Correct project selected.
- [ ] GCS bucket exists and Silver Delta output is present.
- [ ] Each Silver table folder contains `_delta_log/` and Parquet data files.
- [ ] BigQuery API, BigQuery Connection API, BigLake API and Cloud Storage API are enabled.
- [ ] `ecommerce_gcs_connection` exists in `asia-south1`.
- [ ] Connection service account has Storage Object Viewer on the Silver bucket.
- [ ] `ecommerce_external` dataset exists in `asia-south1`.
- [ ] `ecommerce_gold` dataset exists in `asia-south1`.
- [ ] Human user has permission to run jobs, create tables and use the connection.

## 10. SQL files and exact execution order

Run the files in this order. Do not start with the initial MERGE script.

| Order | File | What it does | Expected result |
|---:|---|---|---|
| 1 | `01_create_biglake_external_tables.sql` | Creates 40 BigLake Delta external tables over GCS Silver and runs sample validation queries. | 40 external tables in `ecommerce_external`. |
| 2 | `02_create_gold_table_structures.sql` | Creates the native Gold table structures. | 38 native tables in `ecommerce_gold`. |
| 3 | `03_initial_load_and_incremental_merge.sql` | Populates/updates all 38 Gold tables using MERGE logic. | Dimensions, bridge and facts populated. |
| 4 | `04_cross_table_business_analysis.sql` | Business questions joining multiple Gold tables. | Result sets for analysis/Metabase. |
| 5 | `05_gold_validation_checks.sql` | Validates table counts, missing external tables, orphan relationships and duplicate keys. | Validation result sets. |

The three supplied SQL scripts were renamed for clarity, but their SQL contents are preserved byte-for-byte. The cross-table analysis and validation files are new additions.

### What happens in Script 1?

`01_create_biglake_external_tables.sql` creates one BigLake external table for each Silver Delta table. It includes:
- 11 OMS tables.
- 14 Payment tables.
- 7 Warehouse tables.
- 8 Logistics tables.
- Sample `LIMIT 10` queries.
- External table count and table listing checks.

The script uses the existing connection and GCS Silver prefixes. It does not copy Silver files into BigQuery.

### What happens in Script 2?

`02_create_gold_table_structures.sql` creates 38 native BigQuery tables:
- 12 dimensions/bridge tables.
- 26 fact tables.

It uses `CREATE TABLE IF NOT EXISTS`, so it does not overwrite existing table data. It also includes table-count and table-list validation. It creates table structures, not business data.

### What happens in Script 3?

`03_initial_load_and_incremental_merge.sql` contains the initial load and repeatable MERGE logic for all 38 Gold tables. It:
- Reads the 40 `ecommerce_external` BigLake tables.
- Deduplicates source rows by business key, preferring the latest `updated_at`/`created_at` where defined.
- Builds deterministic surrogate keys using `FARM_FINGERPRINT`.
- Loads dimensions and the seller-listing bridge.
- Loads order, payment, refund, reconciliation, seller settlement, inventory, warehouse and logistics facts.
- Updates matched rows and inserts new rows using `MERGE`.

**Important:** Although the filename mentions incremental MERGE, the current script reads the current Silver source rows each time and uses MERGE to upsert. It does not apply a source-watermark filter. It does not delete Gold rows when records disappear from Silver. This is repeatable upsert logic, not a source-watermark incremental extraction process.

The script comments state that `bank_statement_headers`, `commission_rules` and `partner_service_areas` do not have separate target tables in the current 38-table Gold model. `bank_statement_headers` is used to enrich bank statement lines. Do not expect a separate Gold table for each of those source tables.

## 11. Run SQL in BigQuery Studio — Console UI

Use the BigQuery Console UI for all five scripts.

### 11.1 Open BigQuery Studio

1. Open Google Cloud Console.
2. Select the correct project.
3. Open **BigQuery**.
4. In the left Explorer panel, expand the project.
5. Confirm both datasets and the connection are visible.
6. Click **SQL query** / **Compose new query** to open the query editor.

### 11.2 Execute Script 1 — external tables

1. Open `01_create_biglake_external_tables.sql` from this repository on your computer.
2. Copy the entire SQL file.
3. Paste it into BigQuery Studio.
4. Confirm the query editor's processing location is `asia-south1` (or allow the dataset/connection location to determine it).
5. Click **Run**.
6. Wait for the multi-statement script to finish.
7. Review the job result and any statement errors.
8. In Explorer, expand `ecommerce_external`.
9. Confirm the 40 external tables appear.
10. Open a few tables and preview rows.

If the script fails at `CREATE EXTERNAL TABLE`, check the connection ID/location, connection service account bucket permission, dataset location and exact GCS Delta path. Do not continue to Gold loading until external table queries work.

### 11.3 Execute Script 2 — Gold table structures

1. Open a new SQL query tab.
2. Copy all content from `02_create_gold_table_structures.sql`.
3. Paste it into BigQuery Studio.
4. Click **Run**.
5. Wait for all CREATE/ALTER statements to complete.
6. Expand `ecommerce_gold`.
7. Confirm the 38 base tables exist.

This step creates empty structures. A table can appear in Explorer and still contain zero rows.

### 11.4 Execute Script 3 — initial load / MERGE

1. Open a new SQL query tab.
2. Copy all content from `03_initial_load_and_incremental_merge.sql`.
3. Paste it into BigQuery Studio.
4. Click **Run**.
5. This is a multi-statement script and can take longer than the DDL scripts.
6. Wait for the entire script to finish; do not close the tab while the job is running.
7. If a statement fails, open the failed statement/job details and read the exact error.
8. Fix the root cause before rerunning.
9. Successful MERGE statements can be rerun because they match by business keys, but still validate source duplicates and target keys before rerunning.

### 11.5 Execute Script 4 — cross-table business queries

1. Open `04_cross_table_business_analysis.sql`.
2. Copy one query block at a time, including its `WITH` clause if present.
3. Paste into a new BigQuery query tab.
4. Click **Run**.
5. Inspect the result grid.
6. Save useful queries as BigQuery saved queries or create corresponding Metabase questions.

The file contains 14 queries. They are read-only SELECT statements. Review status labels against the actual generated data before interpreting a metric.

### 11.6 Execute Script 5 — validation

1. Open `05_gold_validation_checks.sql`.
2. Run each query block or run the complete multi-statement script.
3. Check external table count is 40.
4. Check Gold native table count is 38.
5. Check missing external table list.
6. Check orphan order items/payments.
7. Check duplicate primary keys.
8. Investigate any unexpected non-zero results before using the Gold model for dashboards.

## 12. Table model: 12 dimensions/bridge + 26 facts

### Dimensions and bridge

| Table | Business meaning |
|---|---|
| `dim_date` | Calendar attributes for date filtering and time-series reporting. |
| `dim_customer` | Customer profile/status for customer and order analysis. |
| `dim_customer_address` | Customer delivery geography. |
| `dim_product` | Product, brand and category attributes. |
| `dim_category` | Product category hierarchy. |
| `dim_seller` | Seller profile and status. |
| `dim_marketplace` | Marketplace/channel attributes. |
| `dim_warehouse` | Warehouse location/type/status. |
| `dim_logistics_partner` | Courier/logistics partner attributes. |
| `dim_payment_method` | Payment mode/provider reference data. |
| `dim_fund_account` | Fund/bank account reference data. |
| `bridge_seller_listing` | Seller-product-marketplace listing and price/cost context. |

### Fact tables

| Table | Business meaning / grain |
|---|---|
| `fact_orders` | One row per order. |
| `fact_order_items` | One row per order item; product/seller sales and gross profit. |
| `fact_order_status_events` | One row per order status history event. |
| `fact_return_requests` | One row per return/replacement request. |
| `fact_payment_transactions` | One row per payment transaction. |
| `fact_payment_attempts` | One row per payment attempt. |
| `fact_refunds` | One row per refund. |
| `fact_bank_statement_lines` | One row per bank statement line. |
| `fact_fund_account_transactions` | One row per internal fund-account transaction. |
| `fact_rcn_records` | One row per reconciliation record. |
| `fact_seller_settlement_batches` | One row per seller settlement batch. |
| `fact_seller_settlement_lines` | One row per settlement line. |
| `fact_seller_payouts` | One row per seller payout. |
| `fact_inventory_current` | Current inventory snapshot by product/warehouse. |
| `fact_inventory_movements` | One row per inventory movement. |
| `fact_warehouse_orders` | One row per warehouse fulfilment order. |
| `fact_picking_packing` | One row per picking/packing operation. |
| `fact_shipments` | One row per shipment. |
| `fact_shipment_tracking_events` | One row per shipment tracking event. |
| `fact_logistics_shipments` | One row per logistics booking/shipment link. |
| `fact_delivery_attempts` | One row per delivery attempt. |
| `fact_logistics_invoices` | One row per logistics invoice. |
| `fact_cod_collection_records` | COD collection records from the warehouse/order process. |
| `fact_cod_collections` | COD collection records from the logistics process. |
| `fact_cod_remittances` | One row per COD remittance. |
| `fact_reverse_logistics` | One row per reverse-logistics record. |

The model intentionally has two COD-related facts (`fact_cod_collection_records` and `fact_cod_collections`) because they represent different source domains/processes. Do not combine them without confirming the business grain and source relationship.

## 13. Cross-table business SQL included

`04_cross_table_business_analysis.sql` contains these use cases:

| Query | Business question | Main tables joined |
|---|---|---|
| Q01 | Marketplace monthly sales/orders | Orders, order items, marketplace, date |
| Q02 | Product/category revenue and margin | Order items, product, category |
| Q03 | Seller profitability | Order items, seller |
| Q04 | Order vs successful payment reconciliation | Orders, payment transactions |
| Q05 | Refund exposure by marketplace/status | Refunds, orders, marketplace |
| Q06 | COD collected vs remitted | COD collections, remittances |
| Q07 | Seller settlement vs payouts | Settlement batches, payouts, seller, marketplace |
| Q08 | Delivery SLA and courier performance | Shipments, logistics shipments, delivery attempts, partner |
| Q09 | Current stock risk | Inventory, product, warehouse |
| Q10 | Return/replacement rate by category | Order items, return requests, product, category |
| Q11 | RCN reconciliation variance | RCN records |
| Q12 | Order lifecycle funnel | Orders, marketplace |
| Q13 | Bank vs internal fund ledger comparison | Bank statement lines, fund transactions, fund account |
| Q14 | Seller listing price/margin analysis | Seller listing bridge, seller, product, marketplace |

These queries are designed as starting analytical questions. Before presenting a KPI to a business user, validate:
- The exact status values used by the generator.
- Whether cancelled orders should be included/excluded.
- Whether gross sales should use order header total or order-item line total.
- Whether payment retries are separate attempts or separate transactions.
- Whether refund status means initiated, approved, processed or settled.
- Whether COD remittance can be split across multiple records.
- Whether settlement/payouts are one-to-many.
- Whether delivery SLA should compare expected vs actual delivery or promised vs actual delivery.

Do not add order header totals to order-item line totals in the same total; they are two different grains and can double count revenue.


## 14. Entity Relationship Diagrams (ERDs)

This repository includes ER diagrams for the **Gold dimensional model (all 38 Gold tables)** and the **four original SQL Server source databases**. The diagrams are provided as PNG images for quick viewing, SVG for zooming without loss of quality, and Mermaid `.mmd` source files for future editing.

### 14.1 Gold layer — all 38 tables

![Complete Gold layer ER diagram — all 38 tables](er-diagrams/gold_layer_38_tables_erd.png)

The Gold model contains **38 tables total: 12 dimensions/bridge tables and 26 fact tables**. The separate source-system ERDs describe the SQL Server databases and are not additional Gold tables.

Files:
- `er-diagrams/gold_layer_38_tables_erd.png` — high-resolution image.
- `er-diagrams/gold_layer_38_tables_erd.svg` — scalable diagram for zooming.
- `er-diagrams/gold_layer_38_tables_erd.mmd` — editable Mermaid ER diagram source.

The Gold ERD groups the model into core dimensions, listing and sales, payments and reconciliation, seller settlement, warehouse and inventory, and shipping and logistics. It displays the key columns and the logical relationships between all 38 Gold tables.

**Relationship accuracy note:** BigQuery does not enforce foreign-key constraints in the supplied Gold DDL. The Gold diagram therefore shows logical relationships inferred from the declared key columns and the joins used by the supplied MERGE SQL. These are analytical join relationships, not proof that BigQuery enforces referential integrity. Verify the keys and cardinalities against live data before using the diagram as a formal data contract.


### 14.2 Seven dashboard-specific Gold ER diagrams

The master ERD is the complete warehouse map. These seven focused diagrams show the subset of Gold tables and join paths relevant to each planned Metabase dashboard. They are easier to read while building individual dashboard questions.

**Dashboard 1 — Executive Business Overview**

![Executive overview ERD](er-diagrams/01_executive_overview_erd.png)

Tables include orders, order items, order status history, customers, marketplaces, dates and payment transactions.

**Dashboard 2 — Payments & Reconciliation**

![Payments and reconciliation ERD](er-diagrams/02_payment_reconciliation_erd.png)

Tables include payment transactions and attempts, refunds, bank statement lines, fund-account transactions, RCN records, orders, customers, payment methods and fund accounts.

**Dashboard 3 — Seller & Marketplace Performance**

![Seller and marketplace ERD](er-diagrams/03_seller_marketplace_erd.png)

Tables include sellers, marketplaces, listings, products, categories, order items, orders, settlement batches, settlement lines and payouts.

**Dashboard 4 — Product & Category Performance**

![Product and category ERD](er-diagrams/04_product_category_erd.png)

Tables include products, categories, sellers, marketplaces, listings, order items, orders and return requests.

**Dashboard 5 — Inventory & Warehouse Operations**

![Inventory and warehouse ERD](er-diagrams/05_inventory_warehouse_erd.png)

Tables include inventory balances and movements, warehouses, products, categories, warehouse orders, picking/packing, orders and order items.

**Dashboard 6 — Logistics & Delivery Performance**

![Logistics and delivery ERD](er-diagrams/06_logistics_delivery_erd.png)

Tables include shipments, shipment tracking events, logistics shipments, delivery attempts, logistics invoices, logistics partners, warehouses, warehouse orders, orders and reverse logistics.

**Dashboard 7 — Returns, COD & Customer Experience**

![Returns, COD and customer experience ERD](er-diagrams/07_returns_cod_erd.png)

Tables include return requests, refunds, payment transactions, COD collection records, COD collections, COD remittances, reverse logistics, shipments, orders, customers, products and logistics partners.

Each dashboard diagram is also supplied as SVG and editable Mermaid `.mmd` source alongside its PNG. The table scopes are based on the existing Gold DDL and the business-analysis SQL questions in `04_cross_table_business_analysis.sql`. A diagram shows logical analytical joins, not enforced BigQuery foreign-key constraints. Before treating any relationship as a formal data contract, validate uniqueness and referential integrity against the loaded Gold data.

### 14.3 Four SQL Server source database ERDs

**OMS — `ecommerce_oms_db`**

![OMS source database ERD](er-diagrams/oms_source_database_erd.png)

Files: `er-diagrams/oms_source_database_erd.png`, `.svg`, `.mmd`.

**Payment — `ecommerce_payment_db`**

![Payment source database ERD](er-diagrams/payment_source_database_erd.png)

Files: `er-diagrams/payment_source_database_erd.png`, `.svg`, `.mmd`.

**Warehouse — `ecommerce_warehouse_db`**

![Warehouse source database ERD](er-diagrams/warehouse_source_database_erd.png)

Files: `er-diagrams/warehouse_source_database_erd.png`, `.svg`, `.mmd`.

**Logistics — `ecommerce_logistics_db`**

![Logistics source database ERD](er-diagrams/logistics_source_database_erd.png)

Files: `er-diagrams/logistics_source_database_erd.png`, `.svg`, `.mmd`.

### 14.4 Integrated four-database relationship overview

![Integrated ERD for all four source databases](er-diagrams/four_source_databases_integrated_erd.png)

Files: `er-diagrams/four_source_databases_integrated_erd.png`, `.svg`, `.mmd`.

This overview shows how business identifiers connect records across OMS, Payment, Warehouse and Logistics. Cross-database links are logical relationships based on shared identifiers such as `order_id`, `order_item_id`, `seller_id`, `product_id` and `shipment_id`. SQL Server foreign keys cannot directly enforce relationships across separate databases; these cross-system joins are maintained and validated by the ETL/business logic.

### 14.5 How to read the diagrams

- **PK** means the primary key defined in the SQL Server source schema or the key-like identifier shown in the Gold model.
- **FK** means a declared SQL Server foreign key where one exists.
- **key** labels identify columns used to connect tables in the source or Gold model.
- In the source diagrams, solid lines represent declared SQL Server foreign keys.
- Dashed lines represent logical joins or cross-database relationships inferred from shared business identifiers.
- In the Gold diagram, lines represent logical relationships used for analytics. They are not enforced BigQuery foreign-key constraints.

The four source schemas contain 43 tables in total: 40 operational business tables plus 3 OMS generator-control/audit tables (`generator_runs`, `generator_table_audit`, and `generator_id_counters`). The Gold DDL creates 38 analytical tables. The 43-table count above refers only to the four SQL Server source databases (40 operational business tables plus 3 OMS generator-control/audit tables); it must not be added to the Gold count.

## 15. Build Metabase dashboards from Gold

Once Gold is populated and validated, connect Metabase to BigQuery using the read-only service account already created for the project.

Recommended dashboard set:

1. **Executive Sales Overview** — order count, sales, AOV, marketplace split, monthly trend.
2. **Product & Category Performance** — units sold, revenue, gross profit, margin, top products.
3. **Seller Performance & Profitability** — seller sales, cost, gross profit, settlement status, payouts.
4. **Payment & Reconciliation** — payment success/status, order-payment difference, RCN variance.
5. **Refunds & Returns** — refund amount/status, return requests, category return rate.
6. **COD & Cash Reconciliation** — COD expected/collected/remitted, pending remittance, bank variance.
7. **Warehouse & Logistics Operations** — inventory health, fulfilment, delivery SLA, failed attempts, courier performance.

For each dashboard:
1. Open Metabase and connect to the BigQuery project/dataset.
2. Create a question using a saved SQL query or the query builder.
3. Verify the result against BigQuery Studio.
4. Choose a visualisation appropriate to the measure (number, line, bar, table).
5. Save the question in the correct collection.
6. Add the saved questions to a dashboard.
7. Add filters such as date, marketplace, seller, category, payment status and shipment status where applicable.
8. Give dashboard viewers read access to the collection and Gold data only; do not grant Admin or write access.

Do not build dashboards until Script 3 and the validation checks have completed.

## 16. Cost and performance controls

- BigLake external queries read data from GCS and can incur BigQuery query-processing charges.
- Native Gold tables use BigQuery storage and query processing.
- Avoid repeatedly running `SELECT *` across all 40 external tables.
- Preview with `LIMIT` during development.
- Use date filters on partitioned fact tables.
- Select only required columns rather than `SELECT *`.
- Use the BigQuery query validator and job details to inspect bytes processed.
- Set a maximum bytes billed limit in query settings for exploratory queries.
- Use partitioning/clustering already defined in the supplied Gold DDL; do not change table design without reviewing the downstream dashboards.
- GCS storage charges continue while Silver files remain in the bucket.

## 17. Troubleshooting

| Error / symptom | Likely cause | What to verify |
|---|---|---|
| `Access Denied: BigQuery` | Human user lacks dataset/job/connection permission | BigQuery Job User, Data Editor/Viewer, Connection User. |
| `Permission bigquery.connections.delegate denied` | User cannot delegate/use the connection to create BigLake table | BigQuery Connection Admin or required connection delegation permission. |
| GCS 403 / Access Denied | Connection service account cannot read Silver | Grant Storage Object Viewer to the connection's generated service account on the Silver bucket. |
| Connection not found | Wrong project, region or connection ID | Must match `project.region.connection_id`. |
| Dataset location mismatch | Dataset and connection in different regions | Use `asia-south1` consistently. |
| Delta table path not found | Wrong Silver prefix or table folder | Compare SQL URI with actual GCS object prefix. |
| Delta metadata error | `_delta_log` missing, inaccessible or invalid | Confirm the Silver output is a valid Delta table. |
| External table exists but query fails | Connection IAM or Delta compatibility issue | Connection service account access, supported Delta features and GCS path. |
| Gold table not found | DDL script not run or wrong dataset | Run Script 2 and confirm `ecommerce_gold`. |
| MERGE column not found | Silver/external schema differs from SQL assumptions | Compare external table schema with source references in Script 3. |
| MERGE type error | Source/target data type mismatch | Inspect the failing statement and use explicit safe casts only after validating business meaning. |
| Unexpected duplicates | Source business key not unique or join multiplies rows | Inspect source keys, latest-row deduplication and target grain. |

## 18. Production-readiness checklist

- [ ] All 40 Silver Delta paths exist and are readable.
- [ ] The BigLake connection service account has read-only access to Silver.
- [ ] All 40 external tables can be queried.
- [ ] All 38 Gold tables exist.
- [ ] All 38 MERGE targets complete successfully.
- [ ] No unexpected duplicate business keys.
- [ ] No unexplained orphan order items/payments.
- [ ] Payment, refund, COD, RCN and seller payout reconciliations reviewed.
- [ ] Partition filters and query-cost limits are configured for large dashboards.
- [ ] Metabase uses a read-only BigQuery service account.
- [ ] Dashboard users have access only to required Gold datasets/collections.
- [ ] Scheduled refresh and failure monitoring are configured.

A successful SQL parse or table creation is not proof of production readiness. Run the scripts against the live Silver data, inspect every job result and validate the business totals before calling the Gold layer production-ready.

## 19. Official Google Cloud documentation

- [Create and set up a Cloud resource connection](https://cloud.google.com/bigquery/docs/create-cloud-resource-connection)
- [Create BigLake external tables for Delta Lake](https://cloud.google.com/bigquery/docs/create-delta-lake-table)
- [Create Cloud Storage BigLake tables](https://cloud.google.com/bigquery/docs/create-cloud-storage-table-biglake)
- [Introduction to BigLake tables](https://cloud.google.com/bigquery/docs/biglake-intro)
- [BigQuery IAM roles and permissions](https://cloud.google.com/bigquery/docs/access-control)
- [Cloud Storage IAM roles](https://cloud.google.com/storage/docs/access-control/iam-roles)

---

## 20. Beginner execution order — quick reference

1. Confirm Silver Delta tables exist in GCS.
2. Enable BigQuery, BigQuery Connection, BigLake and Cloud Storage APIs.
3. Create `ecommerce_external` and `ecommerce_gold` datasets in `asia-south1` if they do not already exist.
4. Create the Cloud resource connection `ecommerce_gcs_connection` in `asia-south1`.
5. Grant the connection service account Storage Object Viewer on the Silver bucket.
6. Grant your user BigQuery Job User, dataset table permissions and BigQuery Connection User.
7. Run `01_create_biglake_external_tables.sql`.
8. Verify all 40 external tables.
9. Run `02_create_gold_table_structures.sql`.
10. Verify all 38 Gold tables.
11. Run `03_initial_load_and_incremental_merge.sql`.
12. Run `05_gold_validation_checks.sql`.
13. Run `04_cross_table_business_analysis.sql` and validate results.
14. Connect Metabase using the read-only service account.
15. Build the seven dashboards listed in Section 14.
