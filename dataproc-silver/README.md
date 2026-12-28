# Dataproc Silver Layer — Beginner-Friendly Setup and Operations Guide

> **Purpose:** This folder contains four PySpark notebooks for transforming the existing e-commerce GCS Bronze Parquet data into Silver Delta Lake tables using Google Cloud Dataproc.
>
> **Important:** The notebook code has been preserved exactly as uploaded. This update changes documentation and adds the supplied Silver-layer screenshot with the bucket name blurred. It does not certify that the notebooks have successfully run on your live Dataproc cluster.

---

## 1. What problem does the Silver layer solve?

The Bronze layer stores source data in its raw Parquet form. Bronze is useful because it preserves what was extracted from SQL Server, but it is not yet the best layer for reliable business analytics.

The Silver layer prepares that data for trusted downstream use. In this project, Silver processing is intended to:

- Standardise selected text fields and data types.
- Apply table-specific business validation.
- Preserve legitimate NULL values and source columns.
- Identify duplicate business records using the table's business key and timestamp where implemented.
- Separate records that cannot be safely processed, such as rows missing required primary keys, into quarantine paths where implemented.
- Apply incremental processing using per-table watermark metadata.
- Write curated data in Delta Lake format.
- Maintain a Delta transaction log so Spark can track table versions and committed changes.

**Business value:** cleaner order, payment, inventory, seller-settlement and logistics data gives the Gold layer a more reliable foundation for reconciliation, profitability and operational dashboards.

## 2. What is Google Cloud Dataproc?

Google Cloud Dataproc is a managed service for running open-source data processing tools such as Apache Spark. Google manages the cluster infrastructure and integrates it with other Google Cloud services.

In simple terms:

- **GCS Bronze** is where the raw Parquet files are stored.
- **Dataproc** provides the Spark compute cluster.
- **Apache Spark** reads and processes the data in parallel.
- **PySpark** is the Python API used by the notebooks to write Spark transformations.
- **Delta Lake** adds transaction-log-based table management on top of files in GCS.
- **GCS Silver** stores the curated Delta tables.

Dataproc is compute, not storage. Your Bronze and Silver files remain in Cloud Storage even when the Dataproc cluster is deleted.

## 3. Architecture: Bronze to Silver

![Dataproc Bronze to Silver architecture](architecture/silver-processing.png)

```text
Four SQL Server source databases
             |
             v
      Apache Airflow
             |
             v
      GCS BRONZE
   Raw Parquet by table
             |
             v
      DATAPROC CLUSTER
       Apache Spark
             |
      PySpark notebooks
             |
   Read / validate / clean /
   deduplicate / incremental
             |
             v
      DELTA LAKE WRITES
             |
             v
       GCS SILVER
  Delta data files + _delta_log
             |
             v
       BIGQUERY GOLD
             |
             v
       METABASE
```

The Airflow extraction stage and Dataproc transformation stage are separate in the current project. Run Airflow first and verify the Bronze files exist before running the Silver notebooks.

## 4. Apache Spark architecture — explained simply

Spark is a distributed data-processing engine. Instead of forcing one computer to process every row, Spark can divide a large dataset into partitions and process partitions in parallel.

### 4.1 Main Spark components

| Component | Simple explanation | In this project |
|---|---|---|
| Driver | The coordinator. It creates the Spark application plan and schedules work. | The PySpark notebook's Spark session runs through the driver. |
| Executors | Worker processes that perform the data-processing tasks. | Executors read Bronze partitions, apply transformations and write output. |
| Cluster manager | Allocates compute resources to the Spark application. | Dataproc/YARN manages resources on the cluster. |
| Application | One Spark program and its driver/executors. | Running a notebook's Spark workload creates Spark jobs. |
| Job | Work triggered by an action such as `count()`, `show()` or a write. | A Parquet read followed by a Delta write can create Spark jobs. |
| Stage | A group of tasks separated by shuffle boundaries. | A join, aggregation or repartition can create multiple stages. |
| Task | The smallest unit of Spark work, generally processing one partition. | An executor runs tasks for individual data partitions. |
| Partition | A logical chunk of a DataFrame/RDD. | Spark reads and processes the Bronze data in partitions. |

### 4.2 How Spark processes a notebook cell

1. The notebook sends PySpark commands to the Spark driver.
2. Spark builds a logical plan for DataFrame transformations.
3. Transformations are generally lazy: Spark does not execute them immediately.
4. An action (for example, `count()`, `collect()` or `write`) triggers execution.
5. The driver creates jobs and stages.
6. The cluster manager allocates executor resources.
7. Executors run tasks against data partitions.
8. Results are written to GCS Silver through the Cloud Storage connector.

### 4.3 Narrow and wide transformations

- **Narrow transformation:** each output partition depends on a small number of input partitions. Examples include `select`, `filter` and many `withColumn` operations.
- **Wide transformation:** data must be redistributed between partitions. Examples include `groupBy`, many joins, `distinct`, `orderBy` and `repartition`. This redistribution is called a **shuffle**.

Shuffles can be expensive because they move data between executors and may use disk and network resources.

### 4.4 Spark UI

The Spark UI helps you inspect:
- Jobs and their status.
- Stages and task counts.
- Executor activity and memory.
- SQL/DataFrame execution plans.
- Shuffle read/write.
- Failed tasks and task duration.

The Spark UI screenshot included in `image/` is an example from the project. Actual numbers depend on the cluster size and workload.

## 5. What is Delta Lake?

Delta Lake is a storage layer that adds a transaction log to data files. A Delta table normally contains Parquet data files and a `_delta_log/` directory.

The transaction log records committed table changes and lets Spark identify the active table snapshot. It supports capabilities such as ACID transactions, schema enforcement and version history, subject to the installed Delta version and configured features.

A typical Silver table path looks like:

```text
gs://YOUR_BUCKET/silver/oms_db/order_items/
    _delta_log/
    part-....snappy.parquet
    ...
```

Do not delete `_delta_log/`. It is essential metadata for the Delta table. Do not treat a Delta table as just a folder of unrelated Parquet files.

### Delta Lake compatibility

The supplied cluster setup uses Dataproc image family 2.2 and selects the Delta Lake optional component. The Delta optional component is available on Dataproc 2.2 images from version 2.2.46 onward. When creating a cluster, choose an image version that supports the Delta component and confirm it appears in the optional-components selector. Do not assume an older 2.2 image automatically contains it.

## 6. Project files and notebooks

```text
dataproc-silver/
├── README.md
├── architecture/
│   ├── silver-processing.mmd
│   └── silver-processing.png
├── image/
│   ├── cluster_img.png
│   ├── created_cluster_setup_ui_once.png
│   ├── create_cluster_withdelta_fjpte.png
│   ├── dataproc_jupiter_lab_img.png
│   ├── deattch notebook once it is ocm.png
│   ├── run the cluster likt thisi.png
│   ├── spark_ui_for_8 cores cpu.png
│   └── gcs_silver_layer_bucket_blurred.png
└── notebooks/
    ├── oms_db_append_only(4)_partitionby_updated.ipynb
    ├── payment_append(2)_partitionby_updated.ipynb
    ├── warehouse_append(2)_partitionby_updated.ipynb
    └── logistics_append(2)_partitionby_updated.ipynb
```

The empty placeholder folders (`jobs`, `data_quality`, `delta_config`) were removed because the supplied notebooks currently contain the transformation implementation and those folders contained no implementation files. The transformation notes and table-level descriptions from the previous documentation have been consolidated into this README.

### Notebook inventory

| Notebook | Source database | Business tables |
|---|---|---:|
| `oms_db_append_only(4)_partitionby_updated.ipynb` | `ecommerce_oms_db` | 11 |
| `payment_append(2)_partitionby_updated.ipynb` | `ecommerce_payment_db` | 14 |
| `warehouse_append(2)_partitionby_updated.ipynb` | `ecommerce_warehouse_db` | 7 |
| `logistics_append(2)_partitionby_updated.ipynb` | `ecommerce_logistics_db` | 8 |
| **Total** | **Four existing databases** | **40** |

**Notebook code preservation:** the four `.ipynb` files in this updated ZIP have the same contents as the uploaded notebooks. No notebook cell, SQL expression, transformation, watermark logic or path was edited as part of this documentation update.

## 7. Business transformations across the 40 tables

The following describes the transformation intent documented for the supplied notebooks. The exact runtime result must still be checked by executing the notebooks against your Bronze data.

### 7.1 OMS database — 11 tables

| Table | Why the table matters | Silver transformation intent |
|---|---|---|
| `marketplaces` | Identifies sales channels such as marketplaces. | Trim configured text fields and convert empty strings to NULL. |
| `sellers` | Identifies marketplace sellers. | Standardise seller status, trim text and validate/lowercase email addresses. |
| `customers` | Stores customer information for orders and service. | Standardise text/status, lowercase email and clean phone characters. |
| `customer_addresses` | Supports delivery and customer geography. | Standardise city/state and clean postal codes. |
| `categories` | Groups products for reporting. | Standardise category names and clean configured text. |
| `products` | Product catalogue and sales analysis. | Standardise brand names and trim descriptions. |
| `seller_listings` | Seller-specific product prices and availability. | Standardise listing status, validate positive prices, round amounts and derive price-above-cost indicator. |
| `orders` | Central order lifecycle and customer purchase facts. | Standardise order/payment fields, validate non-negative amounts, derive delivery date and seven-day replacement expiry where applicable. |
| `order_items` | Product-level detail for each order. | Validate positive quantity, round amounts and derive line total from quantity × unit price. |
| `order_status_history` | Tracks the history of order status changes. | Standardise new status values and trim remarks. |
| `replacement_return_requests` | Tracks replacement and return requests. | Standardise request type/status and clean reason text. |

### 7.2 Payment database — 14 tables

| Table | Why the table matters | Silver transformation intent |
|---|---|---|
| `payment_methods` | Defines payment modes and providers. | Standardise method type and provider text. |
| `payment_transactions` | Records payment attempts/transactions and gateway outcomes. | Standardise gateway/status/mode, validate non-negative amounts and round money. |
| `payment_attempts` | Tracks retries and payment attempt outcomes. | Standardise status, validate positive attempt number and round amount. |
| `cod_collection_records` | Captures COD collection at the relevant payment stage. | Standardise status, round expected/collected amounts and derive difference. |
| `fund_accounts` | Represents nodal/fund/bank accounts. | Standardise account name, bank name and account type. |
| `fund_account_transactions` | Tracks fund-account credits/debits. | Standardise transaction type and credit/debit indicator; retain amount for recognised indicators. |
| `rcn_records` | Supports reconciliation records between expected and reported amounts. | Standardise source/status, round expected and RCN amounts, derive variance. |
| `bank_statement_headers` | Represents bank statement periods. | Validate statement start/end order and derive a validity flag. |
| `bank_statement_lines` | Contains individual bank statement entries. | Round credit/debit values and derive entry type. |
| `refunds` | Tracks customer refunds. | Standardise refund status, clean reason and round refund amount. |
| `commission_rules` | Defines marketplace commission calculations. | Round rates and validate effective date range. |
| `seller_settlement_batches` | Groups seller settlement calculations. | Standardise status, round components, calculate expected net payable and variance. |
| `seller_settlement_lines` | Explains each seller settlement line. | Standardise line status, round sales/deductions and calculate expected payable. |
| `seller_payout_transactions` | Tracks money paid to sellers. | Standardise payout status and round payout amount. |

### 7.3 Warehouse database — 7 tables

| Table | Why the table matters | Silver transformation intent |
|---|---|---|
| `warehouses` | Identifies warehouse locations and capabilities. | Standardise city/state, warehouse type and status. |
| `inventory` | Tracks stock availability and reservations. | Validate non-negative available/reserved/damaged quantities and derive total recorded quantity. |
| `inventory_movements` | Tracks stock movement events. | Standardise movement type, use absolute movement quantity and trim references. |
| `warehouse_orders` | Tracks warehouse fulfilment work. | Standardise fulfilment status and derive completion-date sequence validation. |
| `picking_packing` | Tracks picking and packing activity. | Standardise status, validate picked/packed quantities and derive packed-not-over-picked flag. |
| `shipments` | Represents shipment fulfilment records. | Standardise status, round shipping cost and validate dispatch/delivery dates. |
| `shipment_tracking_events` | Captures shipment tracking events. | Standardise event status/location and trim descriptions. |

### 7.4 Logistics database — 8 tables

| Table | Why the table matters | Silver transformation intent |
|---|---|---|
| `logistics_partners` | Identifies courier and logistics partners. | Standardise partner name/type/status. |
| `partner_service_areas` | Defines delivery service geography. | Standardise city/state and clean postal codes. |
| `logistics_shipments` | Tracks logistics shipment records. | Standardise shipment status and trim tracking numbers. |
| `delivery_attempts` | Tracks delivery attempts and outcomes. | Standardise attempt status and recipient relation; source failure reason is preserved by the current expression. |
| `cod_collections` | Tracks COD money collected by logistics. | Standardise status, round expected/collected amounts and derive difference. |
| `cod_remittances` | Tracks COD money remitted to the marketplace/bank. | Standardise status, trim bank reference and round remitted amount. |
| `reverse_logistics` | Tracks return pickup and reverse movement. | Standardise return type/pickup status and derive date-sequence validation. |
| `logistics_invoices` | Tracks courier charges and invoices. | Standardise invoice status, round freight/COD fees and derive total invoice amount. |

## 8. Incremental processing and watermark metadata

The notebooks use a shared Delta control path:

```text
gs://YOUR_BUCKET/silver/_control/silver_metadata_watermark/
```

The control table stores metadata such as:
- `table_name`
- `watermark_column`
- `last_timestamp`

The general incremental pattern in the notebooks is:

1. Read the previous watermark from the Delta metadata table.
2. Read the table's Bronze Parquet data.
3. Filter rows where the configured watermark timestamp is greater than the previous timestamp.
4. Determine the latest timestamp in the extracted incremental rows.
5. Apply the table's cleaning and validation logic.
6. Write the output to the table's Silver Delta path.
7. Update the shared metadata after a successful write.

### Important operational caveats

- A strict `>` watermark filter can miss late-arriving records whose timestamp is older than or equal to the stored watermark.
- If the Silver append succeeds but metadata update fails, a retry can append the same records again. Append-only is not exactly-once.
- Static/reference tables may be read as full snapshots; repeated append can create duplicates unless the notebook's logic handles them.
- NULL watermark values are not selected by a strict timestamp `>` filter.
- Validate that each notebook's configured watermark column exists in the Bronze schema.
- A partition column is not necessarily the same as the watermark column.
- Do not manually edit Delta `_delta_log` files or delete the control table to resolve a failure.

## 9. GCS folder structure

![GCS Silver layer browser screenshot with bucket name blurred](image/gcs_silver_layer_bucket_blurred.png)

The intended layout is:

```text
gs://YOUR_BUCKET/
├── bronze/
│   ├── oms_db/<table>/
│   ├── payment_db/<table>/
│   ├── warehouse_db/<table>/
│   └── logistics_db/<table>/
└── silver/
    ├── oms_db/<table>/
    ├── payment_db/<table>/
    ├── warehouse_db/<table>/
    ├── logistics_db/<table>/
    ├── _control/silver_metadata_watermark/
    └── _quarantine/<database>/<table>/
```

GCS is object storage. The folders shown in the Console are prefixes inferred from object names. Spark accesses GCS through `gs://` paths using the Dataproc Cloud Storage connector; a local FUSE mount is not required.

**Bucket-name note:** The bucket name is blurred in the screenshot only. The notebooks currently contain the bucket name/path values that were present in the uploaded source. If you use the same bucket, verify the paths match. If you use a different bucket, you must update the notebook configuration/path cells yourself before execution; this documentation update deliberately did not modify them.

---

# PART B — Google Cloud Console setup (UI only)

## 10. Before creating Dataproc

You need:
- A Google Cloud project.
- Billing linked to that project.
- Bronze Parquet objects already uploaded to GCS.
- A target GCS bucket/prefix for Silver.
- Permission to enable APIs and create service accounts/Dataproc clusters.
- A region selected for both the cluster and data.

The uploaded project setup used these example settings. Confirm that they still match your project before selecting them:

| Setting | Project example |
|---|---|
| Region | `asia-south1` |
| Zone | `asia-south1-b` |
| Cluster name | `ecommerce-jupyter` |
| Machine type | `n2-standard-4` |
| Master boot disk | 50 GB, standard persistent disk |
| Dataproc image family | 2.2 Debian 12 |
| Optional components | Jupyter and Delta Lake |
| Cluster shape | Single-node for the initial pilot |

For the Delta Lake optional component, select a Dataproc 2.2 image version that supports Delta (2.2.46 or later). Confirm the component is available for the selected image version in the Console.

## 11. Enable the required Google Cloud APIs

Open Google Cloud Console and select the correct project.

1. Open **Navigation menu → APIs & Services → Library**.
2. Search for each API below.
3. Open the API result.
4. Click **Enable** if it is not already enabled.
5. Wait for activation before moving to the next API.

### APIs required/recommended for this Dataproc Silver stage

| API name in Console | API service name | Why it is needed | Status |
|---|---|---|---|
| Dataproc API | `dataproc.googleapis.com` | Create, manage and operate Dataproc clusters. | Required |
| Compute Engine API | `compute.googleapis.com` | Creates the VM resources used by the cluster. | Required |
| Cloud Storage API | `storage.googleapis.com` | Spark reads Bronze and writes Silver objects in GCS. | Required |
| Cloud Logging API | `logging.googleapis.com` | Sends cluster/job logs to Cloud Logging. | Recommended for operations; commonly enabled with Dataproc setup |
| Cloud Monitoring API | `monitoring.googleapis.com` | Exposes metrics and monitoring integration. | Recommended |
| Service Usage API | `serviceusage.googleapis.com` | API enablement and service usage management. | Needed for API administration; often already enabled |
| Cloud Resource Manager API | `cloudresourcemanager.googleapis.com` | Project metadata and project IAM operations in setup workflows. | Recommended for project administration |
| Identity and Access Management (IAM) API | `iam.googleapis.com` | Create/manage service accounts and IAM bindings. | Needed for IAM administration |
| IAM Service Account Credentials API | `iamcredentials.googleapis.com` | Service-account impersonation/token creation if you use impersonation. | Conditional; not required for a normal attached VM service account |

**You do not need to enable BigQuery API or BigQuery Storage API just to read GCS Bronze and write GCS Silver.** Enable those later only if a Spark notebook will directly read/write BigQuery or you start the BigQuery Gold stage.

## 12. Understand the three different identities

Do not confuse the human user, Dataproc service agent and Dataproc cluster VM service account.

| Identity | Created by | What it does |
|---|---|---|
| Your human Google account | You / organisation | Uses Console to create project resources and operate the cluster. |
| Dataproc service agent | Google automatically | Manages Dataproc control-plane resources such as cluster VMs. |
| Cluster VM service account | Existing default account or created by you | Identity used by Spark code running on the cluster to access GCS and Google APIs. |

### 12.1 Dataproc service agent

Google creates a service agent similar to:

```text
service-PROJECT_NUMBER@dataproc-accounts.iam.gserviceaccount.com
```

It should have the Google-managed **Dataproc Service Agent** role (`roles/dataproc.serviceAgent`). Do not use it as the Spark notebook's workload identity and do not remove its Google-managed role.

### 12.2 Cluster VM service account

The original project documentation identified the Compute Engine default service account as the cluster VM identity unless a custom one is selected. For a cleaner least-privilege setup, create a dedicated account for the cluster.

## 13. Create a dedicated Dataproc VM service account in Console

1. Open **Navigation menu → IAM & Admin → Service Accounts**.
2. Confirm the correct project is selected.
3. Click **Create Service Account**.
4. Service account name: `ecommerce-dataproc-silver`.
5. Service account ID: accept the generated ID or use `ecommerce-dataproc-silver`.
6. Description: `Runtime identity for e-commerce Dataproc Bronze-to-Silver Spark workloads`.
7. Click **Create and Continue**.
8. In project roles, add **Dataproc Worker** (`roles/dataproc.worker`).
9. Click **Continue**, then **Done**.
10. Copy the service account email from the service-account details page.

The email will look like:

```text
ecommerce-dataproc-silver@YOUR_PROJECT_ID.iam.gserviceaccount.com
```

Do not create or download a JSON key for this attached cluster identity. Dataproc can provide the VM service account credentials to the workload through Application Default Credentials.

## 14. Grant GCS access to the cluster service account

The cluster identity needs different permissions on the source and destination buckets/prefixes.

### 14.1 Bronze bucket — read access

1. Open **Cloud Storage → Buckets**.
2. Open the bucket containing the Bronze data.
3. Open **Permissions**.
4. Click **Grant access**.
5. In **New principals**, paste the `ecommerce-dataproc-silver` service account email.
6. Select **Storage Object Viewer** (`roles/storage.objectViewer`).
7. Save.

This grants object read/list access needed to read the Bronze Parquet files. If the same bucket holds both Bronze and Silver, you can grant different roles on the same bucket, but bucket-level IAM applies across the bucket rather than only one folder prefix.

### 14.2 Silver bucket — write access

If Silver is in the same bucket, grant the same service account a second role on that bucket:

1. Stay on the bucket's **Permissions** tab.
2. Click **Grant access**.
3. Enter the same service account email.
4. Select **Storage Object Admin** (`roles/storage.objectAdmin`).
5. Save.

If Bronze and Silver are in separate buckets, grant Object Admin only on the Silver bucket.

Why Object Admin for Silver? Delta writes and commits can require creating, reading, updating and deleting objects. A create-only permission may not be enough for all Delta commit/overwrite operations. Use a narrower custom role only after validating the exact Delta/GCS operations.

### 14.3 Dataproc staging and temporary storage

Dataproc also uses a staging/temp bucket or staging area for cluster and job operations. The selected cluster VM service account must have the permissions required by the Dataproc Worker role and access to the staging/temp objects. Do not remove the Dataproc-managed staging access. If you use a custom staging bucket, grant the cluster VM service account the necessary object permissions on that bucket as well.

## 15. Grant the human user permissions to create and operate the cluster

The human account creating the cluster is not the same as the cluster VM service account.

Ask the project administrator to grant these roles to your Google user:

| Role | Where to grant | Why |
|---|---|---|
| Dataproc Editor (`roles/dataproc.editor`) | Project | Create, view, update and delete Dataproc clusters. |
| Service Account User (`roles/iam.serviceAccountUser`) | On the selected cluster VM service account | Allows the human user to attach that service account to the cluster. |
| Service Usage Admin (`roles/serviceusage.serviceUsageAdmin`) | Project, only if you must enable APIs | Enables required APIs. |
| Compute Network User (`roles/compute.networkUser`) | Shared VPC host project/network, only if using Shared VPC | Allows use of shared network resources. |

Console steps to grant a role:
1. Open **IAM & Admin → IAM**.
2. Click **Grant access**.
3. Enter the user's email address.
4. Select the role by its exact name.
5. Save.

For Service Account User, it is preferable to grant access directly on the selected service account:
1. Open **IAM & Admin → Service Accounts**.
2. Select `ecommerce-dataproc-silver`.
3. Open **Permissions**.
4. Click **Grant access**.
5. Add the human user's email.
6. Grant **Service Account User**.
7. Save.

Do not grant Owner or Editor at project level as a shortcut when narrower roles are sufficient.

## 16. Create the Dataproc cluster in Google Cloud Console

The cluster is the compute environment where Spark runs. For the first validation, use the single-node pilot configuration from the original project notes. Scale only after the first notebook succeeds and you have measured runtime and memory.

### 16.1 Open the cluster creation page

1. Open Google Cloud Console.
2. Select the project containing the Bronze bucket.
3. Open **Navigation menu → Dataproc → Clusters**.
4. Confirm the selected region is `asia-south1`.
5. Click **Create cluster**.
6. Select the cluster-on-Compute-Engine option if the Console asks for a cluster type.

### 16.2 Configure cluster basics

Set the following:

| Field | Value |
|---|---|
| Cluster name | `ecommerce-jupyter` |
| Region | `asia-south1` |
| Zone | `asia-south1-b` |
| Image version | A 2.2 Debian 12 image that supports the Delta optional component (2.2.46 or later) |
| Cluster mode | Single node for initial pilot |

### 16.3 Configure compute

1. Expand the cluster configuration/Nodes section.
2. Select a master machine type such as `n2-standard-4` for the initial project pilot.
3. Set the master boot disk to 50 GB standard persistent disk.
4. For a single-node pilot, select the single-node configuration or set worker count to zero as the UI permits.
5. Review machine and disk pricing in the Console before creating the cluster.

A single-node cluster is suitable for a small learning/pilot workload, not a guarantee that 10 GB or larger processing will fit comfortably. Increase memory, disk and worker count based on observed Spark UI metrics and job failures.

### 16.4 Configure optional components

1. Expand **Additional configuration**.
2. Find **Optional components**.
3. Select **Jupyter Notebook / JupyterLab**.
4. Select **Delta Lake**.
5. If Delta is not listed, verify the selected Dataproc image version supports it (2.2.46 or later) and choose a compatible image.
6. Save the optional component selection.

### 16.5 Enable Component Gateway

1. In the cluster networking or component access section, enable **Component Gateway**.
2. Component Gateway provides secure links to supported web interfaces such as JupyterLab and Spark History/monitoring UIs.
3. Do not open notebook ports to the public internet as a workaround.

Jupyter's optional component requires Component Gateway to access the Jupyter UI through the Console.

### 16.6 Configure staging bucket and identity

1. In the storage/staging section, select the existing GCS bucket as the Dataproc staging bucket if the form exposes that field.
2. Under security/identity, choose the dedicated `ecommerce-dataproc-silver` VM service account.
3. Confirm it has `roles/dataproc.worker` on the project.
4. Confirm Bronze Object Viewer and Silver Object Admin bucket permissions are granted.
5. Confirm the selected service account has access to the staging/temp bucket.

### 16.7 Create and wait

1. Review the cluster summary.
2. Click **Create**.
3. Return to **Dataproc → Clusters**.
4. Wait until the cluster state becomes **Running**.
5. If creation fails, open the cluster details and inspect the operation/error message and Cloud Logging entries.

![Dataproc cluster creation screenshot](image/created_cluster_setup_ui_once.png)

![Dataproc cluster configuration screenshot](image/create_cluster_withdelta_fjpte.png)

## 17. Open JupyterLab from the Dataproc Console

1. Open **Dataproc → Clusters**.
2. Click the cluster name `ecommerce-jupyter`.
3. Open the **Web Interfaces** or **Component Gateway** section.
4. Find **JupyterLab**.
5. Click the JupyterLab link.
6. Wait for the notebook interface to load.

![Dataproc JupyterLab screenshot](image/dataproc_jupiter_lab_img.png)

If JupyterLab does not appear:
- Confirm the cluster is Running.
- Confirm Jupyter optional component was selected at cluster creation.
- Confirm Component Gateway is enabled.
- Check cluster creation logs and component installation logs.
- Confirm your human account can view/use the cluster.

## 18. Upload and open the four notebooks

The notebook files are stored locally in this repository under `notebooks/`.

1. In JupyterLab, use the file browser.
2. Select **Upload Files**.
3. Upload the four `.ipynb` files from the local `notebooks/` folder.
4. Wait for each upload to finish.
5. Open the OMS notebook first.
6. Confirm the notebook kernel is the Dataproc **PySpark** kernel.
7. Do not start an unrelated local Python kernel for Spark transformations.

![Notebook upload and execution screenshot](image/cluster_img.png)

The project notebooks contain hardcoded GCS bucket paths matching the uploaded project configuration. Before execution, compare the bucket name and Bronze/Silver prefixes in the notebook configuration cells with the actual GCS bucket. The code was not changed in this update.

## 19. Verify Spark and Delta are available before processing

Run a small verification cell in the PySpark notebook:

```python
print("Spark version:", spark.version)
print("Application ID:", spark.sparkContext.applicationId)
print("Default parallelism:", spark.sparkContext.defaultParallelism)
```

Verify Delta classes can be imported:

```python
from delta.tables import DeltaTable
print("Delta Lake Python API is importable")
```

If the import fails, stop before running the business transformations. Recreate or configure the cluster with a compatible Delta optional component/image. Do not silently install a random Delta version into a running cluster because Spark and Delta versions must be compatible.

## 20. Verify Bronze access from the notebook

Run a small read/list test first:

```python
bronze_root = "gs://YOUR_BUCKET/bronze/"

bronze_items = (
    spark.read
    .format("binaryFile")
    .load(bronze_root)
    .select("path")
    .limit(10)
)

bronze_items.show(truncate=False)
```

If the path contains a large number of objects, use a narrower table prefix instead of scanning the entire Bronze root:

```python
sample_path = "gs://YOUR_BUCKET/bronze/oms_db/customers/"
df_sample = spark.read.parquet(sample_path)
df_sample.printSchema()
df_sample.show(5, truncate=False)
```

Replace `YOUR_BUCKET` with the real bucket name. These are verification cells; they do not alter the uploaded notebook files.

A successful read confirms:
- The cluster has network access to GCS.
- The attached VM service account can read the Bronze objects.
- The path exists and contains readable Parquet data.

## 21. Run the notebooks in the correct order

Run one notebook at a time for the first validation. Do not run all four simultaneously on a small single-node cluster.

Recommended order:

1. OMS notebook.
2. Payment notebook.
3. Warehouse notebook.
4. Logistics notebook.

For each notebook:
1. Open the notebook.
2. Confirm the PySpark kernel.
3. Review the initial configuration and GCS paths.
4. Use **Run → Run All Cells** or execute cells from top to bottom.
5. Watch the cell execution indicator.
6. Wait for every cell to finish.
7. If a cell fails, read the full error before continuing.
8. Verify the corresponding Silver table in GCS.
9. Verify the shared metadata Delta table has been updated as expected.
10. Continue to the next notebook only after the current notebook is validated.

![Example Dataproc notebook execution](image/run%20the%20cluster%20likt%20thisi.png)

### Important: avoid accidental duplicate execution

Some notebooks use append writes. If a notebook partially completes and you run it again, duplicate rows may be appended if the notebook's metadata/write logic does not make the operation idempotent. Before rerunning:
- Identify the last completed table/cell.
- Inspect its Silver output.
- Inspect the watermark metadata.
- Decide whether the table needs a safe rerun, deduplication or controlled cleanup.
- Never delete `_delta_log` manually.

## 22. Verify Delta output in GCS Console

After the OMS notebook completes:

1. Open Google Cloud Console.
2. Navigate to **Cloud Storage → Buckets**.
3. Open the bucket containing your Silver output.
4. Open `silver/`.
5. Open `oms_db/`.
6. Open a table folder, for example `order_items/`.
7. Confirm `_delta_log/` exists.
8. Confirm Parquet part files exist.
9. Open `_delta_log/` and confirm commit JSON/checkpoint files are present as appropriate.
10. Repeat for the remaining tables and databases.

![GCS Silver layer browser with bucket name blurred](image/gcs_silver_layer_bucket_blurred.png)

A directory that contains Parquet files but no `_delta_log/` is not sufficient evidence that a valid Delta table was committed.

## 23. Verify Silver data with Spark

Read a Silver Delta table in the notebook:

```python
silver_path = "gs://YOUR_BUCKET/silver/oms_db/order_items/"

df_silver = spark.read.format("delta").load(silver_path)

print("Silver row count:", df_silver.count())
df_silver.printSchema()
df_silver.show(10, truncate=False)
```

Perform basic data-quality checks:

```python
from pyspark.sql import functions as F

df_silver.select(
    F.count("*").alias("row_count"),
    F.countDistinct("order_item_id").alias("distinct_order_item_ids"),
    F.sum(F.col("quantity").isNull().cast("int")).alias("null_quantity_rows")
).show()
```

Use the actual primary-key and column names in the table being checked. Do not copy the sample column names to unrelated tables.

## 24. Monitor Spark jobs

### 24.1 Spark UI from Jupyter

Use the Spark UI link shown in the notebook/Spark application output, or the Dataproc cluster's Component Gateway if Spark UI is exposed there.

![Spark UI example from the project](image/spark_ui_for_8%20cores%20cpu.png)

Inspect:
- Jobs: whether Spark actions completed.
- Stages: whether any stage failed or is slow.
- Executors: executor memory, cores and task activity.
- SQL: query plans and execution details.
- Environment: Spark and Delta configuration.

### 24.2 Dataproc cluster monitoring

1. Open **Dataproc → Clusters**.
2. Select the cluster.
3. Review cluster state and VM information.
4. Open Cloud Logging for driver/executor logs if available.
5. Open Cloud Monitoring to inspect CPU, memory and disk metrics.

## 25. Detach notebooks and stop/delete the cluster

When finished:
1. Save each notebook.
2. In JupyterLab, close notebook tabs.
3. Use the notebook kernel menu to shut down kernels if no longer needed.
4. Return to Dataproc → Clusters.
5. If you will continue shortly, stop the cluster if supported by your cluster configuration.
6. If the pilot is complete and you do not need the cluster, delete it.
7. Confirm the deletion.

![Notebook detach/close screenshot](image/deattch%20notebook%20once%20it%20is%20ocm.png)

**Cost warning:** Dataproc VM compute and attached disks can incur charges while the cluster exists. Deleting the cluster stops cluster VM charges, but GCS data and other retained resources remain and can continue to incur storage charges. Check Billing → Reports after testing.

## 26. Initial validation plan

Start with a small representative Bronze dataset before running all available data.

### Before running
- [ ] Airflow has completed the required Bronze ingestion.
- [ ] Bronze Parquet exists for all required tables.
- [ ] Dataproc cluster is Running.
- [ ] Correct service account is attached.
- [ ] Dataproc Worker role is granted.
- [ ] Bronze Object Viewer is granted.
- [ ] Silver Object Admin is granted.
- [ ] Jupyter and Delta components are installed.
- [ ] Component Gateway is enabled.
- [ ] Spark version and Delta import test succeed.
- [ ] Notebook GCS paths match the real bucket.
- [ ] Shared watermark Delta table path is correct.

### During execution
- [ ] Run notebooks one at a time for the first pilot.
- [ ] Monitor notebook cell output.
- [ ] Inspect Spark UI for failed jobs and memory pressure.
- [ ] Record table row counts and exceptions.
- [ ] Do not rerun append cells blindly.

### After execution
- [ ] Verify all expected Silver table prefixes.
- [ ] Verify `_delta_log/` and Parquet data files.
- [ ] Read the Delta tables with Spark.
- [ ] Compare Bronze and Silver counts, accounting for quarantine/filter rules.
- [ ] Check primary-key nulls and duplicates.
- [ ] Check watermark metadata updates.
- [ ] Check monetary and business reconciliation totals.
- [ ] Record the run's outcome before moving to BigQuery Gold.

## 27. Troubleshooting

| Symptom | Likely cause | What to check |
|---|---|---|
| Dataproc API disabled | API not enabled in the selected project | APIs & Services → Enabled APIs |
| Cluster creation permission denied | Human user lacks Dataproc/Service Account User role | IAM role grants and selected VM service account |
| VM service account permission denied | Missing Dataproc Worker role | IAM → service account role grants |
| GCS 403 on Bronze read | Missing Object Viewer on Bronze bucket | Bucket → Permissions |
| GCS 403 on Silver write | Missing object write/update permissions | Bucket → Permissions; Delta may need Object Admin |
| Staging bucket error | Cluster identity lacks staging/temp bucket access | Dataproc staging bucket IAM |
| JupyterLab link missing | Jupyter optional component or Component Gateway not enabled | Cluster configuration |
| `delta.tables` import error | Delta component not installed or image too old | Dataproc image version and optional components |
| Path not found | Bucket/table prefix mismatch or Bronze not uploaded | Cloud Storage browser and notebook path |
| Notebook kernel dies | Insufficient memory or executor/driver pressure | Spark UI, cluster machine size and logs |
| Duplicate Silver records after retry | Append operation repeated | Check table watermark and previous output before rerun |
| Watermark not updated | Metadata write failed or no rows were processed | Control Delta table and notebook output |

## 28. What is complete and what still needs runtime verification?

This repository contains four table-specific notebooks and documentation for the intended Bronze-to-Silver workflow. The notebook files were not executed by this documentation update.

| Validation | Status of this documentation update |
|---|---|
| Four notebooks retained without code edits | Verified by file comparison |
| Notebook syntax/runtime on Dataproc | Not executed here |
| Dataproc cluster creation | Not executed here |
| JupyterLab access | Not executed here |
| Bronze GCS read permissions | Must be verified on the user's cluster |
| Silver Delta writes | Not executed here |
| All 40 table row counts and reconciliation | Not executed here |
| BigQuery external table compatibility | Must be validated after Delta output exists |

Do not describe the Silver layer as production-validated until the notebooks have run successfully on the actual Dataproc cluster and the output, watermarks, duplicates, null handling and business totals have been checked.

## 29. Official Google Cloud references

These are external vendor documentation links for current product behavior:
- [Dataproc cluster service accounts](https://cloud.google.com/dataproc/docs/concepts/configuring-clusters/service-accounts)
- [Dataproc IAM roles](https://cloud.google.com/iam/docs/roles-permissions/dataproc)
- [Dataproc optional components](https://cloud.google.com/dataproc/docs/concepts/components/overview)
- [Jupyter optional component and Component Gateway](https://cloud.google.com/dataproc/docs/concepts/components/jupyter)
- [Create a Dataproc cluster using the Console](https://cloud.google.com/dataproc/docs/quickstarts/quickstart-console)
- [Cloud Storage IAM roles](https://cloud.google.com/storage/docs/access-control/iam-roles)
- [Cloud Storage bucket permissions](https://cloud.google.com/storage/docs/access-control/iam)
- [Dataproc logging and monitoring](https://cloud.google.com/dataproc/docs/guides/monitoring)

---

## 30. Start here — beginner execution order

1. Confirm that the Bronze Parquet data exists in GCS.
2. Enable the Dataproc, Compute Engine and Cloud Storage APIs.
3. Create the dedicated Dataproc service account.
4. Grant Dataproc Worker, Bronze Object Viewer and Silver Object Admin permissions.
5. Create a Dataproc cluster with a compatible image, Jupyter, Delta and Component Gateway.
6. Wait for the cluster to become Running.
7. Open JupyterLab from the cluster's Web Interfaces.
8. Upload the four notebooks.
9. Verify Spark and Delta imports.
10. Read one small Bronze table.
11. Run the OMS notebook first.
12. Verify the Silver Delta output and `_delta_log`.
13. Continue with Payment, Warehouse and Logistics.
14. Validate the 40 tables and business totals.
15. Delete the cluster when the work is finished to avoid unnecessary compute charges.
