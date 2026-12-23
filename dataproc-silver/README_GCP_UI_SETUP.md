# GCP Setup Guide – Google Cloud Console UI

## 1. Overview

This document explains how to configure the E-Commerce Data Lake project using the Google Cloud Console UI, without requiring command-line setup.

**Project architecture:**

SQL Server → GCS Bronze → Dataproc / JupyterLab / PySpark → GCS Silver (Delta Lake) → BigQuery → Metabase

## 2. GCP Project Configuration

| Setting | Value |
|---|---|
| Project ID | `project-d4c8338f-55fd-48a5-813` |
| Project Number | `285762981850` |
| Region | `asia-south1` |
| Zone | `asia-south1-b` |
| GCS Bucket | `ecommerce-data-lake-shaik-2026` |
| Dataproc Cluster | `ecommerce-jupyter` |
| Machine Type | `n2-standard-4` |
| Boot Disk | 50 GB |
| Dataproc Image | `2.2-debian12` |

## 3. Create or Select a GCP Project

1. Open https://console.cloud.google.com/
2. Click the project selector at the top.
3. Select the existing project or click **New Project**.
4. Enter the project name.
5. Create the project.
6. Select the project and verify the Project ID.

If using an existing project, do not create another one.

## 4. Configure Billing

1. Navigate to **Billing**.
2. Select the billing account.
3. Link the required GCP project.
4. Verify that the project has an active billing account.

Monitor usage through Billing → Reports.

## 5. Enable Required APIs

Navigate to:

**Navigation Menu → APIs & Services → Library**

Search for and enable the following APIs:

| API | Purpose |
|---|---|
| Dataproc API | Dataproc cluster management |
| Compute Engine API | Cluster VM creation |
| Cloud Storage API | GCS access |
| IAM API | IAM and service accounts |
| IAM Service Account Credentials API | Service-account credential operations |
| Cloud Resource Manager API | Project resource and IAM management |
| Service Usage API | API enablement and management |
| Cloud Logging API | Logs |
| Cloud Monitoring API | Monitoring |
| BigQuery API | Future data warehouse setup |
| BigQuery Storage API | BigQuery data access |

For each API:

1. Search the API name.
2. Open the API result.
3. Click **Enable**.
4. Wait for activation.

Some APIs may already be enabled.

## 6. Service Account Configuration

Navigate to:

**Navigation Menu → IAM & Admin → Service Accounts**

### 6.1 Identify the Dataproc Service Agent

Google automatically creates the Dataproc service agent.

For this project:

`service-285762981850@dataproc-accounts.iam.gserviceaccount.com`

Its purpose is to manage Dataproc control-plane operations.

Its Google-managed role is:

`roles/dataproc.serviceAgent`

Do not use this service agent as the Spark workload identity.

### 6.2 Identify the Compute Engine Default Service Account

The existing default Compute Engine service account is:

`285762981850-compute@developer.gserviceaccount.com`

This is the VM identity used by the existing cluster unless another service account was selected during creation.

### 6.3 Create a Dedicated Dataproc Service Account (Optional)

1. Open IAM & Admin → Service Accounts.
2. Click **Create Service Account**.
3. Enter:

   Name: `dataproc-cluster-sa`

   Description: `Service account for Dataproc cluster workloads`

4. Click Create and Continue.
5. Assign the role **Dataproc Worker** (`roles/dataproc.worker`) at the project level.
6. Complete the creation.

Email:

`dataproc-cluster-sa@project-d4c8338f-55fd-48a5-813.iam.gserviceaccount.com`

When using this dedicated identity, grant it GCS bucket permissions in the next section.

### 6.4 User Permissions

The person creating the cluster also needs appropriate permissions.

Typical roles include:

- Dataproc Editor.
- Service Account User on the selected VM service account.
- Service Usage Admin if enabling APIs.
- Other required Compute permissions according to the organization's IAM policy.

Avoid assigning Owner simply to bypass permission errors.

## 7. Create the GCS Bucket

Navigate to:

**Navigation Menu → Cloud Storage → Buckets**

1. Click **Create**.
2. Enter bucket name:

   `ecommerce-data-lake-shaik-2026`

3. Select location type: Region.
4. Select location: `asia-south1`.
5. Choose the required storage class.
6. Select the appropriate access-control settings.
7. Complete bucket creation.

If the bucket already exists, use the existing bucket.

### 7.1 Configure Bucket IAM Permissions

1. Open Cloud Storage → Buckets.
2. Click `ecommerce-data-lake-shaik-2026`.
3. Open the Permissions tab.
4. Click Grant Access.
5. Add the Dataproc VM service account:

   `285762981850-compute@developer.gserviceaccount.com`

6. Assign **Storage Object Admin** (`roles/storage.objectAdmin`) at bucket level.
7. Save.

If using the optional custom service account, grant the role to that identity instead.

This permission allows Spark to read Bronze objects and create or overwrite Silver objects.

It does not grant full bucket administration.

## 8. Create Dataproc Cluster

Navigate to:

**Navigation Menu → Dataproc → Clusters**

1. Click **Create Cluster**.
2. Select the appropriate cluster type and configuration.
3. Enter cluster name:

   `ecommerce-jupyter`

4. Select region: `asia-south1`.
5. Select zone: `asia-south1-b`.
6. Select image version: `2.2-debian12`.
7. Configure the master machine type: `n2-standard-4`.
8. Configure master boot disk:
   - Type: `pd-standard`
   - Size: 50 GB
9. Configure the optional components:
   - Jupyter
   - Delta
10. Enable Component Gateway.
11. Select the GCS staging bucket:

    `ecommerce-data-lake-shaik-2026`

12. Under security or identity settings, select the intended VM service account.
13. Verify the selected account has Dataproc Worker and GCS permissions.
14. Review the configuration.
15. Click Create.

The UI labels can differ slightly depending on the Dataproc cluster creation experience.

## 9. Access JupyterLab

1. Navigate to Dataproc → Clusters.
2. Open `ecommerce-jupyter`.
3. Open Web Interfaces or Component Gateway.
4. Click JupyterLab.
5. Upload the four project notebooks.
6. Select the Dataproc PySpark kernel.
7. Verify the Spark session before executing Spark transformations.

A PySpark kernel should be used for Spark workloads. If `spark` is not initialized, diagnose the kernel configuration rather than creating additional Spark sessions repeatedly.

## 10. Verify GCS Connectivity

In a notebook, after confirming the Spark session is initialized:

```python
path = "gs://ecommerce-data-lake-shaik-2026/bronze/"

fs = spark._jvm.org.apache.hadoop.fs.FileSystem.get(
    spark._jsc.hadoopConfiguration()
)

for item in fs.listStatus(
    spark._jvm.org.apache.hadoop.fs.Path(path)
):
    print(item.getPath().toString())
```

Successful listing confirms the Spark environment can access the bucket path.

## 11. Project Notebooks

The project contains four database-specific PySpark notebooks:

| Notebook | Database |
|---|---|
| OMS notebook | OMS |
| Payment notebook | Payment |
| Warehouse notebook | Warehouse |
| Logistics notebook | Logistics |

Each notebook reads Bronze data, performs the database-specific transformations and writes the required Delta output to Silver.

## 12. GCS Architecture

```text
ecommerce-data-lake-shaik-2026/
│
├── bronze/
│   ├── oms_db/
│   ├── payment_db/
│   ├── warehouse_db/
│   └── logistics_db/
│
├── silver/
│   ├── oms_db/
│   ├── payment_db/
│   ├── warehouse_db/
│   ├── logistics_db/
│   └── _control/
│
└── gold/
    ├── dimensions/
    ├── facts/
    └── aggregates/
```

## 13. Next Phase – BigQuery and Analytics

After the Dataproc and Silver-layer work, the next phase includes:

1. BigQuery project and dataset setup.
2. BigQuery external tables and GCS integration.
3. Silver-to-Gold transformations.
4. Fact and dimension modelling.
5. Surrogate keys and SCD Type 2.
6. BigQuery optimization and cost management.
7. Metabase connection to BigQuery.
8. Business dashboards for sales, payments, refunds, sellers and logistics.

**References**

- https://cloud.google.com/dataproc/docs
- https://cloud.google.com/storage/docs
- https://cloud.google.com/iam/docs
- https://cloud.google.com/bigquery/docs