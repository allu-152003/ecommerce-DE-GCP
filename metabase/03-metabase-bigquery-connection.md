# 03 — Connect Metabase to BigQuery

Complete this after Metabase is running and you have the `metabase-bigquery` JSON key, if key creation is permitted by your organization.

## 1. Complete Metabase first-run setup

1. Open `http://<VM_EXTERNAL_IP>:3000` or `http://localhost:3000` through your SSH tunnel.
2. Choose the language.
3. Create the initial Metabase administrator account with a strong unique password.
4. If the wizard offers to add a database, add BigQuery now; otherwise finish setup and add it from Admin settings.
5. Keep the administrator account separate from dashboard users such as `user1`.

## 2. Add the BigQuery database

1. Click the grid/menu icon in the top-right corner.
2. Open **Admin settings → Databases → Add a database**.
3. Choose **Google BigQuery**.
4. Fill the fields (labels may vary slightly by version):

| Field | Value |
|---|---|
| Display name | `Ecommerce Gold - BigQuery` |
| Project ID | Your actual Google Cloud project ID; replace `PROJECT_ID` (not display name or project number) |
| Service account JSON file | Select the downloaded JSON key for `metabase-bigquery` |
| Datasets to sync | Choose **Only these…** and enter `ecommerce_gold` |

Use the file picker for the JSON credential when provided. Do not put the key in `.env`, Compose, Git, or a Docker image.

## 3. Save and validate

1. Click **Save** / **Save changes**.
2. Wait for the connection test and schema sync.
3. Open **Browse data** → `Ecommerce Gold - BigQuery` → `ecommerce_gold` and confirm the Gold tables appear.
4. Open **New → SQL query** and run a small query against a table that exists in your Gold schema. Example (confirm `fact_orders` exists first):

```sql
SELECT COUNT(*) AS row_count
FROM `PROJECT_ID.ecommerce_gold.fact_orders`;
```

Replace `PROJECT_ID` with the real project ID. To list the tables directly in BigQuery:

```sql
SELECT table_name
FROM `PROJECT_ID.ecommerce_gold.INFORMATION_SCHEMA.TABLES`
ORDER BY table_name;
```

## 4. Configure sync and scanning

In **Admin settings → Databases → Ecommerce Gold - BigQuery**:

- Restrict sync to `ecommerce_gold`; do not sync every dataset unless required.
- Choose a sensible schema-sync schedule. More frequent sync is not automatically better.
- Avoid scanning all field values when the dataset is large or when scans are not needed for dashboard filters.
- After Gold schema changes, trigger a schema sync and verify changed tables/fields.

## 5. Understand the identities

- BigQuery authenticates Metabase's database connection as `metabase-bigquery`.
- `user1` signs in to Metabase as a Metabase user.
- With a shared service-account connection, BigQuery generally sees the service account as the querying principal, not the individual Metabase user. Use Metabase groups, collection permissions and data permissions to control what `user1` can see.

## 6. Troubleshooting

| Error | Checks |
|---|---|
| Access denied | Confirm BigQuery Job User on the query project and Data Viewer on `ecommerce_gold`; verify the service account. |
| Dataset not found | Check exact project ID, dataset spelling and dataset location. |
| No tables appear | Check dataset sync filter, metadata permissions and run a schema sync. |
| Invalid JSON / credential error | Confirm the selected file is an unmodified service-account JSON key. |
| Query job permission error | Confirm BigQuery Job User on the project where query jobs are created. |
| Connection stopped working | Check whether the key was disabled/rotated, IAM grants changed or the service account was deleted. |

Inspect full Metabase error details and Google Cloud logs. Do not grant broad Owner, Editor or BigQuery Admin roles as a shortcut.

## Official references

- [Metabase Google BigQuery connection guide](https://www.metabase.com/docs/latest/databases/connections/bigquery)
- [Metabase adding and managing databases](https://www.metabase.com/docs/latest/databases/connecting)
