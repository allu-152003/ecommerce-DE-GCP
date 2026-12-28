# 04 — Metabase users, dashboards and operations

## 1. Create or verify `user1`

1. Sign in as the Metabase administrator.
2. Open **Admin settings → People**.
3. Invite `user1` or verify the existing account.
4. Add the user to a group such as `Ecommerce Dashboard Viewers`.
5. Do not make `user1` an administrator.

## 2. Configure collection permissions

1. Open **Admin settings → Permissions → Collections** (menu names can vary by version).
2. Find the collection containing the e-commerce dashboards.
3. Give `Ecommerce Dashboard Viewers` **View** access.
4. Do not grant Curate or Manage unless the user must edit/administer the collection.
5. Ensure the saved questions used by dashboards are stored in a collection the group can view.

## 3. Configure data permissions

1. Open **Admin settings → Permissions → Data**.
2. Locate `Ecommerce Gold - BigQuery`.
3. Grant only the read access required for dashboards, preferably restricted to `ecommerce_gold` and the required tables.
4. Do not grant write access or unrelated database access.
5. Test in a separate browser session logged in as `user1`, not as admin.

Metabase permissions complement BigQuery IAM; they do not replace it. The service account has Google Cloud permissions, while Metabase applies user/group permissions in the application. Verify that `user1` cannot browse unrelated collections or databases.

## 4. Seven planned dashboards

Use the SQL files in `sql_queries/` as the starting point. Keep queries consistent with the current 38-table Gold model and validate every join against the actual Gold DDL and data. BigQuery does not enforce foreign keys in the supplied model.

1. **Executive Business Overview** — revenue, orders, average order value, order status and trends.
2. **Payments & Reconciliation** — payment success/failure, refunds, settlements and reconciliation.
3. **Seller & Marketplace Performance** — seller sales, commissions, marketplace contribution and seller performance.
4. **Product & Category Performance** — product/category revenue, units sold and product mix.
5. **Inventory & Warehouse Operations** — stock availability, inventory movement and warehouse fulfilment.
6. **Logistics & Delivery Performance** — shipment status, delivery performance, delays and logistics partners.
7. **Returns, COD & Customer Experience** — returns, replacements, COD collections and customer experience.

Use the Gold master ERD and dashboard-specific ERDs in the BigQuery folder to understand relationships. These dashboard areas are a build plan, not completed dashboards.

## 5. Test as `user1`

- [ ] User can sign in.
- [ ] User can open the intended dashboard collection.
- [ ] User can view dashboards and underlying saved questions.
- [ ] User can use permitted filters.
- [ ] User cannot edit/delete dashboards unless intended.
- [ ] User cannot access unrelated collections or databases.
- [ ] User cannot access Admin settings.

## 6. Back up PostgreSQL

PostgreSQL stores Metabase users, dashboards, questions, collections and settings. A persistent Docker volume is not a backup. Schedule backups and store them outside the VM.

Example from the directory containing `docker-compose.yml` (adjust database/user values to match `.env`):

```bash
mkdir -p backups
docker compose exec -T postgres pg_dump -U metabase -d metabaseappdb \
  > "backups/metabaseappdb-$(date +%F-%H%M).sql"
```

Protect backup files because they contain Metabase application data. Test restoration on a separate environment. Keep the encryption key securely backed up too.

## 7. Upgrade carefully

1. Read release notes for the target Metabase version.
2. Back up PostgreSQL and securely preserve `.env` and the encryption key.
3. Update the Metabase image tag in `docker-compose.yml` deliberately; do not blindly use `latest` in production.
4. Run:

```bash
docker compose pull metabase
docker compose up -d
```

5. Review logs and test login, BigQuery connection, dashboards and permissions. Keep a rollback plan. Never delete the PostgreSQL volume during an upgrade.

## 8. Troubleshooting commands

```bash
docker compose ps
docker compose logs --tail=200 metabase
docker compose logs --tail=100 postgres
docker compose config
sudo ss -lntp | grep 3000
df -h
```

| Problem | Checks |
|---|---|
| Metabase page does not open | Container status, VM IP, port mapping, cloud firewall, SSH tunnel or proxy. |
| Container restarts | Metabase logs, RAM/disk and `.env` values. |
| PostgreSQL unhealthy | `MB_DB_*` values match between Compose and `.env`; inspect PostgreSQL logs. |
| BigQuery query fails for user | Metabase data/collection permissions and service-account IAM. |
| Dashboard is blank | Run its saved question as admin; verify filters, date ranges, table names and data availability. |
| BigQuery costs rise | Review query patterns, dashboard auto-refresh, metadata scans, date filters and BigQuery job usage. |
| JSON key lost/exposed | Create a replacement if permitted; revoke/disable exposed key and update Metabase connection. |

## Official references

- [Metabase permissions](https://www.metabase.com/docs/latest/permissions/introduction)
- [Metabase collections](https://www.metabase.com/docs/latest/permissions/collections)
- [Metabase backup and restore](https://www.metabase.com/docs/latest/installation-and-operation/backup-and-restore)
- [Metabase upgrades](https://www.metabase.com/docs/latest/installation-and-operation/upgrading-metabase)
