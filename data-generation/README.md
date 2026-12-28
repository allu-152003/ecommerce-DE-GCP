# E-commerce synthetic data generator (SQL Server source)

This folder creates a **business-connected synthetic e-commerce dataset** in the four SQL Server databases already defined by this project. It is designed to provide realistic source data for the downstream engineering project:

`SQL Server (4 databases) → Airflow → GCS Bronze → Dataproc / PySpark → GCS Delta Silver → BigQuery Gold → Metabase`

This guide is the single entry point for the data-generation module. It combines the former `README.md` and `README_ALL_40_TABLES.md`. The separate all-tables README has been removed; its relevant information is included here. **The folder structure, Python generator modules, SQL schema files, configuration, diagrams and other files are retained.**

---

## 1. Business problem: why generate this data?

An e-commerce marketplace does not have one simple `orders` table. A single customer order creates connected business events in order management, payment processing, seller accounting, warehouse operations and last-mile logistics. Those systems must agree on shared identifiers and amounts, but they often have different statuses, timestamps and operational responsibilities.

This project simulates those systems so that a data engineer can build and demonstrate a complete analytics pipeline without using confidential production customer or payment information.

### Business problems represented by the generated data

| Business problem | What the synthetic source data lets the analytics team investigate |
|---|---|
| Order visibility | Which orders were placed, confirmed, cancelled, shipped, delivered, returned or returned-to-origin (RTO)? |
| Marketplace performance | Which marketplace, seller, category and product contribute orders and sales? |
| Payment reconciliation | Does the payment gateway transaction match the OMS order amount and payment status? Can a successful payment be matched using its UTR / gateway reference? |
| Duplicate or failed charges | Are there duplicate successful charges, failed attempts or gateway/OMS status disagreements? |
| COD control | How much cash should the delivery partner collect, how much was collected, and how much was remitted to the marketplace? |
| Refund control | Were refunds initiated for eligible returns or paid cancellations? Are duplicate, delayed or incorrect refunds present? |
| Seller settlement | What is the seller's gross sale, marketplace commission, fees, tax deduction, refund adjustment and final payable amount? |
| Bank reconciliation | Do bank statement credits/debits reconcile with gateway receipts, refunds and COD remittances? |
| Inventory and fulfilment | Was stock available, reserved, moved, picked and packed for an order? Are inventory quantities and movements consistent? |
| Delivery performance | Which logistics partner handled the shipment? Were delivery attempts successful? Was an order delivered, delayed or returned to origin? |
| Reverse logistics | What happens to an item after a return or replacement request? Can it be linked back to the original order item and shipment? |
| Data quality | Can the pipeline identify nulls, duplicate events, amount mismatches, missing references and inconsistent statuses? |

### Why synthetic data is useful for data engineering

The generated records are intended to exercise the full engineering lifecycle, not just to fill disk space:

1. **Source ingestion:** extract relational data from four SQL Server databases.
2. **Incremental processing:** identify newly generated orders and dependent records using increasing IDs and timestamps.
3. **Bronze storage:** land source extracts in GCS while retaining source-level history and traceability.
4. **Silver transformation:** standardize types and timestamps, handle nulls and duplicates, validate relationships and produce Delta tables.
5. **Gold modelling:** create business-ready facts and dimensions for reporting.
6. **Reconciliation:** compare orders, gateway payments, bank statements, refunds, COD, settlements and payouts.
7. **Visualization:** build Metabase dashboards that help explain business performance and operational exceptions.

The exception scenarios are deliberately injected at low configurable rates. They are test cases, **not real industry benchmarks** and must not be interpreted as actual marketplace performance.

---

## 2. Existing source databases and table design

The generator uses the four existing databases. It does not require a fifth operational database.

| Source database | Domain | Operational tables |
|---|---|---:|
| `ecommerce_oms_db` | Marketplace, customer, product, seller, order and return management | 11 |
| `ecommerce_payment_db` | Gateway transactions, COD payment records, bank reconciliation, refunds and seller settlements | 14 |
| `ecommerce_warehouse_db` | Warehouse, inventory, order fulfilment, picking, packing and shipment events | 7 |
| `ecommerce_logistics_db` | Delivery partners, delivery attempts, COD collection/remittance and reverse logistics | 8 |
| **Total** | | **40 business tables** |

The OMS database also contains three **generator-control/audit tables** (`generator_runs`, `generator_table_audit`, `generator_id_counters`). These are not counted in the 40 operational business tables. They help track generator execution and inserted row counts.

### 2.1 OMS — `ecommerce_oms_db` (11 business tables)

The Order Management System (OMS) is the business starting point. It defines who bought what, from which marketplace/seller, for how much, and the current order lifecycle state. The `order_id` created here is the key used by the other domains.

| Table | Why the business needs it | Important relationships / downstream use |
|---|---|---|
| `marketplaces` | Identifies the marketplace/channel through which an item is sold. | Referenced by sellers/listings/orders; supports marketplace revenue and order comparisons. |
| `sellers` | Stores seller identities participating in the marketplace. | Referenced by seller listings and order items; supports seller sales and settlement reporting. |
| `customers` | Represents customers placing orders without using real personal data. | Parent for customer addresses and orders; supports customer/order analysis. |
| `customer_addresses` | Represents delivery destinations associated with customers. | Linked to customers and orders; supports address completeness and delivery analysis. |
| `categories` | Groups products into business categories. | Referenced by products/listings and commission rules; supports category sales and commission analysis. |
| `products` | Defines the product catalogue. | Referenced by seller listings and order items; supports product/category performance. |
| `seller_listings` | Connects a seller's offer for a product to a marketplace, price and cost price. | Used to create order items and calculate seller gross margin/commission inputs. |
| `orders` | Stores the order header: customer, marketplace, dates, status, payment mode/status and total amount. | Main business entity; joins to order items, payments, fulfilment, logistics and settlement data through `order_id`. |
| `order_items` | Stores each product/seller line within an order, including quantity, unit price, line total and seller cost. | Joins order headers to product, seller and listing; enables item-level revenue and cost analysis. |
| `order_status_history` | Preserves the sequence of order status changes over time. | Supports order lifecycle, processing-time and status-transition analysis. |
| `replacement_return_requests` | Records return/replacement requests against delivered order items. | Links to order/order item; drives refund and reverse-logistics scenarios. |

### 2.2 Payment — `ecommerce_payment_db` (14 business tables)

The payment domain answers whether money was collected, where it was collected, whether the bank record agrees, what must be refunded and what is payable to sellers.

| Table | Why the business needs it | Important relationships / downstream use |
|---|---|---|
| `payment_methods` | Defines supported payment methods such as UPI, card, net banking, wallet and COD. | Referenced by payment transactions; supports payment-method mix. |
| `payment_transactions` | Records the gateway transaction for a prepaid order, including amount, gateway, status and UTR/reference. | Joins to OMS using `order_id`; central to payment reconciliation and success/failure reporting. |
| `payment_attempts` | Records individual attempts, including retries and failed attempts. | Joins to payment transaction/order; supports retry rate and failure analysis. |
| `cod_collection_records` | Records the expected COD amount and collection-side status in the payment domain. | Joins to OMS order and logistics COD facts; used to reconcile expected versus collected cash. |
| `fund_accounts` | Represents marketplace-controlled accounts such as a nodal account/current account. | Parent for fund-account transactions; supports fund-flow analysis. |
| `fund_account_transactions` | Records money credited/debited to marketplace fund accounts. | Links gateway receipts/refunds or other money movements to a fund account. |
| `rcn_records` | Stores reconciliation reference/record information used to match payment activity. | Supports transaction-to-reconciliation traceability; inspect the schema for exact reference columns. |
| `bank_statement_headers` | Represents a bank statement or statement batch for a bank account and period. | Parent for statement lines; supports statement-level reconciliation. |
| `bank_statement_lines` | Stores individual bank credits/debits and their references/amounts. | Matched to gateway receipts, refunds and COD remittances; detects missing, duplicate or unmatched entries. |
| `refunds` | Records refund requests and processing outcomes against paid orders/transactions. | Joins to order/payment and return/cancellation events; supports refund amount and ageing analysis. |
| `commission_rules` | Defines marketplace commission rates by marketplace/category and effective dates. | Used to calculate seller settlement deductions; supports commission audit. |
| `seller_settlement_batches` | Stores seller-level settlement calculations for a settlement cycle. | Parent for settlement lines and payouts; supports net payable and settlement status. |
| `seller_settlement_lines` | Provides the order/item-level components included in a seller settlement. | Links seller settlement to underlying order items, gross sales, commission and adjustments. |
| `seller_payout_transactions` | Records payout transactions made to sellers against settlement batches. | Joins to settlement batches; supports paid-versus-payable reconciliation. |

### 2.3 Warehouse — `ecommerce_warehouse_db` (7 business tables)

The warehouse domain represents the physical fulfilment of an order after it is accepted for processing. It helps answer whether stock existed and whether the warehouse picked, packed and dispatched the correct order.

| Table | Why the business needs it | Important relationships / downstream use |
|---|---|---|
| `warehouses` | Defines fulfilment locations. | Referenced by inventory and warehouse orders; supports warehouse-level operations. |
| `inventory` | Stores current stock quantities, including available, reserved and damaged quantities. | Product/warehouse stock view; supports stock availability and shortage analysis. |
| `inventory_movements` | Records stock changes such as receipt, reservation, dispatch or adjustment. | Explains how inventory balances changed; supports inventory audit. |
| `warehouse_orders` | Represents the warehouse work/order fulfilment record for an OMS order. | Joins warehouse processing to OMS `order_id`; supports fulfilment status and backlog reporting. |
| `picking_packing` | Records item picking and packing activity for a warehouse order. | Links warehouse order to order items; supports pick/pack accuracy and processing analysis. |
| `shipments` | Stores the forward shipment created for an eligible warehouse order, including courier/freight information. | Joins to warehouse order and OMS order; connects to tracking and logistics. |
| `shipment_tracking_events` | Stores shipment movement/status events over time. | Joins to shipment; supports dispatch-to-delivery timelines and shipment status history. |

### 2.4 Logistics — `ecommerce_logistics_db` (8 business tables)

The logistics domain represents the delivery partner's execution after warehouse dispatch. It also captures COD cash collection/remittance and the reverse movement of returned items.

| Table | Why the business needs it | Important relationships / downstream use |
|---|---|---|
| `logistics_partners` | Defines courier/delivery partners. | Referenced by service areas and logistics shipments; supports partner performance comparisons. |
| `partner_service_areas` | Defines the areas a delivery partner serves. | Links partner to serviceability geography; supports serviceability checks. |
| `logistics_shipments` | Represents the logistics-side shipment record and partner assignment. | Matched to warehouse shipment/order; supports end-to-end shipment tracking. |
| `delivery_attempts` | Records each delivery attempt and its outcome/reason. | Joins to logistics shipment; supports first-attempt delivery and failed-attempt analysis. |
| `cod_collections` | Records cash collected by the delivery partner for COD orders. | Joins to logistics shipment/order and payment COD record; supports expected-versus-collected reconciliation. |
| `cod_remittances` | Records COD cash remitted by the partner to the marketplace. | Joins to COD collection; supports collected-versus-remitted and pending-cash analysis. |
| `reverse_logistics` | Records reverse pickup/return movement for returned or RTO items. | Joins to order/return/shipment context; supports return pickup and reverse-flow analysis. |
| `logistics_invoices` | Records freight/logistics charges invoiced by partners. | Joins to shipment/partner; supports freight cost and invoice variance analysis. |

### 2.5 Generator-control tables (not part of the 40 business tables)

| Table | Purpose |
|---|---|
| `generator_runs` | One row per generator execution, including mode, status, requested target/order count, order ID range and error details. |
| `generator_table_audit` | Stores per-table row counts before/after a run and inserted-row counts, so you can inspect what the generator populated. |
| `generator_id_counters` | Provides a counter structure for generated identifiers. The current generator also obtains the next order ID from the existing maximum `orders.order_id`; inspect code before assuming every entity uses this table. |

> The SQL schema files are authoritative for exact column names, data types and declared constraints. Some relationships cross database boundaries and are implemented by shared IDs in the generator; SQL Server cannot enforce every cross-database relationship as a normal foreign key.

---

## 3. How the generated records connect

The generator runs in a dependency order. It creates an OMS order first and then creates the related business events in the other databases using the same order ID.

```mermaid
flowchart TD
    A[Customer / Product / Seller Listing] --> B[OMS: Order + Order Items + Status History]
    B --> C[Payment: Gateway Transaction + Attempts + Fund Ledger]
    B --> D[Warehouse: Warehouse Order + Pick/Pack + Shipment]
    D --> E[Logistics: Partner Shipment + Delivery Attempts]
    C --> F[Bank Statement / Refund / Seller Settlement]
    E --> G[COD Collection + COD Remittance + Reverse Logistics]
    D --> H[Inventory + Inventory Movements]
    F --> I[Reconciliation and Seller Payout]
    G --> J[Business analytics / Gold facts]
    H --> J
    I --> J
```

### Generation sequence in the code

1. `generators/01_generate_oms.py` creates master data when required and generates order headers, 1–3 order items per order, chronological status history and eligible return/replacement requests. An order's normal total is calculated from its order items. A small configured exception rate deliberately changes selected totals for reconciliation testing.
2. `generators/02_generate_payment.py` reads the new OMS orders. It creates prepaid gateway transactions and attempts, successful clearing/fund ledger records, and COD expected-collection records for COD orders. It uses gateways such as PayU, Razorpay and Cashfree in the generated scenarios.
3. `generators/03_generate_warehouse.py` reads the same new OMS orders and creates eligible warehouse work, picking/packing, inventory-related activity, forward shipments and shipment tracking events.
4. `generators/04_generate_logistics.py` uses the warehouse shipment/courier context to create logistics shipments, delivery attempts, COD collection/remittance and freight invoice records. COD records are created only for COD orders.
5. `generators/05_generate_remaining_tables.py` fills the remaining existing business tables using the events already created: refunds, bank statement headers/lines, seller settlement batches/lines, seller payouts, inventory movements, pick/pack details, service areas, reverse logistics and related COD synchronization. It does not create a new operational database or new operational schema.

The sequence matters. Do not run the payment, warehouse or logistics modules independently for a new order batch; use `main.py` so the shared order ID range and dependencies are coordinated.

---

## 4. Controlled business exceptions

Most rows are intended to be internally consistent. A small number of deliberate exceptions make it possible to test data-quality rules, reconciliation logic and dashboard alerts.

| Domain | Scenario generated | Why it matters to the business |
|---|---|---|
| OMS | Order header total differs from the sum of order-item totals | Detect incorrect order totals and revenue discrepancies. |
| OMS / Logistics | RTO shipments and lifecycle variations | Test delivery failure and return-to-origin reporting. |
| Payment | OMS payment status differs from gateway transaction status | Detect payment state synchronization issues. |
| Payment | Successful transaction has a missing UTR/reference | Test whether a payment can be reconciled without a bank reference. |
| Payment | Duplicate successful payment or transaction amount mismatch | Detect duplicate charging and incorrect payment amounts. |
| Bank | Missing statement line, duplicate statement line, amount mismatch or unidentified credit | Test bank reconciliation and suspense/unmatched transaction handling. |
| Refund | Duplicate refund processing case and paid cancellation refund | Detect over-refunding and refunds that need cancellation reconciliation. |
| COD | Short collection, no collection, pending remittance or short remittance | Track cash leakage and partner remittance ageing. |
| Warehouse | Pick/pack mismatch | Test fulfilment accuracy. |
| Logistics | Freight invoice variance | Detect partner billing differences. |

Rates are configured in `config/config.py` under `SCENARIO_RATES`. They are synthetic test rates, not production expectations. Some exception counts overlap because one order can contain multiple related events.

---

## 5. Folder navigation

The existing folder layout is retained.

```text
data-generation/
├── architecture/                 # Existing data-flow and relationship diagrams
├── config/
│   └── config.py                 # SQL Server connection and generation settings
├── data/
│   └── temporary_batches/        # Temporary Parquet batches
├── generators/
│   ├── 01_generate_oms.py        # OMS master data, orders and order events
│   ├── 02_generate_payment.py    # Payment, gateway and fund records
│   ├── 03_generate_warehouse.py  # Warehouse, inventory and forward shipment
│   ├── 04_generate_logistics.py # Delivery, COD and logistics records
│   ├── 05_generate_remaining_tables.py # Remaining 40-table business coverage
│   └── common.py                 # Shared connection, Parquet and helper functions
├── loaders/
│   ├── bulk_loader.py            # Parquet-to-SQL Server bulk loading
│   └── database_monitor.py       # Database size and row-count reporting
├── schemas/
│   ├── oms_schema.sql
│   ├── payment_schema.sql
│   ├── warehouse_schema.sql
│   └── logistics_schema.sql
├── main.py                       # Recommended entry point for all runs
├── validate_business_data.py    # Cross-database business validation checks
├── requirements.txt
└── README.md                      # This guide
```

Other existing files such as `.gitignore`, `CHANGELOG.md`, `PARQUET_LIFECYCLE.md` and diagrams remain in the folder.

---

## 6. Prerequisites (Windows development machine)

Before generating data, confirm:

1. SQL Server Developer Edition (or another compatible SQL Server edition) is installed and running.
2. SQL Server Management Studio (SSMS) is available to inspect databases and run verification SQL.
3. Microsoft ODBC Driver 18 for SQL Server is installed.
4. Python is installed. Use a Python version supported by all packages in `requirements.txt`; Python 3.11 is a sensible starting point. The uploaded code previously showed a Python 3.13 cache, but that alone does not prove every dependency is compatible with 3.13.
5. Enough free disk space exists for SQL Server database files, transaction logs and temporary Parquet batches. The configured safety reserve is 18 GB.
6. You have permission to create/use the four databases and write to their tables.

### Check SQL Server service and TCP connectivity

For the default named instance `SQLEXPRESS`, open PowerShell:

```powershell
Get-Service -Name 'MSSQL$SQLEXPRESS'
```

If Airflow in Docker must connect to SQL Server, enable TCP/IP in SQL Server Configuration Manager and configure a known static TCP port. Check the actual listener; do not assume a named instance is listening on 1433:

```powershell
Test-NetConnection localhost -Port 1433
netstat -ano | findstr :1433
```

If SQL Server uses a dynamic port, either configure a static port or use the actual port consistently in the generator and Airflow connection. `localhost\SQLEXPRESS` is an instance name, not a TCP port. First confirm the generator can connect from Windows; test Docker/Airflow connectivity separately.

---

## 7. Install the Python environment

Open PowerShell and change directory to the `data-generation` folder (the folder containing `main.py`):

```powershell
cd path\to\your-repository\data-generation
py -3.11 -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install --upgrade pip
pip install -r requirements.txt
```

If PowerShell blocks activation, run this only for the current PowerShell process, then activate again:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\.venv\Scripts\Activate.ps1
```

Confirm Python and dependencies:

```powershell
python --version
pip list
```

---

## 8. Configure the existing SQL Server connection

Open `config/config.py`. The uploaded configuration contains placeholder values for the SQL Server host/user/password; replace them with your own local settings. Do not commit real passwords to GitHub.

### Option A — Windows Integrated Authentication

Use this when the Windows account running Python is permitted to connect to SQL Server:

```python
SQLSERVER_SERVER = r"localhost\SQLEXPRESS"  # or your configured host,port
TRUSTED_CONNECTION = True
```

The process must run under the authorized Windows user. The configured ODBC driver must be installed.

### Option B — SQL Server Authentication

Use SQL Server Authentication only if it is enabled and a dedicated login has permission to use the four databases. Set the connection values in `config/config.py` or through the supported environment variables, and change the existing `TRUSTED_CONNECTION` setting to `False`:

```python
SQLSERVER_SERVER = "localhost,1433"  # use the actual server and TCP port
TRUSTED_CONNECTION = False
SQL_USERNAME = os.getenv("SQLSERVER_USER", "")
SQL_PASSWORD = os.getenv("SQLSERVER_PASSWORD", "")
```

Set the environment variables in PowerShell rather than writing a real password into the source file:

```powershell
$env:SQLSERVER_USER = "your_sql_login"
$env:SQLSERVER_PASSWORD = "your_password"
$env:SQLSERVER_SERVER = "localhost,1433"
```

**Important:** the current code sets `TRUSTED_CONNECTION = True` as a constant. Environment variables for username/password do not automatically switch it to SQL authentication. You must deliberately set that constant to `False` for Option B. Keep credentials out of source control and rotate any credential that was ever committed.

### Test the connection before generating data

From the activated virtual environment, run:

```powershell
python -c "from loaders.bulk_loader import connect; c=connect('master'); print('SQL Server connection OK'); c.close()"
```

If this fails, do not start a large generation run. Fix the driver, host/instance, authentication, service or TCP configuration first.

---

## 9. Create or verify the four existing schemas

The project uses the four schema files under `schemas/`. The recommended first run includes `--create-schemas`:

```powershell
python main.py --mode initial --target-gb 1 --create-schemas --start 2026-11-01 --end 2026-11-30
```

The schema scripts are executed against the four database names used by the project. The Python entry point reports that existing databases and tables are preserved; review the SQL scripts before running in any environment containing valuable data. Back up databases before first use or before a large run.

Do not manually run only one domain generator. `main.py` coordinates the four domains and the remaining-table generator in the correct order.

---

## 10. Generate data gradually: 1 GB, then 5 GB, then larger targets

### Critical meaning of `--target-gb`

`--target-gb` is the target **total allocated SQL Server database-file size across all four databases combined**. It is not the number of new GB to append and is not the compressed Parquet size or GCS Bronze size. SQL Server allocates data/log files in pages and growth increments, so the final value may overshoot the requested target slightly.

The initial mode checks the current allocated size and generates batches until the total reaches the target or the configured safety reserve prevents another batch.

### Step 1 — First pilot: target 1 GB

After the SQL connection test and backup, run:

```powershell
python main.py --mode initial --target-gb 1 --create-schemas --start 2026-11-01 --end 2026-11-30
```

Wait until the command reports `Run completed`. Check the allocated database size, order range and table audit counts. A 1 GB pilot is for validating the generator and relationships; it is not a guarantee that every table has a large number of rows.

### Step 2 — Increase the total target to 5 GB

After the 1 GB run completes successfully, run:

```powershell
python main.py --mode initial --target-gb 5 --start 2026-11-01 --end 2026-11-30
```

This continues from the existing maximum `order_id` and grows the **combined total** toward 5 GB. It does not recreate the four databases or start order IDs from 1.

### Step 3 — Continue to 10 GB, 20 GB or larger

Only after checking disk capacity, database health and data quality, increase the total target:

```powershell
python main.py --mode initial --target-gb 10 --start 2026-11-01 --end 2026-11-30
python main.py --mode initial --target-gb 20 --start 2026-11-01 --end 2026-11-30
```

You can use 40, 50 or 100 GB only if the machine has sufficient free disk space for the requested additional database allocation **plus the 18 GB safety reserve** and any extra operational headroom for transaction logs/backups. Do not jump to a large target before a successful pilot.

### Step 4 — Add a fixed number of new orders (incremental mode)

Use incremental mode when you want to simulate a new business period rather than grow to a target size. For example, generate 3,000 additional orders:

```powershell
python main.py --mode incremental --incremental-orders 3000 --start 2026-12-01 --end 2026-12-03
```

This creates 3,000 new OMS orders and then creates their dependent payment, warehouse, logistics and remaining-table records. The generator continues from the existing maximum order ID. The `--target-gb` option is not what controls the number of incremental orders; use `--incremental-orders` for that.

If by “3” you meant a **3 GB total target**, note that after the database files have already reached 5 GB, running with `--target-gb 3` will correctly generate nothing because the target is already met. To add 3,000 new orders, use the incremental command above.

### Useful command options

| Argument | Meaning | Default |
|---|---|---:|
| `--mode initial` | Generate batches until the combined allocated DB size reaches target | `initial` |
| `--mode incremental` | Generate a fixed number of additional orders | — |
| `--target-gb N` | Total allocated SQL Server size target across all four databases | 50 |
| `--incremental-orders N` | Number of new orders in incremental mode | 10,000 |
| `--batch-orders N` | First batch size for initial mode | 10,000 |
| `--max-batch-orders N` | Upper limit for later automatically estimated batches | 25,000 |
| `--start YYYY-MM-DD` | Start date used by generated business events | From config |
| `--end YYYY-MM-DD` | End date used by generated business events | From config |
| `--create-schemas` | Execute the four existing schema scripts before generation | Off |

For a smaller first batch, for example 1,000 orders per first batch:

```powershell
python main.py --mode initial --target-gb 1 --create-schemas --batch-orders 1000 --max-batch-orders 5000 --start 2026-11-01 --end 2026-11-30
```

### Safety and recovery rules

- The configured minimum free disk reserve is 18 GB. The initial mode also checks that enough free space exists for the remaining target plus that reserve.
- Stop other large disk-intensive tasks during a large generation run where possible.
- Back up the four databases before large runs.
- The generator records `RUNNING`, `COMPLETED` or `FAILED` in `dbo.generator_runs` in the OMS database.
- The four databases cannot be committed or rolled back as one distributed transaction by this generator. If a run fails, some earlier domain batches may already have committed.
- The code deliberately refuses to start another run when the latest run is `RUNNING` or `FAILED`. Inspect the run and the affected table counts, repair/restore consistently, and only then proceed. Do not delete the failed run record just to bypass the guard.
- If the current combined database allocation is already greater than the target, the initial run reports that the target has already been reached and creates no new records.

---

## 11. Validate the generated business data

Run the business validation script from the `data-generation` folder after a completed generation run:

```powershell
python validate_business_data.py
```

The script checks examples such as:

- OMS order header total versus the sum of its order items.
- Prepaid orders without a payment transaction.
- Successful gateway payment while OMS is not marked `PAID`.
- Successful transactions with a missing UTR.
- Multiple successful payment transactions for the same order.
- Refund totals greater than the order total and duplicate refund cases.
- Payment-side versus logistics-side COD expected amounts.
- COD remittance greater than the collected amount.
- Cancelled orders with forward shipments.
- Negative inventory quantities.
- Seller settlement arithmetic and payouts above the settlement payable amount.

Some checks can return non-zero values by design because exception scenarios are injected. Review the returned records and compare them with the configured scenario rates. A non-zero count is not automatically a generator failure; it must be classified as an expected test exception or an unexpected integrity defect.

### Inspect generator run history and table counts in SSMS

```sql
USE ecommerce_oms_db;

SELECT TOP (20)
    run_id, run_mode, status, requested_target_gb, new_orders_requested,
    first_order_id, last_order_id, started_at, completed_at, error_message
FROM dbo.generator_runs
ORDER BY started_at DESC;

SELECT TOP (100) *
FROM dbo.generator_table_audit
ORDER BY audit_id DESC;

SELECT COUNT_BIG(*) AS order_count,
       MIN(order_id) AS first_order_id,
       MAX(order_id) AS last_order_id
FROM dbo.orders;
```

### Inspect related records across the four databases

```sql
-- One order with its items (OMS)
SELECT o.order_id, o.order_status, o.payment_mode, o.payment_status,
       o.total_amount, oi.order_item_id, oi.product_id, oi.seller_id,
       oi.quantity, oi.line_total
FROM ecommerce_oms_db.dbo.orders AS o
JOIN ecommerce_oms_db.dbo.order_items AS oi ON oi.order_id = o.order_id
WHERE o.order_id = (SELECT MAX(order_id) FROM ecommerce_oms_db.dbo.orders);

-- Payment transactions and UTR (Payment)
SELECT TOP (50) payment_id, order_id, gateway_name,
       gateway_transaction_id, utr_no, transaction_status, transaction_amount
FROM ecommerce_payment_db.dbo.payment_transactions
ORDER BY payment_id DESC;

-- Warehouse shipment (Warehouse)
SELECT TOP (50) order_id, warehouse_order_id, shipment_id, shipment_status
FROM ecommerce_warehouse_db.dbo.shipments
ORDER BY shipment_id DESC;

-- Delivery / COD / remittance (Logistics)
SELECT TOP (50) order_id, logistics_shipment_id, partner_id, shipment_status
FROM ecommerce_logistics_db.dbo.logistics_shipments
ORDER BY logistics_shipment_id DESC;
```

If your local schema uses different column names for a particular query, use the corresponding `schemas/*.sql` file as the source of truth before running the example.

---

## 12. Parquet batch lifecycle

The generators write temporary Parquet batches and use `loaders/bulk_loader.py` to insert them into SQL Server with `pyodbc` `fast_executemany`. A Parquet file is deleted only after the corresponding SQL insert transaction commits successfully. If the load fails, the transaction is rolled back where possible and the Parquet batch is retained for investigation. On Windows, deletion is retried after handles are closed; a file that remains locked is retained with a warning.

See [PARQUET_LIFECYCLE.md](PARQUET_LIFECYCLE.md) for the existing lifecycle notes. Do not manually delete temporary batches while a generation/load process is running.

---

## 13. How this data supports the downstream project

| Downstream layer | How the 40 source tables are used |
|---|---|
| Airflow extraction | Extract each of the four source databases incrementally. Preserve source database/table metadata, extraction time and watermark information. |
| GCS Bronze | Store raw source extracts as the recoverable ingestion layer. Validate row counts and file arrival before transformation. |
| Dataproc / PySpark Silver | Standardize schemas, timestamps and numeric types; deduplicate by business keys; handle nulls; apply data-quality flags; preserve intentional exception records for reconciliation use cases. |
| BigQuery Gold | Build dimensions for marketplace, seller, customer, product, category, payment method, warehouse and logistics partner; build facts for orders, order items, payments, refunds, COD, inventory, shipments and seller settlements. |
| Metabase | Create business dashboards for executive overview, marketplace/order performance, payment reconciliation, refunds/returns, seller settlements, warehouse/inventory and logistics/delivery. |

The generator creates source/operational data. It does not itself create the final BigQuery Gold models or Metabase dashboards. Those belong to the downstream pipeline and analytics folders in the repository.

---

## 14. Development and production-readiness notes

This generator is suitable for controlled local development, learning, demos and pipeline testing after it has been validated in the target environment. Do not describe it as production-certified merely because Python syntax checks pass.

Before using it for a production-like workload:

- Test on a disposable SQL Server instance first and retain restorable backups.
- Verify the exact SQL Server edition, ODBC driver, Python and package versions.
- Use a dedicated least-privilege SQL login or managed identity where supported; do not use personal administrator credentials.
- Store secrets outside source control and apply a secret rotation process.
- Confirm database file growth, transaction log growth, disk capacity, backup space and the 18 GB safety reserve.
- Test a small run, an incremental run, a deliberately failed run and a recovery/restore procedure.
- Validate cross-database joins, expected exception counts and table row counts.
- Add monitoring/alerting and an operational runbook before unattended execution.
- Treat synthetic exception rates as test configuration, not business truth.

**Execution status:** the documentation describes the intended code path and commands. Actual execution against your SQL Server, Airflow, GCP, Dataproc and BigQuery environments must be tested separately. The generator has not been proven production-ready by documentation or static checks alone.

---

## 15. Quick start checklist

- [ ] Open this `data-generation` folder in PowerShell.
- [ ] Install Python and `requirements.txt` in a virtual environment.
- [ ] Confirm SQL Server service, ODBC driver, authentication and TCP connectivity.
- [ ] Set the correct SQL Server host and authentication in `config/config.py`.
- [ ] Back up or use disposable copies of the four databases.
- [ ] Run the 1 GB initial pilot with `--create-schemas`.
- [ ] Confirm the run is `COMPLETED` and inspect table audit counts.
- [ ] Run `python validate_business_data.py` and classify expected exceptions.
- [ ] Increase the total target to 5 GB only after the pilot is healthy.
- [ ] Use `--incremental-orders` for subsequent business-day/order batches.
- [ ] Keep the Parquet lifecycle and disk safety reserve in mind.

For problems, check the latest `generator_runs` row, the console error, SQL Server service/listener, available disk space and retained Parquet batches before retrying.
