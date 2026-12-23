# GCP Setup Guide – Cloud Shell CLI

## 1. Overview

This document explains how to configure the E-Commerce Data Lake infrastructure using Google Cloud Shell and the `gcloud` CLI.

All commands in this document are intended to run in **Google Cloud Shell**, unless explicitly mentioned otherwise.

## 2. Project Configuration

```bash
export PROJECT_ID="project-d4c8338f-55fd-48a5-813"
export PROJECT_NUMBER="285762981850"
export REGION="asia-south1"
export ZONE="asia-south1-b"
export BUCKET="ecommerce-data-lake-shaik-2026"
export CLUSTER="ecommerce-jupyter"

export DEFAULT_SA="${PROJECT_NUMBER}-compute@developer.gserviceaccount.com"
```

Configure the active project:

```bash
gcloud config set project "$PROJECT_ID"
gcloud config set dataproc/region "$REGION"
```

Verify:

```bash
gcloud config list
```

## 3. Enable Required APIs

```bash
gcloud services enable \
  dataproc.googleapis.com \
  compute.googleapis.com \
  storage.googleapis.com \
  iam.googleapis.com \
  iamcredentials.googleapis.com \
  cloudresourcemanager.googleapis.com \
  serviceusage.googleapis.com \
  logging.googleapis.com \
  monitoring.googleapis.com
```

Enable the APIs for the next BigQuery phase:

```bash
gcloud services enable \
  bigquery.googleapis.com \
  bigquerystorage.googleapis.com
```

Verify:

```bash
gcloud services list --enabled
```

## 4. Service Account Configuration

### 4.1 Identify the Dataproc Service Agent

```bash
gcloud iam service-accounts describe \
  "service-${PROJECT_NUMBER}@dataproc-accounts.iam.gserviceaccount.com"
```

The Dataproc service agent is Google-managed and uses:

`roles/dataproc.serviceAgent`

Do not create a replacement for this service agent.

### 4.2 Identify the Default Compute Engine Service Account

```bash
gcloud iam service-accounts describe "$DEFAULT_SA"
```

This is the default VM service account used by the existing cluster unless another account was selected.

### 4.3 Grant Dataproc Worker Role

```bash
gcloud projects add-iam-policy-binding "$PROJECT_ID" \
  --member="serviceAccount:${DEFAULT_SA}" \
  --role="roles/dataproc.worker"
```

### 4.4 Optional Dedicated Dataproc Service Account

Create a dedicated account:

```bash
gcloud iam service-accounts create dataproc-cluster-sa \
  --display-name="Dataproc Cluster Service Account"
```

Define its email:

```bash
export DATAPROC_SA="dataproc-cluster-sa@${PROJECT_ID}.iam.gserviceaccount.com"
```

Grant Dataproc Worker:

```bash
gcloud projects add-iam-policy-binding "$PROJECT_ID" \
  --member="serviceAccount:${DATAPROC_SA}" \
  --role="roles/dataproc.worker"
```

If using this account, grant the GCS permissions in Section 6 and attach it during cluster creation.

### 4.5 Human User Permissions

The user running cluster-creation commands must have appropriate permissions, including:

- `roles/dataproc.editor`
- `roles/iam.serviceAccountUser` on the selected VM service account
- `roles/serviceusage.serviceUsageAdmin` when required to enable APIs
- Any additional required Compute permissions

Do not grant Owner as a shortcut.

## 5. Create GCS Bucket

Create the bucket:

```bash
gcloud storage buckets create \
  "gs://${BUCKET}" \
  --location="${REGION}"
```

If it already exists, do not recreate it.

Check the bucket:

```bash
gcloud storage buckets describe "gs://${BUCKET}"
```

Create the project prefixes by writing placeholder objects:

```bash
for folder in \
  bronze/oms_db \
  bronze/payment_db \
  bronze/warehouse_db \
  bronze/logistics_db \
  silver/oms_db \
  silver/payment_db \
  silver/warehouse_db \
  silver/logistics_db \
  silver/_control \
  gold/dimensions \
  gold/facts \
  gold/aggregates
do
  printf "" | gcloud storage cp - "gs://${BUCKET}/${folder}/.keep"
done
```

These placeholders make the prefixes visible. GCS itself is object-based rather than directory-based.

## 6. Grant GCS Permissions

Grant the existing default Compute Engine service account object access:

```bash
gcloud storage buckets add-iam-policy-binding \
  "gs://${BUCKET}" \
  --member="serviceAccount:${DEFAULT_SA}" \
  --role="roles/storage.objectAdmin"
```

For the optional custom service account, use this command instead:

```bash
gcloud storage buckets add-iam-policy-binding \
  "gs://${BUCKET}" \
  --member="serviceAccount:${DATAPROC_SA}" \
  --role="roles/storage.objectAdmin"
```

Grant access only to the identity actually used by the cluster.

### Verify Bucket Permissions

```bash
gcloud storage buckets get-iam-policy "gs://${BUCKET}"
```

### Why Storage Object Admin?

Spark requires permission to:

- Read Bronze objects.
- List objects.
- Write Silver output.
- Update and overwrite objects when required.

This role grants object-level administration, not full bucket administration.

## 7. Create Dataproc Cluster

### 7.1 Cluster Configuration

| Setting | Value |
|---|---|
| Cluster | `ecommerce-jupyter` |
| Region | `asia-south1` |
| Zone | `asia-south1-b` |
| Machine | `n2-standard-4` |
| Disk | 50 GB |
| Disk type | `pd-standard` |
| Image | `2.2-debian12` |
| Optional components | JUPYTER, DELTA |

### 7.2 Create Cluster Using Default VM Service Account

```bash
gcloud dataproc clusters create "$CLUSTER" \
  --region="$REGION" \
  --zone="$ZONE" \
  --single-node \
  --master-machine-type=n2-standard-4 \
  --master-boot-disk-type=pd-standard \
  --master-boot-disk-size=50GB \
  --image-version=2.2-debian12 \
  --optional-components=JUPYTER,DELTA \
  --enable-component-gateway \
  --bucket="$BUCKET" \
  --service-account="$DEFAULT_SA" \
  --scopes=https://www.googleapis.com/auth/cloud-platform \
  --max-idle=1h
```

### 7.3 Create Cluster Using Custom Service Account

If using the optional dedicated account, replace the service account argument:

```bash
--service-account="$DATAPROC_SA"
```

Use only one service account for a given cluster creation command.

## 8. Verify Cluster

```bash
gcloud dataproc clusters describe "$CLUSTER" \
  --region="$REGION"
```

List clusters:

```bash
gcloud dataproc clusters list \
  --region="$REGION"
```

## 9. Open JupyterLab

1. Open Google Cloud Console.
2. Navigate to Dataproc → Clusters.
3. Select `ecommerce-jupyter`.
4. Open Web Interfaces / Component Gateway.
5. Open JupyterLab.
6. Upload the four database notebooks.
7. Select the Dataproc PySpark kernel.
8. Verify the Spark session before executing notebook cells.

## 10. Verify GCS Connectivity from Dataproc

Run this inside the Dataproc PySpark notebook after the Spark session is available:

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

## 11. Project Notebooks

Four notebooks are maintained separately:

| Database | Bronze Source | Silver Destination |
|---|---|---|
| OMS | `bronze/oms_db/` | `silver/oms_db/` |
| Payment | `bronze/payment_db/` | `silver/payment_db/` |
| Warehouse | `bronze/warehouse_db/` | `silver/warehouse_db/` |
| Logistics | `bronze/logistics_db/` | `silver/logistics_db/` |

Each notebook reads Bronze data, performs its table-specific transformations and writes Delta output to Silver.

## 12. Check Service Account and IAM

Inspect project IAM bindings:

```bash
gcloud projects get-iam-policy "$PROJECT_ID"
```

Inspect the bucket IAM policy:

```bash
gcloud storage buckets get-iam-policy "gs://${BUCKET}"
```

Inspect the selected service account:

```bash
gcloud iam service-accounts describe "$DEFAULT_SA"
```

For the custom account:

```bash
gcloud iam service-accounts describe "$DATAPROC_SA"
```

## 13. Cluster Management Commands

List clusters:

```bash
gcloud dataproc clusters list --region="$REGION"
```

Describe cluster:

```bash
gcloud dataproc clusters describe "$CLUSTER" --region="$REGION"
```

Delete cluster when it is no longer needed:

```bash
gcloud dataproc clusters delete "$CLUSTER" --region="$REGION"
```

Deleting a cluster does not delete the GCS bucket or the stored data.

## 14. Next Phase – BigQuery

The next implementation phase includes:

1. BigQuery dataset creation.
2. GCS and BigQuery integration.
3. External tables.
4. Silver-to-Gold transformations.
5. Fact and dimension modelling.
6. SCD Type 2.
7. BigQuery cost optimization.
8. Metabase connectivity.
9. E-commerce business dashboards.

## 15. Project Technology Stack

| Layer | Technology |
|---|---|
| Source | SQL Server |
| Storage | Google Cloud Storage |
| Processing | PySpark |
| Compute | Dataproc |
| Table Format | Delta Lake |
| Warehouse | BigQuery |
| Reporting | Metabase |
| Orchestration | Airflow / Cloud Composer |
| Version Control | GitHub |

## 16. References

- https://cloud.google.com/dataproc/docs
- https://cloud.google.com/dataproc/docs/concepts/configuring-clusters/service-accounts
- https://cloud.google.com/storage/docs/access-control/iam
- https://cloud.google.com/iam/docs
- https://cloud.google.com/bigquery/docs