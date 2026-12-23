# Metabase ↔ BigQuery Connection Guide

> **Status:** Guide for local Windows Docker and planned Google Cloud VM
> deployment. Never commit service-account JSON keys, passwords, tokens
> or other secrets to GitHub.

## 1. Purpose and architecture

Metabase is the BI/reporting layer. It connects to BigQuery and queries
the native warehouse tables. The current target is `ecommerce_dw`. After
all four source databases are migrated and the dimensional model is
validated, dashboards should use approved fact/dimension tables rather
than depend on raw operational tables.

``` text
Windows Docker (local learning)         Google Cloud VM Docker (later)
          |                                         |
       Metabase                                  Metabase
          |                                         |
          +-------------- BigQuery -----------------+
                              |
                         ecommerce_dw
```

## 2. GCP project details

  Setting            Value
  ------------------ ----------------------------------
  Project ID         `project-d4c8338f-55fd-48a5-813`
  Region             `asia-south1`
  BigQuery dataset   `ecommerce_dw`
  GCS bucket         `ecommerce-data-lake-shaik-2026`
  Service account    `metabase-bigquery`

The Metabase service account is separate from the Dataproc VM identity
and BigLake Cloud resource connection identity.

## 3. Create a dedicated service account

Google Cloud Console → select the project → IAM & Admin → Service
Accounts → Create service account.

-   Name: `metabase-bigquery`
-   Service account ID: `metabase-bigquery`
-   Description: `Read-only access for Metabase to BigQuery DW`

Expected principal format:

``` text
metabase-bigquery@project-d4c8338f-55fd-48a5-813.iam.gserviceaccount.com
```

Use the exact email shown in the Console.

## 4. Grant least-privilege BigQuery permissions

Metabase must be able to submit query jobs and read the selected
dataset.

  -----------------------------------------------------------------------------------
  Role                                Scope                   Purpose
  ----------------------------------- ----------------------- -----------------------
  BigQuery Job User                   Project                 Create BigQuery query
  (`roles/bigquery.jobUser`)                                  jobs

  BigQuery Data Viewer                `ecommerce_dw` dataset  Read table data and
  (`roles/bigquery.dataViewer`)                               schemas

  BigQuery Metadata Viewer            `ecommerce_dw` dataset  Discover metadata
  (`roles/bigquery.metadataViewer`)                           
  -----------------------------------------------------------------------------------

### 4.1 Project-level BigQuery Job User

1.  Open IAM & Admin → IAM.
2.  Confirm the correct project is selected.
3.  Click Grant access.
4.  Enter the Metabase service account email as the new principal.
5.  Select BigQuery Job User.
6.  Save.

### 4.2 Dataset-level Data Viewer and Metadata Viewer

1.  Open BigQuery Studio.
2.  Expand the project in Explorer.
3.  Open the `ecommerce_dw` dataset menu.
4.  Select Share / Manage permissions.
5.  Add the Metabase service account principal.
6.  Grant BigQuery Data Viewer.
7.  Add the same principal with BigQuery Metadata Viewer.
8.  Save and verify the dataset permissions.

Grant access to `ecommerce_external` only if Metabase must query Silver
external tables directly. Current plan: restrict it to `ecommerce_dw`.

## 5. Create and protect a JSON key for local development

For local Windows Docker authentication:

1.  Open IAM & Admin → Service Accounts.
2.  Select `metabase-bigquery`.
3.  Open Keys.
4.  Add key → Create new key → JSON.
5.  Download the key to a secure local folder.

Security: - Never commit the JSON key to GitHub. - Never paste the key
into chat, tickets, README files or screenshots. - Do not bake the key
into the Docker image. - Restrict Windows file-system permissions to the
account running Docker. - Rotate/revoke the key if exposed. - Follow
organization key-creation policies; do not weaken an organization policy
just to create a key.

Example secure location (replace `<your-user>`):

``` text
C:\Users\<your-user>\.gcp\metabase-bigquery.json
```

Suggested `.gitignore` entries:

``` gitignore
# Credentials and secrets
.env
.env.*
secrets/
credentials/
service-account*.json
*-service-account*.json
metabase-bigquery.json
```

Do not globally ignore every JSON file if the repository legitimately
tracks non-secret JSON configuration.

## 6. Run Metabase locally with Docker on Windows

### 6.1 Prerequisites

-   Docker Desktop installed and running.
-   Windows PowerShell.
-   Secure local copy of the BigQuery service-account JSON key.

Verify:

``` powershell
docker --version
docker compose version
docker info
```

### 6.2 Create the local project folder

``` powershell
mkdir C:\metabase-project
cd C:\metabase-project
```

### 6.3 Local learning Docker Compose

For a quick local learning instance, Metabase can use its embedded H2
application database with a persistent Docker volume. For a long-lived
or production deployment, use PostgreSQL as Metabase's application
database.

Example `docker-compose.yml`:

``` yaml
services:
  metabase:
    image: metabase/metabase:latest
    container_name: metabase
    ports:
      - "3000:3000"
    volumes:
      - metabase_data:/metabase-data
    environment:
      MB_DB_FILE: /metabase-data/metabase.db
      JAVA_TIMEZONE: Asia/Kolkata
    restart: unless-stopped

volumes:
  metabase_data:
```

For reproducible deployment, pin a tested Metabase version rather than
using `latest`. Check the official release page before selecting the
version.

Start and inspect:

``` powershell
docker compose up -d
docker ps
docker logs -f metabase
```

Open `http://localhost:3000` and complete the administrator setup.

### 6.4 Mount the JSON key into the container

Keep the credential outside the Git repository. Add a read-only bind
mount to the Metabase service, adjusting the host path:

``` yaml
services:
  metabase:
    volumes:
      - metabase_data:/metabase-data
      - "C:/Users/<your-user>/.gcp/metabase-bigquery.json:/run/secrets/metabase-bigquery.json:ro"
    environment:
      MB_DB_FILE: /metabase-data/metabase.db
      JAVA_TIMEZONE: Asia/Kolkata
```

The host file must exist. Recreate/update the service:

``` powershell
docker compose up -d
```

Do not put the JSON contents in the Compose file.

## 7. Add BigQuery in the Metabase UI

1.  Click the gear icon.
2.  Open Admin settings.
3.  Select Databases.
4.  Click Add a database.
5.  Choose Google BigQuery.
6.  Display name: `Ecommerce BigQuery DW`.
7.  Project ID: `project-d4c8338f-55fd-48a5-813`.
8.  Select only dataset `ecommerce_dw` initially.
9.  Choose service-account JSON authentication and provide the
    credential using the supported secure field/file upload in the
    installed Metabase version.
10. Save and test the connection.

Metabase UI labels and credential input options can vary by version.
Follow the actual BigQuery connector form in the installed release. Do
not put credential contents in source control or this README.

## 8. Test the connection

In Metabase's SQL editor:

``` sql
SELECT
  COUNT(*) AS total_cod_collections
FROM
  `project-d4c8338f-55fd-48a5-813.ecommerce_dw.cod_collections`;
```

Inspect sample rows:

``` sql
SELECT *
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_dw.cod_collections`
LIMIT 10;
```

Verify: - `ecommerce_dw` is visible. - Expected native tables are
listed. - Queries execute successfully. - The returned count matches
BigQuery. - No credential or IAM errors appear.

## 9. Common errors

  -----------------------------------------------------------------------
  Error                               Checks
  ----------------------------------- -----------------------------------
  `bigquery.jobs.create` denied       Confirm project-level BigQuery Job
                                      User for the Metabase service
                                      account

  Access denied reading table         Confirm Data Viewer on
                                      `ecommerce_dw`

  Dataset/table not visible           Confirm project, dataset location
                                      and metadata/data permissions

  Invalid JSON / credential error     Check JSON validity and the
                                      credential selected in Metabase

  File not found in container         Check Windows bind-mount path and
                                      read-only mount

  Query works in BigQuery UI but not  Confirm Metabase is authenticating
  Metabase                            as the intended service account

  Location mismatch                   Ensure BigQuery query job and
                                      dataset locations are compatible
  -----------------------------------------------------------------------

## 10. Deploy Metabase on a Google Cloud VM with Docker

This is a separate cloud deployment, planned after the local Docker
setup. Confirm current pricing before creating the VM.

### 10.1 Suggested learning VM

  Setting         Suggested value
  --------------- ---------------------------------------
  Name            `metabase-vm`
  Region / zone   `asia-south1` / `asia-south1-b`
  Machine type    `e2-standard-2`
  OS              Ubuntu 24.04 LTS
  Boot disk       30 GB
  Access          SSH; do not expose port 3000 publicly

VM compute, disk and IP/network resources may incur charges. Stopping a
VM does not necessarily stop persistent disk or reserved IP charges.

### 10.2 Install Docker Engine

Connect using the VM's SSH button. Run in the Ubuntu shell:

``` bash
sudo apt-get update
sudo apt-get install -y ca-certificates curl

sudo install -m 0755 -d /etc/apt/keyrings

sudo curl -fsSL \
  https://download.docker.com/linux/ubuntu/gpg \
  -o /etc/apt/keyrings/docker.asc

sudo chmod a+r /etc/apt/keyrings/docker.asc

echo \
  "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] \
  https://download.docker.com/linux/ubuntu \
  $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}") stable" \
  | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null

sudo apt-get update

sudo apt-get install -y \
  docker-ce docker-ce-cli containerd.io \
  docker-buildx-plugin docker-compose-plugin

sudo docker --version
sudo docker compose version
sudo docker run hello-world
```

### 10.3 Use PostgreSQL for Metabase application data

For a persistent VM deployment, use PostgreSQL for Metabase's own
application database. This database stores Metabase users, collections,
questions, dashboards and configuration; it is not the e-commerce
analytics warehouse.

Example `docker-compose.yml` (replace the password placeholder with a
strong secret; never commit it):

``` yaml
services:
  postgres:
    image: postgres:16
    container_name: metabase-postgres
    environment:
      POSTGRES_DB: metabaseappdb
      POSTGRES_USER: metabase
      POSTGRES_PASSWORD: CHANGE_TO_A_STRONG_SECRET
    volumes:
      - postgres_data:/var/lib/postgresql/data
    restart: unless-stopped

  metabase:
    image: metabase/metabase:latest
    container_name: metabase
    depends_on:
      - postgres
    ports:
      - "127.0.0.1:3000:3000"
    environment:
      MB_DB_TYPE: postgres
      MB_DB_DBNAME: metabaseappdb
      MB_DB_PORT: 5432
      MB_DB_USER: metabase
      MB_DB_PASS: CHANGE_TO_A_STRONG_SECRET
      MB_DB_HOST: postgres
      JAVA_TIMEZONE: Asia/Kolkata
    restart: unless-stopped

volumes:
  postgres_data:
```

Pin a tested Metabase image version before production. Store secrets in
a protected environment file or secret manager, not in Git.

Start:

``` bash
sudo docker compose up -d
sudo docker ps
sudo docker logs -f metabase
```

### 10.4 Secure access using an SSH tunnel

Keep Metabase bound to `127.0.0.1:3000` on the VM. From Windows
PowerShell:

``` powershell
gcloud compute ssh metabase-vm `
  --zone asia-south1-b `
  -- -L 3000:localhost:3000
```

Keep the SSH session open and browse to `http://localhost:3000`. This
avoids exposing the Metabase application port publicly.

For a production public deployment, use HTTPS behind a properly
configured reverse proxy/load balancer and suitable access controls.

### 10.5 BigQuery authentication from the VM

For the first learning deployment, a dedicated Metabase service-account
credential can be mounted securely into the container. Do not place the
JSON key in the image or Git repository.

For a hardened GCP deployment, prefer attaching a dedicated user-managed
VM service account with the required BigQuery permissions and using
Application Default Credentials if supported by the installed Metabase
BigQuery driver. This avoids distributing long-lived JSON keys. Do not
reuse the Dataproc or BigLake connection identity.

## 11. Dashboard plan --- later phase

Dashboards are intentionally not included yet. After all four databases
are migrated and the dimensional model is validated, build: 1. Order
operations and cancellations. 2. Payment and bank reconciliation. 3.
Seller settlements and profitability. 4. COD collection and remittance
reconciliation. 5. Warehouse inventory and fulfilment. 6. Shipment and
delivery partner performance. 7. Returns and reverse logistics.

Use approved fact/dimension tables and documented metric definitions as
dashboard sources. Add dashboard exports/screenshots to GitHub later; do
not commit credentials or customer-identifying data.

## 12. Security checklist

-   [ ] Dedicated `metabase-bigquery` identity created.
-   [ ] BigQuery Job User granted at project scope.
-   [ ] BigQuery Data Viewer granted on `ecommerce_dw`.
-   [ ] BigQuery Metadata Viewer granted on `ecommerce_dw`.
-   [ ] Credential stored outside the Git repository.
-   [ ] Credential mounted read-only for local Docker.
-   [ ] `.gitignore` excludes credential/secrets paths.
-   [ ] VM application port is not publicly exposed.
-   [ ] VM deployment uses persistent PostgreSQL application storage.
-   [ ] Production deployment uses HTTPS and controlled access.
-   [ ] Key rotation/revocation process documented.

## 13. Official references

-   Metabase Docker:
    https://www.metabase.com/docs/latest/installation-and-operation/running-metabase-on-docker
-   Metabase BigQuery connection:
    https://www.metabase.com/docs/latest/databases/connections/bigquery
-   Google Cloud IAM: https://cloud.google.com/iam/docs
-   BigQuery datasets: https://cloud.google.com/bigquery/docs/datasets
-   BigQuery Cloud resource connections:
    https://cloud.google.com/bigquery/docs/create-cloud-resource-connection
