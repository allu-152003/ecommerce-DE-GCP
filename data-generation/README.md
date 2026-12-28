# Data generation — SQL Server source

This folder contains the user's uploaded Python generator project and four SQL Server schema scripts. It generates linked synthetic e-commerce data and loads it into SQL Server. Airflow later extracts these SQL Server tables into GCS Bronze.

## Navigation

- [Python entry point](main.py)
- [Configuration](config/config.py)
- [Generator modules](generators/)
- [Bulk loader](loaders/bulk_loader.py)
- [SQL schemas](schemas/)
- [Table relationship diagram (PNG)](architecture/table-relationships.png)
- [Data generation flow diagram](architecture/data-generation-flow.png)
- [Uploaded original table-relationship diagram](architecture/table-relationships-uploaded.webp)
- [Parquet lifecycle notes](PARQUET_LIFECYCLE.md)
- [Original generator documentation](README_ALL_40_TABLES.md)

## Architecture

```mermaid
flowchart TD
    C[Generator configuration] --> M[main.py]
    M --> G1[OMS generator]
    M --> G2[Payment generator]
    M --> G3[Warehouse generator]
    M --> G4[Logistics generator]
    M --> G5[Remaining-table generator]
    G1 --> P[Parquet batches]
    G2 --> P
    G3 --> P
    G4 --> P
    G5 --> P
    P --> L[Bulk loader]
    L --> DB[(Four SQL Server databases)]
```

[Browse generator code](./generators/) · [Browse schemas](./schemas/) · [Browse loaders](./loaders/)

## Prerequisites (Windows)

1. SQL Server Developer Edition and SQL Server Management Studio.
2. Microsoft ODBC Driver 18 for SQL Server.
3. Python 3.10+ (the uploaded project was developed with a recent Python 3.13 environment; verify dependency compatibility for the Python version you choose).
4. Sufficient disk space for SQL Server data files, transaction logs, temporary Parquet batches and a safety reserve.

## Install

Open PowerShell in this folder:

```powershell
py -3.11 -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install --upgrade pip
pip install -r requirements.txt
```

If script activation is blocked:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\.venv\Scripts\Activate.ps1
```

## Connect the generator to SQL Server

The generator uses `pyodbc`. Edit `config/config.py` or set the environment variables supported by that file:

- `SQLSERVER_SERVER` (default in the uploaded code: `localhost\\SQLEXPRESS`)
- `SQLSERVER_ODBC_DRIVER` (default: `ODBC Driver 18 for SQL Server`)
- `SQLSERVER_USER` and `SQLSERVER_PASSWORD` for SQL authentication if configured.

The uploaded generator defaults to Windows Trusted Connection (`TRUSTED_CONNECTION=True`). For Windows authentication, run Python as a Windows user permitted to access the SQL Server instance. If using SQL authentication, configure the code's authentication setting intentionally and use environment variables for credentials; do not commit credentials.

### Verify the SQL Server instance

In SQL Server Configuration Manager:

1. Confirm the SQL Server (`SQLEXPRESS`) service is running.
2. Enable TCP/IP under SQL Server Network Configuration → Protocols for SQLEXPRESS.
3. Configure a known TCP port. For this project, the Airflow connection examples use port `1433`; verify that SQL Server is actually listening on that port.
4. Restart the SQL Server service after protocol/port changes.
5. Confirm Windows Firewall permits the selected inbound TCP port for the required local Docker connection.
6. Test from Windows before testing from Docker.

PowerShell checks:

```powershell
Get-Service -Name 'MSSQL$SQLEXPRESS'
Test-NetConnection localhost -Port 1433
netstat -ano | findstr :1433
```

If SQL Server is configured for a dynamic port, either configure a fixed port or use the actual port consistently. `localhost\\SQLEXPRESS` is an instance name; it is not itself a TCP port.

## Run a small pilot first

```powershell
python main.py --mode initial --target-gb 1 --create-schemas --start 2026-11-01 --end 2026-12-18
```

The `--target-gb` option in this uploaded code measures approximate **total allocated SQL Server database-file size across the four databases**, not compressed Parquet output size in GCS. It is not a guarantee of exact payload size.

After validating row counts, relationships, disk use and data quality, increase the target gradually. Do not jump directly to 50 or 100 GB.

## Incremental generation

```powershell
python main.py --mode incremental --incremental-orders 10000 --start 2026-12-19 --end 2026-12-19
```

The generator reads the existing maximum `order_id` and continues from the next identifier. Dependent generators populate related payment, warehouse and logistics records.

## Metadata and audit

The uploaded generator creates these OMS control tables:

- `dbo.generator_runs`
- `dbo.generator_table_audit`
- `dbo.generator_id_counters` (present as a counter structure; see code for current usage)

Example verification:

```sql
USE ecommerce_oms_db;
SELECT TOP (20) * FROM dbo.generator_runs ORDER BY started_at DESC;
SELECT TOP (100) * FROM dbo.generator_table_audit ORDER BY audit_id DESC;
SELECT MIN(order_id), MAX(order_id), COUNT_BIG(*) FROM dbo.orders;
```

Payment UTR verification:

```sql
USE ecommerce_payment_db;
SELECT TOP (20)
    payment_id, order_id, gateway_name, gateway_transaction_id,
    utr_no, transaction_status
FROM dbo.payment_transactions
ORDER BY payment_id DESC;
```

## 40 business table inventory

### OMS — 11

`marketplaces`, `sellers`, `customers`, `customer_addresses`, `categories`, `products`, `seller_listings`, `orders`, `order_items`, `order_status_history`, `replacement_return_requests`.

### Payment — 14

`payment_methods`, `payment_transactions`, `payment_attempts`, `cod_collection_records`, `fund_accounts`, `fund_account_transactions`, `rcn_records`, `bank_statement_headers`, `bank_statement_lines`, `refunds`, `commission_rules`, `seller_settlement_batches`, `seller_settlement_lines`, `seller_payout_transactions`.

### Warehouse — 7

`warehouses`, `inventory`, `inventory_movements`, `warehouse_orders`, `picking_packing`, `shipments`, `shipment_tracking_events`.

### Logistics — 8

`logistics_partners`, `partner_service_areas`, `logistics_shipments`, `delivery_attempts`, `cod_collections`, `cod_remittances`, `reverse_logistics`, `logistics_invoices`.

## Relationship diagram

![Uploaded 40-table relationship diagram](architecture/table-relationships.png)

The uploaded diagram is retained in its original WebP format at [architecture/table-relationships-uploaded.webp](architecture/table-relationships-uploaded.webp). It shows the domain links across customers, orders, order items, sellers, listings, products, payments, fund accounts, settlements, warehouses, inventory, shipments, logistics partners, COD and reverse logistics.

The SQL schemas are the authoritative source for column definitions and declared foreign keys. Some cross-database business relationships are carried by shared IDs in generator logic and are not enforced by SQL Server foreign keys.


## Business-driven generator changes

The existing four-database / 40-operational-table design is retained. The generator scripts were revised to create business-linked records rather than independent random values.

### Generation sequence

1. `01_generate_oms.py`: creates each order with 1–3 actual seller listings; `orders.total_amount` is derived from its order items except for a small, flagged order/item mismatch scenario. Multi-seller items in one order use the same marketplace. Order status history is chronological. Returns/replacements are only requested after delivery.
2. `02_generate_payment.py`: creates prepaid transactions from the OMS payment mode/status, records payment attempts, successful gateway clearing and fund-ledger receipts. COD expectations are created from the actual OMS order amount.
3. `03_generate_warehouse.py`: creates warehouse work only for eligible orders and forward shipments only for shipped/delivered/returned orders. Shipment events follow the forward-delivery lifecycle.
4. `04_generate_logistics.py`: maps the warehouse courier to the same logistics partner, generates delivery attempts and COD only for COD orders. COD collection/remittance amounts derive from the OMS order value and collected amount. Freight invoices derive from warehouse shipment freight.
5. `05_generate_remaining_tables.py`: derives refunds from return requests or paid cancellations, creates bank statements from prepaid receipts, processed refund debits and COD remittance credits, calculates seller settlements using category/marketplace commission rules, creates inventory movements and pick/pack records, records reverse logistics, and syncs COD facts back to Payment.

### Controlled exception scenarios

Most generated rows should be internally consistent. The following exceptions are deliberately injected at low configurable rates so reconciliation dashboards have meaningful findings. Configure them in `config/config.py` under `SCENARIO_RATES`.

- OMS: order header vs item total mismatch and RTO (return-to-origin) shipments.
- Payments: OMS/gateway status mismatch, missing UTR on a successful transaction, duplicate successful charge, and transaction amount mismatch.
- Bank reconciliation: missing statement line, amount mismatch, duplicate statement line and unidentified bank credit.
- Refunds: duplicate refund processing case and cancellation-after-payment refund.
- COD: short collection, non-collection, pending remittance and short remittance.
- Warehouse/logistics: RTO shipments, short pick/pack and freight invoice variance.

These are synthetic test rates, not industry benchmarks. Some exception counts overlap because one order may have more than one business event.

### Validate before scaling

After a pilot run, execute:

```powershell
python validate_business_data.py
```

The validation report checks order/item totals, payment coverage, missing UTRs, duplicate successful payments, refund totals, COD cross-system consistency, cancelled-order shipments, inventory quantities, settlement arithmetic and seller payout limits. Some non-zero results are expected because controlled exceptions are intentionally generated.

### Important operating note

The generator uses SQL Server as the source system and writes bounded Parquet batches before loading them. It removes each Parquet batch only after the SQL transaction commits. Run a small pilot and validate it before increasing `--target-gb`. The target is approximate total allocated SQL Server database-file size, not a guaranteed compressed GCS size.

## Important limitations

- The generator package has not been executed against your specific SQL Server instance as part of preparing this repository.
- `--target-gb` refers to allocated SQL Server database files, not GCS Parquet size.
- Run the 1 GB pilot and inspect SQL Server disk growth and temporary-file use before increasing the target.
- Back up development databases before re-running schema creation or large generation runs.
- A generation batch writes to several databases in sequence; SQL Server does not provide one cross-database transaction around the whole Python run. If a run fails after one generator has committed, stop and inspect the failed batch before starting another run. Do not assume the batch automatically rolls back across all four databases.
- The code was syntax-checked and its generated insert-column lists were compared with the existing SQL schemas, but it still requires a live SQL Server pilot to verify driver, permissions, schema state and runtime behaviour.
