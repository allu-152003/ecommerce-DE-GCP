# Metabase folder inventory

- `README.md` — project configuration and reading order.
- `01-gcp-bigquery-setup.md` — APIs, service account, IAM roles, organization policy and JSON key.
- `02-ubuntu-docker-deployment.md` — Ubuntu VM, Docker Engine, Docker Compose and deployment.
- `03-metabase-bigquery-connection.md` — first-run wizard, BigQuery connection, dataset sync and validation SQL.
- `04-users-dashboards-operations.md` — user/group permissions, seven dashboard areas, backup, upgrades and troubleshooting.
- `docker-compose.yml` — Metabase and PostgreSQL services with persistent PostgreSQL storage.
- `.env.example` — safe template; copy to `.env` on the server and replace sample secrets.
- `.gitignore` — excludes real credentials and local files.
- `dashboards/` — dashboard reference/export files.
- `sql_queries/` — SQL query files for saved Metabase questions.

Never place a real service-account JSON key or production `.env` in this folder or commit them to source control.
