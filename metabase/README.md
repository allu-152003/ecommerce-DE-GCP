# Metabase folder — deployment, BigQuery connection and dashboards

This folder contains everything needed to deploy Metabase for the e-commerce analytics project and connect it to the BigQuery Gold layer. Follow the documents in order.

## Project configuration

| Setting | Value |
|---|---|
| Google Cloud project | `PROJECT_ID` (replace with your real project ID in the Metabase form) |
| BigQuery dataset | `ecommerce_gold` |
| Service account | `metabase-bigquery` |
| Metabase deployment | Ubuntu Server + Docker Compose |
| Metabase application database | PostgreSQL (`metabaseappdb`) with a persistent Docker volume |
| Time zone | `Asia/Kolkata` |
| Metabase web port | `3000` (restrict access at the cloud firewall) |

The service account is for Metabase-to-BigQuery access. Metabase users such as `user1` are separate application identities. BigQuery audit logs see the service account as the querying principal, so enforce user-level access inside Metabase as well.

## Folder contents

```text
metabase/
├── README.md                         # This guide and document index
├── 01-gcp-bigquery-setup.md          # APIs, service account, IAM and JSON key
├── 02-ubuntu-docker-deployment.md    # Ubuntu VM, Docker and Compose deployment
├── 03-metabase-bigquery-connection.md# Metabase UI connection and validation
├── 04-users-dashboards-operations.md # user1 access, dashboard plan, backup and support
├── docker-compose.yml                # Metabase + PostgreSQL containers
├── .env.example                      # Safe environment-variable template
├── .gitignore                        # Excludes real secrets and local files
├── dashboards/                       # Dashboard exports / reference files
│   └── dashboard1_metabase.pdf
└── sql_queries/                      # Saved SQL used to build Metabase questions
```

## Read the guides in this order

1. [Google Cloud and BigQuery preparation](01-gcp-bigquery-setup.md) — enable APIs, create/verify the service account, assign least-privilege IAM roles, review organization policy, and create a JSON key if permitted.
2. [Ubuntu Server and Docker deployment](02-ubuntu-docker-deployment.md) — prepare the VM, install Docker Engine and Compose, configure `.env`, start containers, and verify health.
3. [Connect Metabase to BigQuery](03-metabase-bigquery-connection.md) — complete the Metabase first-run wizard, add the BigQuery database, upload the JSON key, restrict sync to `ecommerce_gold`, and test a query.
4. [Users, dashboards and operations](04-users-dashboards-operations.md) — configure `user1`, collections and data permissions, build the planned dashboards, back up PostgreSQL and troubleshoot.

## Before deployment

- Confirm that `ecommerce_gold` exists and contains the Gold tables.
- Use the exact Google Cloud project ID from the Cloud Console; `PROJECT_ID` is a placeholder, not a literal project name.
- Never commit a real service-account JSON key, `.env`, passwords or encryption secrets.
- For a public deployment, use HTTPS through a reverse proxy/load balancer and a domain name. Do not expose Metabase directly to the whole internet on port 3000.
- Keep the Metabase application database (PostgreSQL) separate from the BigQuery analytics warehouse.

## Important security note about JSON keys

Google recommends avoiding long-lived service-account keys where an approved keyless identity method is available. This project guide documents JSON-key authentication because it is the credential flow supported by the Metabase BigQuery connection form. If your organization blocks key creation, do not weaken a broad organization policy. Ask the organization policy administrator for an approved narrowly scoped exception or an alternative authentication architecture supported by your Metabase deployment.

## Official references

- [Metabase: Google BigQuery connection](https://www.metabase.com/docs/latest/databases/connections/bigquery)
- [Metabase: add and manage databases](https://www.metabase.com/docs/latest/databases/connecting)
- [Docker Engine: install on Ubuntu](https://docs.docker.com/engine/install/ubuntu/)
- [Docker Compose: install plugin](https://docs.docker.com/compose/install/linux/)
- [Google Cloud: create and delete service-account keys](https://cloud.google.com/iam/docs/keys-create-delete)
- [Google Cloud: service-account key best practices](https://cloud.google.com/iam/docs/best-practices-for-managing-service-account-keys)
- [Google Cloud: BigQuery IAM roles](https://cloud.google.com/bigquery/docs/access-control)

## 📊 Metabase Dashboard Documentation

For the complete documentation of all four Metabase dashboards, including SQL queries, KPIs, and visualization details:

👉 [View Metabase Dashboard Documentation](Metabase_All_7_Ecommerce_Dashboards_README.md)
