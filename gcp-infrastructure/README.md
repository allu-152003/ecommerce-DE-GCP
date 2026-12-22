# GCP infrastructure, ADC, IAM and GCS

Target region for this learning project: `asia-south1` (Mumbai), after verifying service availability and current pricing.

## 1. Create/select a GCP project and enable APIs

Enable only the services needed for the stage being implemented:
- Cloud Storage
- Dataproc
- BigQuery
- BigLake / BigQuery Connection APIs as required by the selected external-table setup

Keep billing budgets and alerts configured before creating billable resources.

## 2. Create a GCS bucket

Create a globally unique bucket name, for example `YOUR_UNIQUE_ECOMMERCE_BUCKET`, in `asia-south1`.

Suggested object layout:

```text
gs://YOUR_BUCKET/
├── bronze/
│   ├── oms_db/
│   ├── payment_db/
│   ├── warehouse_db/
│   └── logistics_db/
└── silver/
    ├── oms/
    ├── payment/
    ├── warehouse/
    └── logistics/
```

The Airflow ETL code writes to Bronze. Dataproc reads Bronze and writes Silver.

## 3. Install Google Cloud CLI on Windows

Install the Google Cloud CLI using Google's official installation guide, then open a new PowerShell window:

```powershell
gcloud --version
gcloud auth login
gcloud config set project YOUR_GCP_PROJECT_ID
gcloud config get-value project
```

## 4. Create local Application Default Credentials (ADC)

Airflow provider hooks use ADC when the Google connection is configured for default credentials.

```powershell
gcloud auth application-default login
gcloud auth application-default print-access-token
```

The ADC file is normally under:

```text
%APPDATA%\gcloud\application_default_credentials.json
```

The Docker Compose file mounts the Windows gcloud directory read-only at:

```text
/home/airflow/.config/gcloud
```

And sets:

```text
GOOGLE_APPLICATION_CREDENTIALS=/home/airflow/.config/gcloud/application_default_credentials.json
```

Check from the container:

```powershell
docker compose exec airflow-worker sh -c "test -r /home/airflow/.config/gcloud/application_default_credentials.json && echo ADC-readable"
```

ADC is a local development credential. Do not commit it, upload it to GitHub or use it as a production service identity.

## 5. Create a dedicated service account for GCP workloads

Create a service account for Dataproc or other workloads that run inside GCP. Avoid downloading a JSON key. Attach the service account to the VM/cluster or use an approved workload identity mechanism.

Use least privilege. Example role design (adjust to the actual job):
- Bronze writer identity: `roles/storage.objectCreator` on the Bronze bucket/prefix where supported by your IAM design.
- Dataproc runtime identity: permissions to read Bronze, write Silver and use required Dataproc resources.
- BigLake connection service identity: read access to the Silver bucket.
- BigQuery job runner: permission to create/run BigQuery jobs and manage the required datasets/tables.

Do not grant Owner or Editor to workload identities merely to make a test pass. Some Dataproc setup operations require additional project-level permissions for the human/automation creating the cluster; separate those from the runtime service account.

## 6. Grant bucket access

In Cloud Storage → bucket → Permissions, grant the relevant service account only the roles it needs. For example:
- Airflow upload identity: object creation in Bronze.
- Dataproc identity: read Bronze and create/update Silver objects.
- BigLake connection identity: read Silver objects and required metadata.

For overwrite/delete operations, objectCreator alone is insufficient; use the minimum role that supports the chosen lifecycle. Validate access with a small test object.

## 7. Configure Airflow GCP connection

The uploaded DAG common module uses `google_cloud_default`.

In Airflow, create a Google Cloud connection with:
- Connection ID: `google_cloud_default`
- Connection type: Google Cloud
- Authentication: Application Default Credentials / default credentials, according to the installed Google provider UI.

The connection must be able to access the configured bucket. Test using a small upload/list operation.

## 8. Cost controls

- Start with a small pilot dataset.
- Keep GCS and Dataproc in the same region where possible.
- Delete Dataproc clusters after test jobs.
- Remember persistent disks, GCS objects and other retained resources may continue billing after cluster deletion.
- Configure budget alerts; alerts do not automatically cap spending.
- Review current official pricing before selecting machine types or storage classes.
