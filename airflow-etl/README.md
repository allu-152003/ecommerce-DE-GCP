# E-commerce Airflow ETL — Beginner-to-Operator Setup Guide

> **Purpose:** This folder contains the Airflow 3.4 Docker project that extracts incremental data from the four existing SQL Server databases and lands Parquet files in the Google Cloud Storage (GCS) Bronze layer.
>
> **Scope:** This guide is self-contained for the Airflow-to-Bronze stage. It explains Windows SQL Server, Docker networking, Airflow startup, all five Airflow connections, GCP project/bucket setup, service accounts and IAM, manual pipeline execution, monitoring, recovery, and troubleshooting. The instructions and links in this document stay inside `airflow-etl/`.

---

## 1. What problem does this Airflow pipeline solve?

The e-commerce project has four operational SQL Server databases. Their data is needed by downstream analytics, reconciliation, seller settlement, warehouse, and logistics reporting. Moving the data manually is slow, difficult to repeat, and hard to audit.

Airflow automates the repeatable extraction step:

1. Connect to one of the four SQL Server databases.
2. Read the configured list of tables from that database's ETL watermark metadata table.
3. Determine the previous successful watermark and a fixed upper watermark for this run.
4. Read rows whose `updated_at` timestamp falls inside that interval.
5. Convert each extracted chunk to Snappy-compressed Parquet.
6. Upload each Parquet file to the correct GCS Bronze prefix.
7. Verify that the uploaded object exists.
8. Record row counts, file counts, bytes, status and errors in SQL Server audit metadata.
9. Advance the table watermark only after successful upload/verification.

This gives the project a repeatable, incremental source-to-lake ingestion process. Bronze is the raw landing layer; transformations and analytics happen in later stages, not in these Airflow DAGs.

## 2. Architecture and data flow

![Airflow SQL Server to GCS Bronze architecture](architecture/airflow-etl-architecture.png)

```text
Windows machine
  ├── SQL Server Developer / Express
  │     ├── ecommerce_oms_db
  │     ├── ecommerce_payment_db
  │     ├── ecommerce_warehouse_db
  │     └── ecommerce_logistics_db
  │
  └── Docker Desktop
        └── Airflow 3.4
              ├── API server / UI
              ├── Scheduler
              ├── DAG processor
              ├── Celery worker
              ├── Triggerer
              ├── PostgreSQL (Airflow metadata DB)
              └── Redis (Celery broker)
                    |
                    | SQL Server connections (host.docker.internal)
                    v
              SQL Server source databases
                    |
                    | pandas chunks -> PyArrow Snappy Parquet
                    v
              Google Cloud Storage
                gs://YOUR_BUCKET/bronze/...
```

**Important distinction:** Airflow's PostgreSQL database stores Airflow's own metadata (DAG runs, task states, users, etc.). It is not a replacement for any of your four e-commerce source databases. The DAGs connect to the four existing SQL Server databases.

## 3. Files and folders in this Airflow project

| Path | Purpose |
|---|---|
| `dags/ecommerce_oms_pipeline.py` | OMS extraction DAG |
| `dags/ecommerce_payment_pipeline.py` | Payment extraction DAG |
| `dags/ecommerce_warehouse_pipeline.py` | Warehouse extraction DAG |
| `dags/ecommerce_logistics_pipeline.py` | Logistics extraction DAG |
| `dags/ecommerce_pipeline_common.py` | Shared extraction, watermark, Parquet and GCS upload implementation |
| `dags/ecommerce_etl_monitoring.py` | Checks recent failures in the four source databases |
| `docker-compose.yaml` | Local Airflow services, PostgreSQL, Redis and mounts |
| `Dockerfile` | Custom Airflow image and Python/provider dependencies |
| `.env.example` | Safe template for local environment settings |
| `sql/metadata_setup_template.sql` | Creates the three ETL metadata tables |
| `sql/metadata_seed_tables.sql` | Seeds the 40 business-table watermark entries |
| `architecture/` | Architecture diagram and editable Mermaid source |
| `images/` | Airflow UI screenshots and GCS Bronze screenshot |

Learning/test DAGs in `dags/` are not the four production-style domain ingestion DAGs. Use the four named domain DAGs for the e-commerce extraction workflow.

## 4. Before you start: prerequisites

### 4.1 Windows machine

Recommended for this local development setup:
- Windows 10/11 64-bit.
- Docker Desktop using Linux containers and WSL 2 backend.
- At least 4 CPU cores and 8 GB RAM available to Docker; more memory is helpful for larger extractions.
- Adequate free disk space for Docker volumes, temporary Parquet files and logs.
- SQL Server Developer or Express installed and running.
- SQL Server Management Studio (SSMS).
- Google Cloud project with billing enabled if required by the selected GCP services.
- Google Cloud CLI (`gcloud`).
- Git (recommended).

### 4.2 Verify installed tools in PowerShell

Open PowerShell:

```powershell
docker --version
docker compose version
gcloud --version
git --version
```

In Docker Desktop:
1. Start Docker Desktop.
2. Open **Settings → General** and confirm the WSL 2 based engine is enabled where supported.
3. Open **Settings → Resources** and allocate sufficient CPU, memory and disk.
4. Wait until Docker Desktop reports that the engine is running.

### 4.3 Verify SQL Server is running

Open **SQL Server Configuration Manager**:
1. Select **SQL Server Services**.
2. Locate the service for your SQL Server instance (for example, `SQL Server (SQLEXPRESS)`).
3. Confirm its state is **Running**.
4. If it is stopped, start it and resolve any SQL Server startup error before proceeding.

In SSMS, connect to the instance and run:

```sql
SELECT
    @@SERVERNAME AS server_name,
    @@VERSION AS sql_server_version,
    DB_NAME() AS current_database;
```

Confirm that these four existing databases are present:

```sql
SELECT name
FROM sys.databases
WHERE name IN (
    'ecommerce_oms_db',
    'ecommerce_payment_db',
    'ecommerce_warehouse_db',
    'ecommerce_logistics_db'
)
ORDER BY name;
```

Do not create replacement databases if these databases already exist.

## 5. Configure SQL Server TCP/IP for Docker

A container's `localhost` points to the container itself. It does not point to Windows. The Airflow containers therefore use `host.docker.internal` to reach SQL Server on the Windows host.

### 5.1 Enable TCP/IP

1. Open **SQL Server Configuration Manager**.
2. Expand **SQL Server Network Configuration**.
3. Select **Protocols for your instance** (for example, `Protocols for SQLEXPRESS`).
4. Right-click **TCP/IP** and choose **Enable**.
5. Open TCP/IP **Properties**.
6. Open the **IP Addresses** tab.
7. Scroll to **IPAll**.
8. For a fixed-port setup, clear **TCP Dynamic Ports** and enter `1433` in **TCP Port**.
9. Click **Apply**.
10. Return to **SQL Server Services**.
11. Restart the matching SQL Server instance service.

Use the port actually configured on your instance. If you use a different static port, use that same port in every Airflow connection and test command below.

### 5.2 Confirm the listener on Windows

In elevated PowerShell:

```powershell
Get-Service -Name 'MSSQL$SQLEXPRESS'
netstat -ano | findstr :1433
Test-NetConnection -ComputerName 127.0.0.1 -Port 1433
```

Expected:
- SQL Server service status is `Running`.
- `netstat` shows a listener on the configured port.
- `TcpTestSucceeded` is `True`.

For a named SQL Server instance, do not assume that it listens on 1433. Confirm the configured port in SQL Server Configuration Manager or the SQL Server error log.

### 5.3 Test from a Docker container

After Docker is running:

```powershell
docker run --rm alpine sh -c "apk add --no-cache busybox-extras >/dev/null && nc -vz host.docker.internal 1433"
```

A successful TCP connection proves only that the port is reachable. You must still verify SQL login, password, database access and driver connectivity.

### 5.4 Enable SQL Server authentication if using SQL logins

Airflow's Linux container uses a SQL Server login in this guide. Windows desktop login credentials do not automatically become SQL Server credentials inside Docker.

In SSMS:
1. Connect as an administrator.
2. Right-click the server → **Properties**.
3. Select **Security**.
4. Choose **SQL Server and Windows Authentication mode** if mixed mode is not already enabled.
5. Click **OK**.
6. Restart the SQL Server service if prompted.
7. Under **Security → Logins**, create or select a dedicated ETL login.
8. Map it to the four existing databases.
9. Grant only the permissions needed to read business tables and update the ETL metadata tables.

A practical permission pattern is:
- `SELECT` on the required business tables.
- `SELECT`, `INSERT`, `UPDATE` on `dbo.etl_table_watermarks`, `dbo.etl_table_audit`, and `dbo.etl_pipeline_runs`.
- No `db_owner` grant is required for normal extraction.

Use a strong password. Do not put a real password in Git, screenshots, documentation or chat.

## 6. Prepare the ETL metadata tables in all four databases

The shared DAG code expects these three metadata tables in **each source database**:

| Metadata table | Why it exists |
|---|---|
| `dbo.etl_table_watermarks` | Stores the last successful timestamp for each source table. This allows incremental extraction instead of repeatedly extracting all historical data. |
| `dbo.etl_table_audit` | Stores table-level execution status, row counts, Parquet file counts, bytes uploaded, watermark range, GCS prefix and error details. |
| `dbo.etl_pipeline_runs` | Stores the overall DAG run for each source database, including the number of tables succeeded/failed. |

### 6.1 Run the setup SQL

In SSMS:
1. Connect to the SQL Server instance.
2. Select `ecommerce_oms_db` in the database dropdown.
3. Open `sql/metadata_setup_template.sql`.
4. Execute it.
5. Open `sql/metadata_seed_tables.sql`.
6. Execute it while `ecommerce_oms_db` is selected.
7. Repeat steps 2–6 for `ecommerce_payment_db`, `ecommerce_warehouse_db`, and `ecommerce_logistics_db`.

The seed script checks `DB_NAME()` so it runs only the matching database block.

### 6.2 Verify the seeded table list

Run this query separately in each database:

```sql
SELECT
    DB_NAME() AS database_name,
    source_schema,
    table_name,
    watermark_column,
    last_successful_watermark,
    last_status
FROM dbo.etl_table_watermarks
ORDER BY table_name;
```

Expected business-table counts in the supplied seed file:
- OMS: 11
- Payment: 14
- Warehouse: 7
- Logistics: 8
- Total: 40

### 6.3 Verify the watermark column exists

The current shared extraction implementation uses `updated_at` as the watermark column. Check every seeded table has it:

```sql
SELECT
    w.table_name,
    w.watermark_column,
    CASE WHEN c.column_name IS NULL THEN 'MISSING' ELSE 'OK' END AS column_check
FROM dbo.etl_table_watermarks AS w
LEFT JOIN INFORMATION_SCHEMA.COLUMNS AS c
    ON c.TABLE_SCHEMA = w.source_schema
   AND c.TABLE_NAME = w.table_name
   AND c.COLUMN_NAME = w.watermark_column
ORDER BY w.table_name;
```

Do not trigger a full DAG until every configured table has the configured watermark column and the ETL login can read it.

## 7. Create the GCP project and Bronze bucket — Console UI

This section keeps the GCP setup required by Airflow in this folder.

### 7.1 Select or create a GCP project

1. Open the Google Cloud Console: https://console.cloud.google.com/
2. Sign in with the Google account that has permission to manage the project.
3. Use the project selector at the top of the page.
4. Select the existing project for this e-commerce project, or create a project if you do not already have one.
5. Open **IAM & Admin → Settings** and note the exact Project ID (not only the display name).
6. Confirm billing is enabled if required for the APIs and resources you plan to use.

### 7.2 Enable the Cloud Storage API

1. Open **APIs & Services → Library**.
2. Search for **Cloud Storage**.
3. Open **Cloud Storage API**.
4. Click **Enable** if it is not already enabled.

### 7.3 Create the Bronze bucket

1. Open **Cloud Storage → Buckets**.
2. Click **Create**.
3. Enter a globally unique bucket name. Use your own bucket name; do not copy the example from a screenshot.
4. Choose the location type and region. Use the same region strategy planned for downstream services; the project examples use `asia-south1` (Mumbai).
5. Choose **Standard** storage for frequently accessed landing data unless your retention/access pattern justifies another class.
6. Choose **Uniform** access control (uniform bucket-level access).
7. Configure public access prevention as enforced.
8. Review and create the bucket.
9. Open the bucket and create a folder named `bronze` if it is not created by the first upload.

**Bucket naming rule:** GCS bucket names are globally unique. Use the exact same bucket name in `.env` and the Airflow environment. Do not include `gs://` in the `ECOMMERCE_GCS_BUCKET` value.

### 7.4 Expected Bronze folder structure

![Example GCS Bronze folder layout from the user's project, with bucket name blurred](images/gcs_bronze_bucket_structure_blurred.png)

The DAGs write under these database prefixes:

```text
gs://YOUR_BUCKET/
└── bronze/
    ├── oms_db/
    │   ├── customers/load_date=YYYY-MM-DD/window=.../part-00000.parquet
    │   ├── orders/load_date=YYYY-MM-DD/window=.../part-00000.parquet
    │   └── ...
    ├── payment_db/
    ├── warehouse_db/
    └── logistics_db/
```

The actual object names are generated by the shared DAG module. A table folder can contain one or more `load_date` / `window` folders and Parquet part files.

## 8. GCP identity, service accounts and IAM permissions

Use different identities for different responsibilities. Do not use a project Owner account as the runtime identity.

### 8.1 Understand the identities

| Identity | Used by | Responsibility |
|---|---|---|
| Human GCP user | Console and local setup | Creates project resources and configures access. |
| Local development ADC identity | Airflow running in Docker on your PC | Lets the local Airflow containers call GCS during development. |
| Airflow runtime service account (recommended for hosted Airflow) | Airflow deployed on a GCP compute platform | Writes objects to the Bronze bucket. |
| Dataproc runtime service account | Dataproc jobs | Reads Bronze and writes Silver; configured separately from this Airflow extraction stage. |

**Development vs production:** The supplied Docker Compose file mounts local Application Default Credentials (ADC) from Windows. This is a local development pattern. It does not automatically use a service account just because a service account exists in IAM. For a hosted production Airflow deployment, attach a dedicated service account to the compute/workload and use Application Default Credentials or Workload Identity Federation; avoid long-lived JSON keys wherever possible.

### 8.2 Create a dedicated Airflow service account in Console

For a hosted deployment or a development setup using service-account impersonation:

1. Open **IAM & Admin → Service Accounts**.
2. Select the correct GCP project.
3. Click **Create Service Account**.
4. Name it `ecommerce-airflow-bronze`.
5. Add a description such as `Writes SQL Server extraction Parquet files to the e-commerce Bronze bucket`.
6. Click **Create and Continue**.
7. Do not grant broad project roles by default.
8. Finish creating the service account.

Record the service account email shown in the details page.

### 8.3 Grant bucket-level permissions

For this DAG's upload-and-existence-check behavior, the Airflow identity needs to create objects and verify that the object exists. A practical starting role on the Bronze bucket is **Storage Object Admin** (`roles/storage.objectAdmin`) scoped to this bucket, not the whole project. This role supports object create/read/update/delete; if you later narrow permissions, test the exact API calls used by the DAG.

Console steps:
1. Open **Cloud Storage → Buckets**.
2. Click the Bronze bucket.
3. Open the **Permissions** tab.
4. Click **Grant access**.
5. Enter the Airflow service account email as the new principal.
6. Select **Storage Object Admin**.
7. Save.

If you choose a least-privilege custom role, it must support the GCS operations the code actually uses. A create-only role is insufficient if the code checks object existence/read metadata.

### 8.4 Required project-level permissions for local ADC

If using your personal Google user through `gcloud auth application-default login`, grant that user the required bucket-level access for development, or use service-account impersonation. Do not assume the service account's bucket role applies to your user identity.

### 8.5 Optional: use service-account impersonation for local development

This avoids downloading a service-account private key, but requires your user to have permission to impersonate the service account.

In Console:
1. Open **IAM & Admin → Service Accounts**.
2. Open `ecommerce-airflow-bronze`.
3. Go to **Permissions**.
4. Grant your development user **Service Account Token Creator** on this service account, if permitted by your organization's policy.
5. Ensure the Service Account Credentials API is enabled.

In PowerShell:

```powershell
gcloud auth application-default login --impersonate-service-account=ecommerce-airflow-bronze@YOUR_PROJECT_ID.iam.gserviceaccount.com
```

Then restart/recreate Airflow containers so they use the refreshed ADC file. If your organization does not allow impersonation, use the approved identity method rather than creating an unmanaged key.

### 8.6 IAM checklist

| Principal | Scope | Permission purpose |
|---|---|---|
| Local developer / ADC user | Bronze bucket | Development upload and object verification |
| `ecommerce-airflow-bronze` | Bronze bucket | Hosted Airflow upload and object verification |
| Dataproc runtime identity | Bronze and Silver buckets | Read Bronze, write Silver (not needed by these DAGs) |
| BigLake connection service identity | Silver bucket | Read external table files (not needed by these DAGs) |

Grant only roles needed for the current stage. Dataproc and BigLake identities are documented for architecture context; they are not used by the SQL Server-to-Bronze DAGs.

## 9. Configure local Google Cloud ADC for Docker

The current Compose configuration mounts this Windows folder read-only:

```text
%APPDATA%\gcloud
```

and sets this path inside the Airflow containers:

```text
/home/airflow/.config/gcloud/application_default_credentials.json
```

### 9.1 Install and authenticate gcloud

In PowerShell:

```powershell
gcloud --version
gcloud auth login
gcloud config set project YOUR_GCP_PROJECT_ID
gcloud config get-value project
gcloud services enable storage.googleapis.com
gcloud auth application-default login
```

If using service-account impersonation, use the impersonation command in section 8.5 instead of ordinary ADC login.

Confirm the file exists:

```powershell
Test-Path "$env:APPDATA\gcloud\application_default_credentials.json"
```

Expected result: `True`.

### 9.2 Verify the ADC file is mounted in Docker

After Airflow starts:

```powershell
docker compose exec airflow-worker sh -c "test -r /home/airflow/.config/gcloud/application_default_credentials.json && echo ADC-readable"
```

Expected result:

```text
ADC-readable
```

If not readable:
- Confirm `APPDATA` in `.env` points to the Windows Roaming AppData folder.
- Confirm `gcloud auth application-default login` completed.
- Recreate the containers after correcting the mount.
- Do not copy the credential file into the repository.

## 10. Configure the Airflow environment file

From PowerShell, change to this folder (the folder containing `docker-compose.yaml`):

```powershell
Set-Location path\to\airflow-etl
Copy-Item .env.example .env
```

Open `.env` in VS Code or Notepad and set the values:

```dotenv
AIRFLOW_IMAGE_NAME=ecommerce-airflow:3.4.0-providers
AIRFLOW_UID=50000
AIRFLOW_PROJ_DIR=.
ENV_FILE_PATH=.env

FERNET_KEY=PASTE_GENERATED_FERNET_KEY
AIRFLOW__API_AUTH__JWT_SECRET=PASTE_A_LONG_RANDOM_SECRET

GOOGLE_CLOUD_PROJECT=YOUR_GCP_PROJECT_ID
ECOMMERCE_GCS_BUCKET=YOUR_EXACT_BUCKET_NAME
ECOMMERCE_GCP_CONN_ID=google_cloud_default

ECOMMERCE_OMS_MSSQL_CONN_ID=ecommerce_oms_sql
ECOMMERCE_PAYMENT_MSSQL_CONN_ID=ecommerce_payment_sql
ECOMMERCE_WAREHOUSE_MSSQL_CONN_ID=ecommerce_warehouse_sql
ECOMMERCE_LOGISTICS_MSSQL_CONN_ID=ecommerce_logistics_sql

ECOMMERCE_EXTRACT_CHUNK_SIZE=100000
ECOMMERCE_WATERMARK_OVERLAP_MINUTES=5
ECOMMERCE_ALLOW_SCHEMA_EVOLUTION=false

APPDATA=C:/Users/YOUR_WINDOWS_USER/AppData/Roaming
```

Generate a Fernet key inside the built Airflow image or with a compatible Python installation:

```powershell
python -c "from cryptography.fernet import Fernet; print(Fernet.generate_key().decode())"
```

Generate a strong random JWT secret:

```powershell
python -c "import secrets; print(secrets.token_urlsafe(48))"
```

Paste the generated values into `.env`. Never commit `.env`. Keep `.env.example` as a placeholder-only template.

**Do not add actual SQL Server passwords to `.env` for this setup.** The five connections are created and encrypted in Airflow's Connections UI (or supplied by a secrets backend).

## 11. Build and start Airflow with Docker Compose

Run these commands from the `airflow-etl` directory.

### 11.1 Build the custom image

```powershell
docker compose build
```

The Dockerfile installs Airflow 3.4.0 with the Microsoft SQL Server, Google and MySQL providers plus pandas and PyArrow.

### 11.2 Initialize Airflow's metadata database and admin user

```powershell
docker compose up airflow-init
```

Wait until the initialization container exits successfully. If it exits with an error, inspect:

```powershell
docker compose logs airflow-init
```

### 11.3 Start the services

```powershell
docker compose up -d
docker compose ps
```

Wait for the API server, scheduler, DAG processor, worker, triggerer, PostgreSQL and Redis services to become healthy.

### 11.4 Open the Airflow UI

1. Open a browser on the same PC.
2. Go to `http://localhost:8080`.
3. Sign in with the configured Airflow admin user.
4. The Compose file defaults the development admin username/password to `airflow` / `airflow` unless overridden by `_AIRFLOW_WWW_USER_USERNAME` and `_AIRFLOW_WWW_USER_PASSWORD`.
5. Change development credentials before any shared environment use. Do not expose this local Compose deployment directly to the public internet.

### 11.5 Useful Docker commands

```powershell
docker compose ps
docker compose logs -f airflow-apiserver
docker compose logs -f airflow-scheduler
docker compose logs -f airflow-dag-processor
docker compose logs -f airflow-worker
docker compose restart
docker compose down
```

`docker compose down` stops and removes containers but preserves named volumes unless you explicitly remove them. **Do not use `docker compose down -v` unless you intentionally want to delete the Airflow PostgreSQL metadata volume.**

## 12. Create the five Airflow connections in the UI

The DAGs expect exactly five connection IDs: four SQL Server connections and one Google Cloud connection.

In Airflow 3 UI:
1. Open **Admin → Connections** (in some UI layouts, open the navigation menu and choose **Connections**).
2. Click **Add Connection**.
3. Enter the connection ID, connection type and fields.
4. Save.
5. Repeat for all five connections.

If the Microsoft SQL Server type is missing, the provider may not be installed in the running image. Rebuild the image and recreate services, then refresh the UI.

### 12.1 Connection 1 — OMS SQL Server

| UI field | Value |
|---|---|
| Connection ID | `ecommerce_oms_sql` |
| Connection Type | Microsoft SQL Server |
| Host | `host.docker.internal` |
| Schema / Database | `ecommerce_oms_db` |
| Login | Your dedicated SQL Server ETL login |
| Password | The login's password |
| Port | `1433` or the verified SQL Server TCP port |

### 12.2 Connection 2 — Payment SQL Server

| UI field | Value |
|---|---|
| Connection ID | `ecommerce_payment_sql` |
| Connection Type | Microsoft SQL Server |
| Host | `host.docker.internal` |
| Schema / Database | `ecommerce_payment_db` |
| Login | Your dedicated SQL Server ETL login |
| Password | The login's password |
| Port | `1433` or the verified SQL Server TCP port |

### 12.3 Connection 3 — Warehouse SQL Server

| UI field | Value |
|---|---|
| Connection ID | `ecommerce_warehouse_sql` |
| Connection Type | Microsoft SQL Server |
| Host | `host.docker.internal` |
| Schema / Database | `ecommerce_warehouse_db` |
| Login | Your dedicated SQL Server ETL login |
| Password | The login's password |
| Port | `1433` or the verified SQL Server TCP port |

### 12.4 Connection 4 — Logistics SQL Server

| UI field | Value |
|---|---|
| Connection ID | `ecommerce_logistics_sql` |
| Connection Type | Microsoft SQL Server |
| Host | `host.docker.internal` |
| Schema / Database | `ecommerce_logistics_db` |
| Login | Your dedicated SQL Server ETL login |
| Password | The login's password |
| Port | `1433` or the verified SQL Server TCP port |

For each SQL Server connection:
- Use the actual SQL Server login and password.
- Do not put `localhost` in Host.
- Do not put the instance name in Host if the instance is listening on a known TCP port; use the host and port separately.
- If the instance uses a different static port, replace `1433` with that port.
- Save the connection. If the UI offers a Test button and connection testing is enabled, use it. Otherwise validate with the connectivity checks and a small DAG run below.

### 12.5 Connection 5 — Google Cloud / GCS

| UI field | Value |
|---|---|
| Connection ID | `google_cloud_default` |
| Connection Type | Google Cloud |
| Project ID | `YOUR_GCP_PROJECT_ID` |
| Keyfile Path | Leave blank when using the mounted ADC method |
| Keyfile JSON | Leave blank when using the mounted ADC method |
| Scopes | Leave blank unless your security configuration requires explicit scopes |
| Impersonation Chain | Leave blank unless you have configured service-account impersonation |

The Docker Compose file provides `GOOGLE_APPLICATION_CREDENTIALS` pointing to the mounted ADC JSON file. The Google provider uses ADC when no keyfile is supplied in the connection.

If the Google Cloud connection type is missing:
1. Confirm `apache-airflow-providers-google` is installed in the custom image.
2. Run `docker compose build`.
3. Run `docker compose up -d --force-recreate`.
4. Refresh **Admin → Connections**.

### 12.6 Verify all five connection IDs

The UI should contain:

```text
ecommerce_oms_sql
ecommerce_payment_sql
ecommerce_warehouse_sql
ecommerce_logistics_sql
google_cloud_default
```

The IDs must match exactly. The DAG code reads the SQL connection IDs from environment variables and uses `google_cloud_default` for GCS.

## 13. How the DAGs work

![All four domain DAGs in Airflow](images/all_running_dags_4_img.png)

| DAG ID | Source database | What it extracts |
|---|---|---|
| `ecommerce_oms_pipeline` | `ecommerce_oms_db` | OMS tables |
| `ecommerce_payment_pipeline` | `ecommerce_payment_db` | Payment and settlement tables |
| `ecommerce_warehouse_pipeline` | `ecommerce_warehouse_db` | Warehouse and inventory tables |
| `ecommerce_logistics_pipeline` | `ecommerce_logistics_db` | Logistics and delivery tables |
| `ecommerce_etl_monitoring` | All four databases | Recent failed table/pipeline records |

The four domain DAGs use `schedule=None`, so they are intended to be triggered manually from the UI in this project. The monitoring DAG is scheduled every 15 minutes.

### 13.1 What happens inside a domain DAG?

The DAG contains an extraction task that calls `process_database_tables()` from the shared module. The shared module:
- Opens the correct SQL Server connection.
- Reads the table list from `dbo.etl_table_watermarks`.
- Uses the configured watermark column (the seed file uses `updated_at`).
- Calculates a fixed upper timestamp for the run.
- Extracts rows in chunks using `ECOMMERCE_EXTRACT_CHUNK_SIZE`.
- Writes each chunk to Snappy Parquet.
- Uploads the file to GCS using the Google connection.
- Checks that the uploaded object exists.
- Updates audit and watermark metadata for successful tables.
- Retains the previous watermark for failed tables.

### 13.2 Incremental-load behavior and limitations

- The default initial watermark in the supplied metadata setup is `1909-01-01T00:00:00`, allowing the first run to extract the available history.
- The configured overlap is intended to reduce missed records around timestamp boundaries.
- Overlap can cause the same logical record to appear in more than one Bronze window. Deduplicate downstream by business key and latest `updated_at`.
- A timestamp watermark does not detect hard deletes. Use SQL Server CDC or a soft-delete column if deletes must be propagated.
- A table without the configured watermark column or required permissions will fail and be audited.
- Schema fingerprint changes may fail a table to prevent silently accepting an unapproved schema change.
- The Bronze layer is a raw landing layer, not a deduplicated analytical layer.

## 14. Run your first pipeline — Airflow UI step by step

Start with OMS only. Do not trigger all four DAGs at once for the first test.

### 14.1 Pre-run checklist

- [ ] SQL Server service is running.
- [ ] TCP/IP listener is reachable from Docker.
- [ ] Four existing databases are visible in SSMS.
- [ ] Metadata setup and matching seed block ran in each database.
- [ ] All 40 business tables have the configured `updated_at` column.
- [ ] ETL SQL login can read business tables and update metadata tables.
- [ ] Docker Compose services are healthy.
- [ ] All five Airflow connections have been saved.
- [ ] `.env` contains the correct project ID and bucket name.
- [ ] ADC file is mounted and readable inside the worker.

### 14.2 Trigger the OMS DAG

1. Open `http://localhost:8080`.
2. Open **DAGs** from the navigation.
3. Search for `ecommerce_oms_pipeline`.
4. Confirm the DAG is unpaused/available.
5. Open the DAG details page.
6. Click **Trigger** (or **Trigger DAG**).
7. Confirm the trigger dialog. Leave the configuration empty unless your code specifically requests a run configuration.
8. Open the new DAG run.
9. Select the task `extract_and_upload`.
10. Watch its state move through queued/running to success or failed.

![OMS DAG in the Airflow UI](images/ecommerce_oms_pipeline_img.png)

### 14.3 Run the remaining domain pipelines

After OMS succeeds and its objects are visible in GCS:
1. Return to the DAG list.
2. Trigger `ecommerce_payment_pipeline`.
3. Monitor its task and verify `bronze/payment_db/`.
4. Trigger `ecommerce_warehouse_pipeline`.
5. Monitor its task and verify `bronze/warehouse_db/`.
6. Trigger `ecommerce_logistics_pipeline`.
7. Monitor its task and verify `bronze/logistics_db/`.

![Payment DAG in the Airflow UI](images/ecommerce_payment_pipeline_img.png)

![Warehouse DAG in the Airflow UI](images/ecommerce_warehouse_pipeline_img.png)

![Logistics DAG in the Airflow UI](images/ecommerce_logistics_pipeline_img.png)

## 15. Verify the GCS Bronze output in the Console UI

After a DAG succeeds:

1. Open Google Cloud Console.
2. Navigate to **Cloud Storage → Buckets**.
3. Open your configured bucket.
4. Open `bronze/`.
5. Open the matching database folder, for example `oms_db/`.
6. Open a table folder, for example `customers/`.
7. Open the `load_date=YYYY-MM-DD/` folder and its window subfolder.
8. Confirm one or more `part-xxxxx.parquet` objects exist.
9. Check the object size and creation time.
10. Repeat for other table folders.

The bucket name in the screenshot in this README is intentionally blurred. Use your own bucket name from `.env`.

### 15.1 Verify the SQL Server audit records

Run in the corresponding source database:

```sql
SELECT TOP (100)
    audit_id,
    airflow_run_id,
    source_database,
    table_name,
    status,
    rows_extracted,
    parquet_files_uploaded,
    bytes_uploaded,
    previous_watermark,
    new_watermark,
    gcs_prefix,
    error_message,
    started_at_utc,
    ended_at_utc
FROM dbo.etl_table_audit
ORDER BY audit_id DESC;
```

Check the pipeline-level run:

```sql
SELECT TOP (50)
    run_id,
    dag_id,
    airflow_run_id,
    source_database,
    status,
    tables_total,
    tables_succeeded,
    tables_failed,
    started_at_utc,
    ended_at_utc,
    error_message
FROM dbo.etl_pipeline_runs
ORDER BY run_id DESC;
```

Check current watermarks:

```sql
SELECT
    source_schema,
    table_name,
    watermark_column,
    last_successful_watermark,
    last_successful_run_id,
    last_status,
    updated_at
FROM dbo.etl_table_watermarks
ORDER BY table_name;
```

Compare `rows_extracted` with the expected source rows in the selected watermark window. Do not compare it to the entire source table count unless the run was designed to extract all history.

## 16. Monitor and troubleshoot in Airflow UI

![Airflow monitoring DAG](images/ecommerce_etl_monitoring_pipeline_img.png)

### 16.1 What to inspect

| Airflow UI page | What it tells you |
|---|---|
| DAGs | Whether each DAG is present, paused and recently executed |
| Grid | Each DAG run and task state over time |
| Graph | Task dependencies and which task failed |
| Task Instance Details | Duration, try number, state and task metadata |
| Logs | Actual Python/provider/SQL/GCS error messages |
| Browse / Runs (label can vary by UI version) | Historical DAG runs |

### 16.2 Task states

- **Success:** task completed successfully.
- **Failed:** task ended with an error after retries or immediate failure.
- **Up for retry:** Airflow is waiting to retry the task.
- **Queued:** task is waiting for an executor/worker slot.
- **Running:** task is executing.
- **Skipped:** task was intentionally not run due to task logic or dependency state.
- **Upstream failed:** a required upstream task failed.

### 16.3 Read task logs

1. Open the DAG.
2. Open the failed or running DAG run.
3. Select `extract_and_upload`.
4. Open **Logs**.
5. Read the first exception and the final traceback.
6. Note the source database, table and GCS prefix from the error.
7. Correct the underlying connection, schema, permission or data issue before retrying.

### 16.4 Monitoring DAG

`ecommerce_etl_monitoring` checks the four metadata databases every 15 minutes for table/pipeline failures in the previous 24 hours. If `ECOMMERCE_ALERT_EMAILS` is configured, SMTP must also be configured in Airflow for email delivery. Without recipients, the monitoring task prints failure details in its logs.

![Monitoring DAG details](images/ecommerce_etl_monitoring_pipeline_img.png)

## 17. Recovery and rerun procedure

Do not blindly clear every task or manually advance watermarks.

### If a SQL connection fails
1. Check SQL Server service and TCP listener on Windows.
2. Check `Test-NetConnection`.
3. Check `host.docker.internal` and port in the Airflow connection.
4. Check SQL login, password, database mapping and grants.
5. Re-run the smallest affected DAG after correcting the issue.

### If GCS upload fails
1. Check `ECOMMERCE_GCS_BUCKET` in `.env`.
2. Check `GOOGLE_CLOUD_PROJECT`.
3. Check ADC readability inside the worker.
4. Check `google_cloud_default` connection.
5. Check the effective identity has permission on the bucket.
6. Inspect the exact GCS error in task logs.
7. Retry after correcting IAM or credentials.

### If one or more tables fail
1. Query `dbo.etl_table_audit` for the failed table and error.
2. Confirm the configured watermark column exists.
3. Confirm the SQL login has SELECT permission.
4. Confirm the table schema has not changed unexpectedly.
5. Confirm the GCS prefix is valid and the object upload succeeded.
6. Correct the root cause.
7. Retry the failed DAG run/task from the Airflow UI when safe.

The code uses audit and watermark records to avoid advancing a failed table's watermark. Verify the metadata rows before any manual repair.

## 18. Common errors

| Error / symptom | Likely cause | What to check |
|---|---|---|
| `ConnectionRefusedError` to SQL Server | SQL Server service stopped or TCP listener unavailable | SQL Server Services, TCP/IP, IPAll port, Windows firewall, `netstat`, `Test-NetConnection` |
| `host.docker.internal` cannot connect | Wrong port or host listener not reachable | Verify port on Windows and test from a container |
| Login failed for user | Wrong SQL login/password or authentication mode | Mixed mode, login enabled, password, database mapping |
| Cannot open database | Login lacks access or database name is wrong | Database field and user mapping |
| MSSQL connection type missing | MSSQL provider absent from running image | Dockerfile, rebuild, recreate, refresh UI |
| Google Cloud connection type missing | Google provider absent | Rebuild image and inspect startup logs |
| ADC file not found | Wrong Windows mount path or ADC not generated | `.env` APPDATA and `Test-Path` |
| GCS 403 / Forbidden | Identity lacks bucket permission | Determine actual ADC identity and bucket IAM |
| Bucket not found | Wrong project or bucket name | `.env` values and Cloud Console |
| `updated_at` column not found | Metadata seed includes a table without that column | `INFORMATION_SCHEMA.COLUMNS` check |
| Parquet import/engine error | PyArrow missing or image not rebuilt | Docker image dependencies and worker logs |
| DAG not visible | DAG import error or file not mounted | DAG processor logs and Airflow UI import errors |
| Task queued for a long time | Worker unhealthy or no worker capacity | `docker compose ps` and worker logs |

## 19. Useful validation commands

Run from the `airflow-etl` folder:

```powershell
# Container state
docker compose ps

# Airflow API server logs
docker compose logs --tail=200 airflow-apiserver

# Scheduler and DAG parsing logs
docker compose logs --tail=200 airflow-scheduler
docker compose logs --tail=200 airflow-dag-processor

# Worker logs
docker compose logs --tail=200 airflow-worker

# Verify ADC file inside worker
docker compose exec airflow-worker sh -c "test -r /home/airflow/.config/gcloud/application_default_credentials.json && echo ADC-readable"

# Check Airflow version inside worker
docker compose exec airflow-worker airflow version

# Check DAG list from CLI
docker compose exec airflow-scheduler airflow dags list
```

## 20. Security and production-readiness checklist

The supplied Docker Compose configuration is a **local development setup**, not a production deployment blueprint. Before production:
- Use a supported managed Airflow platform or a properly secured, highly available Airflow deployment.
- Use a secrets backend for SQL passwords and sensitive connection values.
- Use a dedicated workload identity/service account; avoid long-lived JSON keys.
- Restrict Airflow UI access behind private networking, HTTPS, identity-aware access and strong authentication.
- Replace default development credentials.
- Secure PostgreSQL and Redis; do not expose them publicly.
- Pin and test dependency versions and rebuild images reproducibly.
- Configure remote, durable Airflow logs and backups.
- Define alerting, on-call ownership, retries, SLAs and recovery procedures.
- Validate idempotency, watermark boundaries, duplicate handling, schema changes and hard-delete strategy.
- Test realistic data volumes and worker memory/disk limits.
- Review bucket retention, encryption, audit logging and lifecycle policies.
- Run end-to-end tests in a non-production project before promoting.

A successful static check or a green Airflow task in a small test does not by itself certify production readiness.

## 21. Full Airflow UI screenshot gallery

### All domain DAGs

![All domain DAGs](images/all_running_dags_4_img.png)

### OMS extraction

![OMS extraction DAG](images/ecommerce_oms_pipeline_img.png)

### Payment extraction

![Payment extraction DAG](images/ecommerce_payment_pipeline_img.png)

### Warehouse extraction

![Warehouse extraction DAG](images/ecommerce_warehouse_pipeline_img.png)

### Logistics extraction

![Logistics extraction DAG](images/ecommerce_logistics_pipeline_img.png)

### Monitoring

![ETL monitoring DAG](images/ecommerce_etl_monitoring_pipeline_img.png)

### GCS Bronze folder browser

![GCS Bronze folder browser with bucket name blurred](images/gcs_bronze_bucket_structure_blurred.png)

---

## 22. Official product documentation

These external links are references to official product documentation (not links to another project folder):
- Apache Airflow Docker Compose: https://airflow.apache.org/docs/apache-airflow/stable/howto/docker-compose/
- Apache Airflow connections: https://airflow.apache.org/docs/apache-airflow/stable/howto/connection/
- Google Cloud Application Default Credentials: https://cloud.google.com/docs/authentication/application-default-credentials
- Cloud Storage IAM: https://cloud.google.com/storage/docs/access-control/iam-roles
- Cloud Storage buckets: https://cloud.google.com/storage/docs/creating-buckets
- SQL Server TCP/IP configuration: https://learn.microsoft.com/sql/database-engine/configure-windows/enable-or-disable-a-server-network-protocol

**Start small:** prove SQL Server connectivity, create and test all five Airflow connections, run the OMS DAG, verify Parquet in Bronze and audit/watermark rows in SQL Server. Only then run the other three domain DAGs.
