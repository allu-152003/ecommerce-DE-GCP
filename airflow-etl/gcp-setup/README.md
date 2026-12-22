# GCP and GCS setup for Airflow ETL

This guide covers the Google Cloud identity used by the local Docker-based Airflow ETL project.

## 1. Install and configure Google Cloud CLI (Windows)

```powershell
gcloud --version
gcloud auth login
gcloud config set project YOUR_GCP_PROJECT_ID
gcloud config get-value project
```

Enable Cloud Storage API:

```powershell
gcloud services enable storage.googleapis.com
```

## 2. Create a GCS bucket

Choose a globally unique name and the intended region (project target: `asia-south1`):

```powershell
gcloud storage buckets create gs://YOUR_UNIQUE_BUCKET `
  --location=asia-south1 `
  --uniform-bucket-level-access
```

The bucket name in `.env` must match this name exactly.

## 3. Create local ADC for Airflow

```powershell
gcloud auth application-default login
gcloud auth application-default print-access-token
```

Check that this file exists:

```text
%APPDATA%\gcloud\application_default_credentials.json
```

The Compose file mounts `%APPDATA%\gcloud` read-only to `/home/airflow/.config/gcloud` and sets:

```text
GOOGLE_APPLICATION_CREDENTIALS=/home/airflow/.config/gcloud/application_default_credentials.json
```

Verify from a running Airflow worker:

```powershell
docker compose exec airflow-worker sh -c "test -r /home/airflow/.config/gcloud/application_default_credentials.json && echo ADC-readable"
```

Local ADC is for development. Do not commit or share the credential file.

## 4. Create a dedicated service account for GCP workloads

Example service account for a Dataproc runtime:

```powershell
gcloud iam service-accounts create ecommerce-dataproc-runtime `
  --display-name="E-commerce Dataproc runtime"
```

Get its email:

```powershell
gcloud iam service-accounts list `
  --filter="displayName:E-commerce Dataproc runtime"
```

For an example bucket IAM binding, substitute the exact service account email:

```powershell
gcloud storage buckets add-iam-policy-binding gs://YOUR_UNIQUE_BUCKET `
  --member="serviceAccount:YOUR_SERVICE_ACCOUNT_EMAIL" `
  --role="roles/storage.objectViewer"
```

A Dataproc job that writes Silver also needs object creation/update permissions on the Silver location. Use a separate bucket or managed folder/prefix IAM design where possible and grant only the required write role, such as `roles/storage.objectCreator` for append-only output. If the job must overwrite or delete objects, objectCreator alone is not enough; grant the minimum role required by the chosen Delta write lifecycle.

For a BigLake connection, grant its generated service identity read access to the Silver data. Retrieve the connection's service account from BigQuery Connections before granting access; do not guess the identity.

## 5. IAM role separation

| Identity | Suggested access |
|---|---|
| Local ADC user | Development access needed to test Airflow/GCS; avoid broad roles |
| Airflow ETL identity | Create objects in Bronze; add list/read only if the DAG requires it |
| Dataproc runtime service account | Read Bronze; write Silver; required Dataproc runtime permissions |
| BigLake connection service identity | Read Silver objects and metadata |
| Metabase service account | Read-only access to Gold datasets/tables |

Do not grant Owner or Editor to service accounts for convenience. The human/automation identity creating Dataproc clusters may need separate project-level permissions from the runtime identity.

## 6. Create the Airflow Google connection

In Airflow UI → Admin → Connections → Add:
- Connection ID: `google_cloud_default`
- Connection type: Google Cloud
- Authentication: Application Default Credentials / default credentials (label may vary by provider version)

The shared DAG module references this connection ID. Verify it can access the bucket with a small test upload.

## 7. Set Airflow environment variables

In `airflow-etl/.env`:

```dotenv
GOOGLE_CLOUD_PROJECT=YOUR_GCP_PROJECT_ID
ECOMMERCE_GCS_BUCKET=YOUR_UNIQUE_BUCKET
ECOMMERCE_GCP_CONN_ID=google_cloud_default
```

Then recreate the containers if environment settings changed:

```powershell
docker compose up -d --force-recreate
```

See also the [main GCP infrastructure guide](../../gcp-infrastructure/README.md).
