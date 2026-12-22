# E-commerce Data Engineering — Silver Layer

> **Project scope:** Bronze-to-Silver processing for 40 e-commerce business tables using PySpark and Delta Lake on Google Cloud Dataproc.  
> **Initial validation volume:** Approximately **10 GB** of Bronze Parquet data. This is the first test workload, not the final target volume.

## 1. Silver layer objective

The Silver layer converts the raw, source-aligned Parquet data in Google Cloud Storage (GCS) Bronze into cleaned, validated, deduplicated and incrementally maintained Delta tables.

The Silver layer is designed to:

- Standardise text and selected data types without discarding legitimate source information.
- Apply table-specific business rules and create derived validation/reconciliation columns.
- Detect duplicate records using each table's primary key and available timestamp.
- Separate records with missing primary keys into quarantine locations.
- Use Delta Lake `MERGE` for inserts and updates.
- Maintain per-table processing watermarks and audit statistics.
- Preserve source columns and legitimate NULL values unless a documented business rule says otherwise.

## 2. Architecture covered by this document

```text
SQL Server / Synthetic E-commerce Data Generator
                    |
                    v
              Apache Airflow
          (orchestrates ingestion)
                    |
                    v
             GCS — Bronze
        Raw Parquet files by table
                    |
                    v
          Google Cloud Dataproc
             PySpark notebooks
                    |
                    v
            GCS — Silver
         Delta tables by table
           |       |       |
           v       v       v
        Control  Quarantine  Audit/
        metadata  records   watermarks
```

**Scope boundary:** This document covers the pipeline through the Silver layer. BigQuery Gold dimensional modelling, fact/dimension tables and Metabase dashboards are future stages and are not claimed as implemented here.

## 3. Repository notebook inventory

Four notebooks contain independent, explicit PySpark processing cells for the 40 business tables.

| Notebook | Domain | Tables |
|---|---|---:|
| `OMS_DB_Bronze_to_Silver.ipynb` | Order Management System | 11 |
| `PAYMENT_DB_Bronze_to_Silver.ipynb` | Payments and settlements | 14 |
| `WAREHOUSE_DB_Bronze_to_Silver.ipynb` | Warehouse and fulfilment | 7 |
| `LOGISTICS_DB_Bronze_to_Silver.ipynb` | Delivery and reverse logistics | 8 |
| **Total** | **4 domains** | **40** |

The notebooks use separate table-specific code cells rather than a generic function that receives a table name. This makes each table's source, key, watermark, validation and business transformation visible for review.

## 4. GCS folder layout

The notebooks are configured for the following layout. Confirm the actual Bronze folder names in your bucket and update the `bronze_path` in a table cell if your layout differs.

```text
gs://ecommerce-data/
├── bronze/
│   ├── oms_db/<table>/
│   ├── payment_db/<table>/
│   ├── warehouse_db/<table>/
│   └── logistics_db/<table>/
└── silver/
    ├── oms_db/<table>/
    ├── payment_db/<table>/
    ├── warehouse_db/<table>/
    ├── logistics_db/<table>/
    ├── _control/
    │   └── silver_metadata_watermark/
    └── _quarantine/
        ├── oms_db/<table>/
        ├── payment_db/<table>/
        ├── warehouse_db/<table>/
        └── logistics_db/<table>/
```

Dataproc's Cloud Storage connector reads and writes `gs://` URIs directly. A FUSE mount is not required for these notebooks.

## 5. Table-by-table business logic

### 5.1 OMS database — 11 tables

| Table | Business logic / Silver transformations |
|---|---|
| `marketplaces` | Trims configured text fields and converts empty strings to NULL; preserves marketplace attributes. |
| `sellers` | Trims text, standardises seller status, validates email format, and lowercases valid email addresses. |
| `customers` | Standardises customer text/status, lowercases email addresses and removes unwanted characters from phone numbers. |
| `customer_addresses` | Standardises city/state text and removes non-numeric characters from postal codes. |
| `categories` | Standardises category names using proper case and cleans configured text fields. |
| `products` | Standardises product brand names and trims product descriptions. |
| `seller_listings` | Standardises listing status, validates positive selling/cost prices, rounds monetary values and derives `price_above_cost`. |
| `orders` | Standardises order/payment fields, validates non-negative amounts, derives a date-only delivery field and calculates the seven-day replacement expiry from actual delivery where available. |
| `order_items` | Validates positive quantities, rounds monetary fields and derives `calculated_line_total` from quantity × unit price. |
| `order_status_history` | Standardises new order statuses and trims remarks. |
| `replacement_return_requests` | Standardises request type/status and cleans return/replacement reason text. |

### 5.2 Payment database — 14 tables

| Table | Business logic / Silver transformations |
|---|---|
| `payment_methods` | Standardises payment method type and provider text. |
| `payment_transactions` | Standardises gateway, transaction status and payment mode; validates non-negative amount and rounds monetary values. |
| `payment_attempts` | Standardises attempt status, validates positive attempt numbers and rounds attempt amounts. |
| `cod_collection_records` | Standardises collection status, rounds expected/collected amounts and derives collection difference. |
| `fund_accounts` | Standardises account name, bank name and account type. |
| `fund_account_transactions` | Standardises transaction type and credit/debit indicator; retains amount only for recognised credit/debit indicators. |
| `rcn_records` | Standardises RCN source/status, rounds expected and RCN amounts and derives RCN variance. |
| `bank_statement_headers` | Validates statement start/end date order and derives `statement_date_range_valid`. |
| `bank_statement_lines` | Rounds credit/debit values and derives `entry_type` (credit, debit, both sides, or zero/missing). |
| `refunds` | Standardises refund status, cleans refund reason and rounds refund amount. |
| `commission_rules` | Rounds commission rates and validates effective date range. |
| `seller_settlement_batches` | Standardises settlement status, rounds financial components, calculates expected net payable and derives net payable variance. |
| `seller_settlement_lines` | Standardises line status, rounds sales/deduction amounts and calculates expected seller payable at line level. |
| `seller_payout_transactions` | Standardises payout status and rounds payout amounts. |

### 5.3 Warehouse database — 7 tables

| Table | Business logic / Silver transformations |
|---|---|
| `warehouses` | Standardises city/state, warehouse type and status. |
| `inventory` | Validates available, reserved and damaged quantities as non-negative and derives `total_recorded_quantity`. |
| `inventory_movements` | Standardises movement type, converts movement quantity to an absolute value and trims reference numbers. |
| `warehouse_orders` | Standardises fulfilment status and derives a completion-date sequence validation flag. |
| `picking_packing` | Standardises packing status, validates picked/packed quantities and derives `packed_not_over_picked`. |
| `shipments` | Standardises shipment status, rounds shipping cost and validates expected/actual delivery dates against dispatch date. |
| `shipment_tracking_events` | Standardises event status/location and trims event descriptions. |

### 5.4 Logistics database — 8 tables

| Table | Business logic / Silver transformations |
|---|---|
| `logistics_partners` | Standardises partner name, partner type and partner status. |
| `partner_service_areas` | Standardises city/state and removes non-numeric characters from postal codes. |
| `logistics_shipments` | Standardises shipment status and trims tracking numbers. |
| `delivery_attempts` | Standardises attempt status and recipient relation; the current failure-reason expression preserves the source value. |
| `cod_collections` | Standardises collection status, rounds expected/collected values and derives collection difference. |
| `cod_remittances` | Standardises remittance status, trims bank reference and rounds remitted amount. |
| `reverse_logistics` | Standardises return type and pickup status and derives a pickup/receipt date-sequence validation flag. |
| `logistics_invoices` | Standardises invoice status, rounds freight/COD fees and derives total invoice amount. |

## 6. Common Bronze-to-Silver processing sequence

Each table has its own explicit processing cell. The general execution sequence is:

1. **Configuration:** Set the Bronze path, Silver path, primary key, watermark column and table-specific settings.
2. **Watermark initialisation:** Read the shared control Delta table and retrieve the last successful watermark for the table. Initialise metadata when required.
3. **Bronze read:** Load the table's Parquet files from GCS.
4. **Profile and validate:** Inspect schema, record counts, NULLs and selected data-quality conditions.
5. **Table-specific transformations:** Clean text, standardise values and calculate business-derived columns.
6. **Deduplication:** Deduplicate by primary key, using the available timestamp to prefer the latest record where supported.
7. **Primary-key quarantine:** Route records with missing primary keys to the table-specific quarantine Delta path.
8. **Silver write:** Create the Delta table on initial load; use Delta Lake `MERGE` for subsequent upserts.
9. **Watermark and audit update:** Update the shared metadata only after the Silver write succeeds.

## 7. Watermark and incremental processing

The control table is stored at:

```text
gs://ecommerce-data/silver/_control/silver_metadata_watermark/
```

It tracks per-table processing information, including:

- Table name
- Watermark column
- Last successful timestamp
- Last processing timestamp
- Rows read
- Rows written
- Rows rejected
- Load/run identifier

For tables with a usable timestamp, the notebook filters records against the last successful watermark. Reference tables without a reliable timestamp use full-snapshot processing followed by Delta merge.

**Late-arriving data consideration:** A strict event-time watermark can miss records arriving after the run with an event timestamp older than the saved watermark. For production use, consider a bounded lookback window or a reliable source update/CDC timestamp, and test how updates and late arrivals are represented by the source.

## 8. NULL handling and data-quality policy

The Silver notebooks do not drop columns simply because they contain NULL values.

Examples of legitimate NULLs in this business domain include:

- UTR for transactions where a UTR is not applicable or not yet available.
- Actual delivery date for orders that have not been delivered.
- COD collection timestamp before collection occurs.
- Pickup/receipt dates before a reverse-logistics event occurs.
- Optional remarks, reasons or reference values.

The notebooks preserve these values. Empty strings in configured text columns are converted to NULL. Data-quality checks and derived flags are used where implemented; a NULL is not automatically treated as a bad record.

For the initial 10 GB run, use the notebook profiling outputs to record actual NULL counts and data-quality observations. Do not document estimated NULL percentages as measured results.

## 9. Dataproc execution setup

Recommended initial test setup for approximately 10 GB of Bronze data:

| Setting | Initial recommendation |
|---|---|
| Region | `asia-south1` (Mumbai), if this matches the bucket/project location |
| Cluster type | Standard Dataproc cluster |
| Master | 1 × `e2-standard-2` |
| Workers | 2 × `e2-standard-2` |
| Worker count | 2 |
| Boot disk | Start with 50–100 GB per node, subject to image and workload needs |
| Optional component | JupyterLab |
| Delta Lake | Use a Dataproc image/session with a Delta version compatible with the Spark version |
| Storage | GCS connector and `gs://` paths |
| Service account | Read Bronze; write Silver, control and quarantine paths |

This is a starting configuration, not a performance guarantee. Increase resources if the workload has large joins, wide shuffles, skew, spill or out-of-memory errors. Confirm current Dataproc image/component availability and project quota before cluster creation.

### Notebook execution

1. Create the Dataproc cluster with JupyterLab enabled and Delta support configured compatibly.
2. Open the cluster's **Web Interfaces → JupyterLab** link through Component Gateway.
3. Upload the four `.ipynb` files from this repository.
4. Select the cluster's PySpark kernel.
5. Confirm the notebook paths match the actual GCS folder layout.
6. Run the configuration cell and then the table cells.
7. Run notebooks sequentially for the first test: OMS, Payment, Warehouse, Logistics.
8. Inspect Spark job results, Silver Delta paths, quarantine paths and the shared watermark table.

Do not assume that a notebook upload alone attaches it to a cluster. It must be opened in the cluster-provided Jupyter environment and executed with the appropriate PySpark kernel.

## 10. Initial 10 GB validation plan

Treat the first run as an integration and data-quality test.

### Before execution

- Confirm Bronze contains the expected four database folders and 40 table folders.
- Confirm the approximate total Bronze size is 10 GB.
- Confirm the Dataproc service account has the required GCS permissions.
- Confirm Delta Lake is available in the Spark session.
- Confirm the four notebook Bronze/Silver paths and metadata path.

### During execution

- Run one notebook at a time.
- Watch Spark stages and executor failures.
- Record source row counts, incremental row counts, output row counts and quarantined rows.
- Check for missing columns, type mismatches and invalid business assumptions.
- Capture errors with the notebook name and table cell.

### After execution

- Confirm expected Silver Delta folders exist for all processed tables.
- Compare source and Silver counts, accounting for deduplication and quarantined records.
- Inspect derived columns and selected sample records.
- Verify watermark updates occurred only after successful Silver writes.
- Re-run a controlled small batch to verify Delta merge/upsert behaviour.
- Stop or delete the Dataproc cluster when the test is complete to avoid idle VM charges; GCS data remains in the bucket.

## 11. Known limitations and items to validate

- The notebooks have been syntax/structure checked locally, but have not been executed on the user's Dataproc cluster, GCS bucket or Delta runtime. Successful cloud execution is not yet established.
- Actual NULL distributions must be measured from the 10 GB Bronze data during execution.
- Confirm that every configured source path, primary key and watermark column matches the actual generated Parquet schema.
- Validate settlement, commission, refund and COD formulas with the project's intended accounting sign conventions before using them as financial truth.
- In `payment_transactions`, the current UTR expression preserves the existing UTR value; it does not independently validate UTR presence for successful payments.
- In `delivery_attempts`, the current failure-reason expression preserves the source value.
- The current metadata row counts and repeated Spark actions may add runtime overhead; optimise after the first successful baseline run.
- A timestamp watermark alone does not guarantee capture of late-arriving records.

## 12. Completion criteria for the Silver milestone

The Silver milestone can be marked complete after:

- All 40 table notebooks execute successfully on Dataproc.
- Silver Delta tables are created at the intended GCS paths.
- Primary-key quarantine behaviour is verified.
- Deduplication and Delta merge behaviour are verified with a repeat run.
- Watermark/audit metadata is updated correctly.
- Data-quality and financial derivations are reviewed against expected business rules.
- The 10 GB run's timings, counts and issues are recorded.

Until those checks pass, describe the notebooks as **implemented and ready for Dataproc validation**, not as a fully tested production pipeline.

---

## Repository files

```text
.
├── OMS_DB_Bronze_to_Silver.ipynb
├── PAYMENT_DB_Bronze_to_Silver.ipynb
├── WAREHOUSE_DB_Bronze_to_Silver.ipynb
├── LOGISTICS_DB_Bronze_to_Silver.ipynb
├── README.md
└── SILVER_LAYER_DOCUMENTATION.md
```
