# BigQuery Data Warehouse --- E-commerce Project

> **Status:** Design and implementation guide. Source inventory is
> transcribed from the project handover document. The dimensional model
> and SQL are proposed starter designs; validate against actual
> Bronze/Silver schemas and data before production execution.

## 1. Purpose and agreed sequence

This document covers BigQuery datasets, BigLake Delta access, migration
into native BigQuery tables, validation, and a proposed dimensional
model.

Agreed implementation order: 1. Validate Bronze and Silver schemas and
transformations. 2. Migrate all four databases into BigQuery native
tables. 3. Reconcile counts, keys, nulls, amounts and cross-database
relationships. 4. Finalize fact and dimension grains. 5. Implement
dimensions, facts and selected SCD Type 2 histories. 6. Build Metabase
dashboards.

The fact/dimension SQL below is documentation and a design baseline. Do
not execute it until migration and validation are complete.

## 2. Project configuration

  Setting                           Value
  --------------------------------- -----------------------------------------------
  GCP project ID                    `project-d4c8338f-55fd-48a5-813`
  Project number                    `285762981850`
  Region                            `asia-south1`
  GCS bucket                        `ecommerce-data-lake-shaik-2026`
  Bronze                            `gs://ecommerce-data-lake-shaik-2026/bronze/`
  Silver                            `gs://ecommerce-data-lake-shaik-2026/silver/`
  Gold                              `gs://ecommerce-data-lake-shaik-2026/gold/`
  External dataset                  `ecommerce_external`
  Native DW dataset                 `ecommerce_dw`
  BigLake connection ID (planned)   `ecommerce_gcs_connection`

Keep GCS, BigQuery datasets and the BigLake connection in compatible
locations; the agreed region is `asia-south1`. Dataset location cannot
be changed after creation.

## 3. Architecture and dataset responsibilities

``` text
SQL Server: OMS / Payment / Warehouse / Logistics
                    |
                  Airflow
                    |
                GCS Bronze
                    |
            PySpark / Delta Lake
                    |
                GCS Silver
                    |
        BigLake Delta external tables
              ecommerce_external
                    |
          initial load / incremental MERGE
                    |
          native BigQuery source tables
                 ecommerce_dw
                    |
       after full migration + validation
                    |
       dimensional facts + dimensions
          (Gold logical presentation)
                    |
                 Metabase
```

### `ecommerce_external`

-   BigLake external table definitions over Silver Delta directories.
-   References GCS data; it does not make a native BigQuery copy.
-   Use Delta Lake external table support, not ordinary Parquet external
    tables over Delta directories.

### `ecommerce_dw`

-   Native BigQuery tables copied from Silver through BigLake.
-   Initially retain source-aligned table names for reconciliation.
-   Store per-table migration watermarks/control metadata.
-   Later host curated dimensions and facts using `dim_` and `fact_`
    prefixes. The currently agreed physical setup has only two datasets;
    do not create extra datasets without revisiting that decision.

## 4. Enable APIs

Cloud Shell:

``` bash
gcloud config set project project-d4c8338f-55fd-48a5-813

gcloud services enable \
  bigquery.googleapis.com \
  bigqueryconnection.googleapis.com \
  bigquerystorage.googleapis.com
```

The BigQuery Connection API supports the Cloud resource connection used
by BigLake.

## 5. Create the two datasets

Cloud Shell:

``` bash
bq --location=asia-south1 mk --dataset \
  project-d4c8338f-55fd-48a5-813:ecommerce_external

bq --location=asia-south1 mk --dataset \
  project-d4c8338f-55fd-48a5-813:ecommerce_dw
```

Console: BigQuery Studio → project → Create dataset → set the dataset ID
and location `asia-south1`.

## 6. Create BigLake Cloud resource connection and grant GCS access

In BigQuery Studio → Explorer → Connections → Create connection: - Type:
Cloud resource - Connection ID: `ecommerce_gcs_connection` - Location:
`asia-south1`

Open connection details and copy the generated connection service
account email. This identity is distinct from both the Dataproc VM
service account and the Metabase service account.

Grant the connection service account the GCS access required by Google's
current BigLake Delta Lake documentation on bucket
`ecommerce-data-lake-shaik-2026`. Do not guess the generated email. Keep
this permission separate from Metabase IAM permissions.

## 7. Create a BigLake Delta external table

Example for Logistics `cod_collections`:

``` sql
CREATE EXTERNAL TABLE IF NOT EXISTS
  `project-d4c8338f-55fd-48a5-813.ecommerce_external.cod_collections`
WITH CONNECTION
  `project-d4c8338f-55fd-48a5-813.asia-south1.ecommerce_gcs_connection`
OPTIONS (
  format = 'DELTA_LAKE',
  uris = [
    'gs://ecommerce-data-lake-shaik-2026/silver/logistics_db/cod_collections'
  ]
);
```

Create only after confirming the directory exists and contains a valid
Delta `_delta_log`.

First Logistics test directories: - `logistics_db/cod_collections` -
`logistics_db/delivery_attempts` - `logistics_db/log` -
`logistics_db/logistics_partners` - `logistics_db/logistics_shipments` -
`logistics_db/partner_service_areas`

Consider naming the BigQuery external object for `log` as
`logistics_event_log` to avoid an overly generic table name. Document
the source-to-target mapping if renamed.

## 8. Initial load into native DW

``` sql
CREATE TABLE IF NOT EXISTS
  `project-d4c8338f-55fd-48a5-813.ecommerce_dw.cod_collections`
AS
SELECT *
FROM
  `project-d4c8338f-55fd-48a5-813.ecommerce_external.cod_collections`;
```

Repeat for the remaining tables. `CREATE TABLE IF NOT EXISTS` does not
refresh an existing target. Use `CREATE OR REPLACE TABLE` only for an
intentional, reviewed full reload.

## 9. Migration validation

Row-count comparison:

``` sql
SELECT
  'cod_collections' AS table_name,
  (SELECT COUNT(*) FROM
    `project-d4c8338f-55fd-48a5-813.ecommerce_external.cod_collections`) AS external_rows,
  (SELECT COUNT(*) FROM
    `project-d4c8338f-55fd-48a5-813.ecommerce_dw.cod_collections`) AS dw_rows;
```

Primary-key uniqueness:

``` sql
SELECT collection_id, COUNT(*) AS occurrences
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_dw.cod_collections`
GROUP BY collection_id
HAVING COUNT(*) > 1;
```

Null primary keys:

``` sql
SELECT COUNTIF(collection_id IS NULL) AS null_primary_keys
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_dw.cod_collections`;
```

Validation checklist: - \[ \] All expected Silver directories exist and
contain valid Delta logs. - \[ \] External schemas match Silver
schemas. - \[ \] Native DW schemas and types are correct. - \[ \] Row
counts reconcile. - \[ \] Primary/business keys are unique where
expected. - \[ \] Required keys have no unexpected nulls. - \[ \] Amount
and quantity control totals reconcile. - \[ \] Cross-database key
coverage is measured. - \[ \] Re-running a load does not duplicate
records. - \[ \] Late-arriving updates and delete handling are tested.

## 10. Incremental loading design

The source schema package documents `created_at` and `updated_at`
additions where absent, retention of existing `created_at`, defaults,
and generated `updated_at` triggers for primary-key tables. Verify those
changes in SQL Server and Bronze/Silver before treating `updated_at` as
a universal watermark.

Recommended per-table design: 1. Persist a committed watermark per
source table. 2. Use the validated table-specific change timestamp. 3.
Read with an overlap window to protect against late commits and
timestamp precision. 4. Deduplicate incoming changes by the source
primary key and latest change timestamp. 5. `MERGE` into the native DW
table. 6. Commit the watermark only after load, merge and validation
succeed. 7. Make retries idempotent. 8. Define hard-delete capture
explicitly; `updated_at` alone does not detect hard deletes.

Control table:

``` sql
CREATE TABLE IF NOT EXISTS
  `project-d4c8338f-55fd-48a5-813.ecommerce_dw.etl_watermarks`
(
  source_database STRING NOT NULL,
  source_schema STRING NOT NULL,
  source_table STRING NOT NULL,
  committed_watermark TIMESTAMP,
  last_successful_run_id STRING,
  last_successful_at TIMESTAMP,
  updated_at TIMESTAMP
);
```

Do not use one generic MERGE for all 40 tables without a verified
primary key and watermark mapping for every table.

## 11. Source inventory --- 40 business tables + 3 OMS generator-control tables

The handover schema inventory records 40 business tables and three
generator-control tables. The SQL schema scripts add
`created_at DATETIME2(3)` and `updated_at DATETIME2(3)` where missing,
retain existing `created_at`, add defaults where applicable, and
generate update triggers for primary-key tables. Verify actual source
and Silver schemas. The summary below is not a substitute for the
original DDL.

### 11.1 OMS --- `ecommerce_oms_db` (11 business + 3 control)

  -----------------------------------------------------------------------------------------
  Table                           Primary key                  Main columns / relationships
  ------------------------------- ---------------------------- ----------------------------
  `marketplaces`                  `marketplace_id INT`         `marketplace_name`,
                                                               `country`

  `sellers`                       `seller_id BIGINT`           `seller_name`,
                                                               `business_email`,
                                                               `gst_number`,
                                                               `seller_status`,
                                                               `registration_date`

  `customers`                     `customer_id BIGINT`         `first_name`, `last_name`,
                                                               `email`, `phone`,
                                                               `registration_date`,
                                                               `customer_status`,
                                                               `data_quality_flag`

  `customer_addresses`            `address_id BIGINT`          `customer_id`, address
                                                               fields, `is_default`,
                                                               `created_at`; FK to
                                                               customers

  `categories`                    `category_id INT`            `category_name`, nullable
                                                               `parent_category_id`

  `products`                      `product_id BIGINT`          `category_id`,
                                                               `product_name`, `brand`,
                                                               `product_description`; FK to
                                                               categories

  `seller_listings`               `listing_id BIGINT`          `seller_id`, `product_id`,
                                                               `marketplace_id`,
                                                               selling/cost prices,
                                                               `listing_status`,
                                                               `created_at`; FKs to
                                                               seller/product/marketplace

  `orders`                        `order_id BIGINT`            `customer_id`,
                                                               `marketplace_id`, nullable
                                                               `address_id`, `order_date`,
                                                               status/payment fields,
                                                               `total_amount`, nullable
                                                               delivery/replacement dates,
                                                               `created_at`,
                                                               `data_quality_flag`

  `order_items`                   `order_item_id BIGINT`       `order_id`, `listing_id`,
                                                               `seller_id`, `product_id`,
                                                               `quantity`, price/cost
                                                               totals, `created_at`; FKs to
                                                               orders/listings

  `order_status_history`          `history_id BIGINT`          `order_id`, `new_status`,
                                                               `changed_at`, `remarks`; FK
                                                               to orders

  `replacement_return_requests`   `request_id BIGINT`          `order_id`, `order_item_id`,
                                                               request
                                                               type/reason/status/time; FKs
                                                               to orders/order items

  `generator_runs`                `run_id UNIQUEIDENTIFIER`    Generator run control
                                                               fields; not a business fact

  `generator_table_audit`         `audit_id BIGINT IDENTITY`   Per-table row-count audit;
                                                               not a business fact

  `generator_id_counters`         `entity_name VARCHAR(80)`    `last_id`, `updated_at`; ID
                                                               allocation control
  -----------------------------------------------------------------------------------------

### 11.2 Payment --- `ecommerce_payment_db` (14)

  -------------------------------------------------------------------------------------------------------
  Table                          Primary key                    Main columns / relationships
  ------------------------------ ------------------------------ -----------------------------------------
  `payment_methods`              `payment_method_id INT`        `method_type`, `provider`, `is_active`

  `payment_transactions`         `payment_id BIGINT`            `order_id`, `customer_id`, gateway
                                                                identifiers, nullable `utr_no`,
                                                                amount/status/mode/date,
                                                                `data_quality_flag`

  `payment_attempts`             `attempt_id BIGINT`            nullable `payment_id`, `order_id`,
                                                                attempt number, gateway,
                                                                amount/status/time

  `cod_collection_records`       `cod_id BIGINT`                `order_id`, nullable `shipment_id`,
                                                                expected/collected amounts, status/time

  `fund_accounts`                `fund_account_id INT`          account name/type, bank name, masked
                                                                account

  `fund_account_transactions`    `fund_transaction_id BIGINT`   `fund_account_id`, nullable `order_id`,
                                                                type, amount, credit/debit, date,
                                                                reference; FK to fund accounts

  `rcn_records`                  `rcn_id BIGINT`                RCN reference, `order_id`, nullable
                                                                `payment_id`, source, expected/RCN
                                                                amounts, status, `created_at`

  `bank_statement_headers`       `statement_id BIGINT`          `fund_account_id`, file name, statement
                                                                date range, received time; FK to fund
                                                                accounts

  `bank_statement_lines`         `statement_line_id BIGINT`     `statement_id`, bank/transaction
                                                                references, credit/debit, date,
                                                                description; FK to headers

  `refunds`                      `refund_id BIGINT`             nullable `payment_id`, `order_id`,
                                                                amount, reason, status, initiation time

  `commission_rules`             `rule_id INT`                  marketplace/category, rate, effective
                                                                date range

  `seller_settlement_batches`    `settlement_id BIGINT`         seller/marketplace, settlement period,
                                                                gross/commission/fee/tax/refund/net
                                                                amounts, status, created time

  `seller_settlement_lines`      `settlement_line_id BIGINT`    settlement/seller/marketplace/order,
                                                                nullable order item,
                                                                sales/commission/fee/tax/refund/payable
                                                                measures, status; FK to batch

  `seller_payout_transactions`   `payout_id BIGINT`             settlement/seller, payout
                                                                reference/amount/status/date; FK to batch
  -------------------------------------------------------------------------------------------------------

### 11.3 Warehouse --- `ecommerce_warehouse_db` (7)

  ----------------------------------------------------------------------------------------------------------
  Table                        Primary key                   Main columns / relationships
  ---------------------------- ----------------------------- -----------------------------------------------
  `warehouses`                 `warehouse_id INT`            `warehouse_name`, city/state, type/status

  `inventory`                  `inventory_id BIGINT`         `warehouse_id`, `product_id`,
                                                             available/reserved/damaged quantities,
                                                             `last_updated`

  `inventory_movements`        `movement_id BIGINT`          warehouse/product, nullable order, movement
                                                             type, quantity, reference, timestamp, event
                                                             payload

  `warehouse_orders`           `warehouse_order_id BIGINT`   `order_id`, warehouse, fulfillment status,
                                                             assigned/completed timestamps

  `picking_packing`            `operation_id BIGINT`         warehouse order, nullable order item, product,
                                                             picked/packed quantities, picker,
                                                             status/time/payload

  `shipments`                  `shipment_id BIGINT`          order/warehouse order, courier, tracking
                                                             number, status, dispatch/expected/actual
                                                             delivery dates, shipping cost

  `shipment_tracking_events`   `tracking_event_id BIGINT`    shipment, tracking number,
                                                             location/status/description/timestamp/payload
  ----------------------------------------------------------------------------------------------------------

### 11.4 Logistics --- `ecommerce_logistics_db` (8)

  -------------------------------------------------------------------------------------
  Table                     Primary key                      Main columns /
                                                             relationships
  ------------------------- -------------------------------- --------------------------
  `logistics_partners`      `partner_id INT`                 partner name/type/status

  `partner_service_areas`   `service_area_id BIGINT`         `partner_id`,
                                                             city/state/postal code

  `logistics_shipments`     `logistics_shipment_id BIGINT`   `shipment_id`,
                                                             `partner_id`, tracking
                                                             number, status,
                                                             `booked_at`

  `delivery_attempts`       `attempt_id BIGINT`              `logistics_shipment_id`,
                                                             status/date, failure
                                                             reason, recipient relation

  `cod_collections`         `collection_id BIGINT`           logistics shipment/order,
                                                             expected/collected
                                                             amounts, status/time,
                                                             `data_quality_flag`

  `cod_remittances`         `remittance_id BIGINT`           partner/collection,
                                                             remitted amount/date, bank
                                                             reference, status

  `reverse_logistics`       `reverse_id BIGINT`              order/shipment/partner,
                                                             return type, pickup
                                                             status/date, received date

  `logistics_invoices`      `invoice_id BIGINT`              partner/shipment, freight
                                                             and COD fees, status,
                                                             invoice date
  -------------------------------------------------------------------------------------

## 12. Cross-database logical relationships

These are shared-key logical relationships; not all are enforced SQL
Server foreign keys:

-   OMS `orders.order_id` is the central order identifier used by
    Payment, Warehouse and Logistics.
-   OMS `customers.customer_id`, `sellers.seller_id`,
    `products.product_id`, `seller_listings.listing_id`, and
    `order_items.order_item_id` are reusable business identifiers.
-   Payment uses `order_id`, `payment_id`, `seller_id`,
    `marketplace_id`, and `order_item_id`.
-   Warehouse uses `order_id`, `product_id`, `order_item_id`,
    `warehouse_order_id`, and `shipment_id`.
-   Logistics uses `order_id`, `shipment_id`, `logistics_shipment_id`,
    `partner_id`, and `collection_id`.
-   Warehouse `shipments.shipment_id` logically maps to Logistics
    `logistics_shipments.shipment_id`.
-   Logistics `cod_remittances.collection_id` maps to
    `cod_collections.collection_id`.

Validate uniqueness and referential coverage in Silver before joining. A
matching column name is not proof of an enforced relationship.

## 13. Proposed dimensional model (design baseline)

### Dimensions

  --------------------------------------------------------------------------
  Dimension                 Candidate sources       Notes
  ------------------------- ----------------------- ------------------------
  `dim_date`                Generated calendar      Calendar attributes;
                                                    `date_key` as `YYYYMMDD`

  `dim_customer`            OMS `customers`         Retain `customer_id`;
                                                    SCD Type 2 candidate

  `dim_seller`              OMS `sellers`           Retain `seller_id`; SCD
                                                    Type 2 candidate

  `dim_product`             OMS `products`,         Product/category
                            `categories`            hierarchy; SCD Type 2
                                                    candidate

  `dim_marketplace`         OMS `marketplaces`      Marketplace name/country

  `dim_warehouse`           Warehouse `warehouses`  Location/type/status;
                                                    SCD Type 2 candidate

  `dim_logistics_partner`   Logistics               Partner type/status; SCD
                            `logistics_partners`    Type 2 candidate

  `dim_payment_method`      Payment                 Method/provider/active
                            `payment_methods`       status

  `dim_address`             OMS                     Decide how address
                            `customer_addresses`    history is represented

  `dim_order_status`        Derived controlled      Optional; status may
                            values                  remain a descriptive
                                                    fact attribute
  --------------------------------------------------------------------------

### Facts and declared grain

  --------------------------------------------------------------------------------
  Fact                             Grain (one row per)     Candidate sources
  -------------------------------- ----------------------- -----------------------
  `fact_order_item`                `order_item_id`         OMS orders +
                                                           order_items

  `fact_payment_transaction`       `payment_id`            Payment transactions

  `fact_payment_attempt`           `attempt_id`            Payment attempts

  `fact_refund`                    `refund_id`             Refunds

  `fact_seller_settlement_line`    `settlement_line_id`    Settlement lines +
                                                           batch context

  `fact_seller_payout`             `payout_id`             Seller payout
                                                           transactions

  `fact_bank_statement_line`       `statement_line_id`     Bank statement lines +
                                                           header

  `fact_inventory_movement`        `movement_id`           Inventory movements

  `fact_inventory_snapshot`        product + warehouse +   Inventory; requires
                                   snapshot time           periodic snapshot
                                                           capture

  `fact_fulfillment_order`         `warehouse_order_id`    Warehouse orders

  `fact_picking_packing`           `operation_id`          Picking/packing

  `fact_shipment`                  `shipment_id`           Warehouse shipments

  `fact_shipment_tracking_event`   `tracking_event_id`     Shipment tracking
                                                           events

  `fact_delivery_attempt`          `attempt_id`            Logistics delivery
                                                           attempts

  `fact_cod_collection`            `collection_id`         COD collections

  `fact_cod_remittance`            `remittance_id`         COD remittances

  `fact_reverse_logistics`         `reverse_id`            Reverse logistics

  `fact_logistics_invoice`         `invoice_id`            Logistics invoices

  `fact_order_status_event`        `history_id`            OMS order status
                                                           history

  `fact_return_request`            `request_id`            OMS return/replacement
                                                           requests
  --------------------------------------------------------------------------------

Do not join facts of different grains into one wide table without
proving the relationship cardinality; it can multiply financial
measures.

## 14. BigQuery DDL starter code

The following is illustrative starter DDL for the future dimensional
layer, placed in `ecommerce_dw` to honor the current two-dataset
decision. Validate names, source mappings, nullability, keys, date
semantics and surrogate-key allocation before use.

### 14.1 Date dimension

``` sql
CREATE TABLE IF NOT EXISTS
  `project-d4c8338f-55fd-48a5-813.ecommerce_dw.dim_date`
PARTITION BY date
AS
SELECT
  d AS date,
  CAST(FORMAT_DATE('%Y%m%d', d) AS INT64) AS date_key,
  EXTRACT(YEAR FROM d) AS year,
  EXTRACT(QUARTER FROM d) AS quarter,
  EXTRACT(MONTH FROM d) AS month,
  FORMAT_DATE('%B', d) AS month_name,
  EXTRACT(DAY FROM d) AS day_of_month,
  EXTRACT(DAYOFWEEK FROM d) AS day_of_week,
  FORMAT_DATE('%A', d) AS day_name,
  EXTRACT(ISOWEEK FROM d) AS iso_week,
  EXTRACT(YEAR FROM d) * 100 + EXTRACT(MONTH FROM d) AS year_month
FROM UNNEST(GENERATE_DATE_ARRAY(
  DATE '2020-01-01', DATE '2035-12-31'
)) AS d;
```

### 14.2 Customer dimension (SCD Type 2-ready)

``` sql
CREATE TABLE IF NOT EXISTS
  `project-d4c8338f-55fd-48a5-813.ecommerce_dw.dim_customer`
(
  customer_key INT64 NOT NULL,
  customer_id INT64 NOT NULL, -- source business key
  first_name STRING,
  last_name STRING,
  email STRING,
  phone STRING,
  customer_status STRING,
  data_quality_flag STRING,
  effective_from TIMESTAMP NOT NULL,
  effective_to TIMESTAMP,
  is_current BOOL NOT NULL,
  record_hash STRING,
  source_created_at TIMESTAMP,
  source_updated_at TIMESTAMP,
  dw_created_at TIMESTAMP NOT NULL,
  dw_updated_at TIMESTAMP
)
CLUSTER BY customer_id, is_current;
```

### 14.3 Seller dimension

``` sql
CREATE TABLE IF NOT EXISTS
  `project-d4c8338f-55fd-48a5-813.ecommerce_dw.dim_seller`
(
  seller_key INT64 NOT NULL,
  seller_id INT64 NOT NULL,
  seller_name STRING,
  business_email STRING,
  gst_number STRING,
  seller_status STRING,
  registration_date TIMESTAMP,
  effective_from TIMESTAMP NOT NULL,
  effective_to TIMESTAMP,
  is_current BOOL NOT NULL,
  record_hash STRING,
  dw_created_at TIMESTAMP NOT NULL,
  dw_updated_at TIMESTAMP
)
CLUSTER BY seller_id, is_current;
```

### 14.4 Product dimension

``` sql
CREATE TABLE IF NOT EXISTS
  `project-d4c8338f-55fd-48a5-813.ecommerce_dw.dim_product`
(
  product_key INT64 NOT NULL,
  product_id INT64 NOT NULL,
  product_name STRING,
  brand STRING,
  product_description STRING,
  category_id INT64,
  category_name STRING,
  parent_category_id INT64,
  effective_from TIMESTAMP NOT NULL,
  effective_to TIMESTAMP,
  is_current BOOL NOT NULL,
  record_hash STRING,
  dw_created_at TIMESTAMP NOT NULL,
  dw_updated_at TIMESTAMP
)
CLUSTER BY product_id, is_current;
```

### 14.5 Marketplace, warehouse and logistics partner dimensions

``` sql
CREATE TABLE IF NOT EXISTS
  `project-d4c8338f-55fd-48a5-813.ecommerce_dw.dim_marketplace`
(
  marketplace_key INT64 NOT NULL,
  marketplace_id INT64 NOT NULL,
  marketplace_name STRING,
  country STRING,
  effective_from TIMESTAMP NOT NULL,
  effective_to TIMESTAMP,
  is_current BOOL NOT NULL
)
CLUSTER BY marketplace_id;

CREATE TABLE IF NOT EXISTS
  `project-d4c8338f-55fd-48a5-813.ecommerce_dw.dim_warehouse`
(
  warehouse_key INT64 NOT NULL,
  warehouse_id INT64 NOT NULL,
  warehouse_name STRING,
  city STRING,
  state STRING,
  warehouse_type STRING,
  warehouse_status STRING,
  effective_from TIMESTAMP NOT NULL,
  effective_to TIMESTAMP,
  is_current BOOL NOT NULL
)
CLUSTER BY warehouse_id;

CREATE TABLE IF NOT EXISTS
  `project-d4c8338f-55fd-48a5-813.ecommerce_dw.dim_logistics_partner`
(
  logistics_partner_key INT64 NOT NULL,
  partner_id INT64 NOT NULL,
  partner_name STRING,
  partner_type STRING,
  partner_status STRING,
  effective_from TIMESTAMP NOT NULL,
  effective_to TIMESTAMP,
  is_current BOOL NOT NULL
)
CLUSTER BY partner_id;
```

### 14.6 Order-item fact

``` sql
CREATE TABLE IF NOT EXISTS
  `project-d4c8338f-55fd-48a5-813.ecommerce_dw.fact_order_item`
(
  order_item_id INT64 NOT NULL,
  order_id INT64 NOT NULL,
  customer_key INT64,
  seller_key INT64,
  product_key INT64,
  marketplace_key INT64,
  order_date DATE,
  quantity INT64,
  unit_price NUMERIC,
  line_total NUMERIC,
  seller_cost_total NUMERIC,
  order_status STRING,
  payment_mode STRING,
  payment_status STRING,
  source_created_at TIMESTAMP,
  dw_loaded_at TIMESTAMP NOT NULL
)
PARTITION BY order_date
CLUSTER BY order_id, seller_key, product_key;
```

### 14.7 Payment, refund and COD facts

``` sql
CREATE TABLE IF NOT EXISTS
  `project-d4c8338f-55fd-48a5-813.ecommerce_dw.fact_payment_transaction`
(
  payment_id INT64 NOT NULL,
  order_id INT64,
  customer_id INT64,
  gateway_name STRING,
  gateway_transaction_id STRING,
  utr_no STRING,
  transaction_amount NUMERIC,
  transaction_status STRING,
  payment_mode STRING,
  transaction_date TIMESTAMP,
  source_updated_at TIMESTAMP,
  dw_loaded_at TIMESTAMP NOT NULL
)
PARTITION BY DATE(transaction_date)
CLUSTER BY order_id, customer_id, transaction_status;

CREATE TABLE IF NOT EXISTS
  `project-d4c8338f-55fd-48a5-813.ecommerce_dw.fact_refund`
(
  refund_id INT64 NOT NULL,
  payment_id INT64,
  order_id INT64,
  refund_amount NUMERIC,
  refund_reason STRING,
  refund_status STRING,
  initiated_at TIMESTAMP,
  dw_loaded_at TIMESTAMP NOT NULL
)
PARTITION BY DATE(initiated_at)
CLUSTER BY order_id, payment_id;

CREATE TABLE IF NOT EXISTS
  `project-d4c8338f-55fd-48a5-813.ecommerce_dw.fact_cod_collection`
(
  collection_id INT64 NOT NULL,
  logistics_shipment_id INT64,
  order_id INT64,
  partner_id INT64,
  expected_amount NUMERIC,
  collected_amount NUMERIC,
  collection_status STRING,
  collected_at TIMESTAMP,
  data_quality_flag STRING,
  dw_loaded_at TIMESTAMP NOT NULL
)
PARTITION BY DATE(collected_at)
CLUSTER BY order_id, partner_id;
```

### 14.8 Warehouse and logistics facts

``` sql
CREATE TABLE IF NOT EXISTS
  `project-d4c8338f-55fd-48a5-813.ecommerce_dw.fact_inventory_movement`
(
  movement_id INT64 NOT NULL,
  warehouse_id INT64,
  product_id INT64,
  order_id INT64,
  movement_type STRING,
  quantity INT64,
  reference_number STRING,
  movement_timestamp TIMESTAMP,
  dw_loaded_at TIMESTAMP NOT NULL
)
PARTITION BY DATE(movement_timestamp)
CLUSTER BY warehouse_id, product_id, order_id;

CREATE TABLE IF NOT EXISTS
  `project-d4c8338f-55fd-48a5-813.ecommerce_dw.fact_shipment`
(
  shipment_id INT64 NOT NULL,
  order_id INT64,
  warehouse_order_id INT64,
  courier_partner STRING,
  tracking_number STRING,
  shipment_status STRING,
  dispatch_date TIMESTAMP,
  expected_delivery_date TIMESTAMP,
  actual_delivery_date TIMESTAMP,
  shipping_cost NUMERIC,
  dw_loaded_at TIMESTAMP NOT NULL
)
PARTITION BY DATE(dispatch_date)
CLUSTER BY order_id, shipment_status;

CREATE TABLE IF NOT EXISTS
  `project-d4c8338f-55fd-48a5-813.ecommerce_dw.fact_delivery_attempt`
(
  attempt_id INT64 NOT NULL,
  logistics_shipment_id INT64,
  partner_id INT64,
  attempt_status STRING,
  attempt_date TIMESTAMP,
  failure_reason STRING,
  recipient_relation STRING,
  dw_loaded_at TIMESTAMP NOT NULL
)
PARTITION BY DATE(attempt_date)
CLUSTER BY logistics_shipment_id, partner_id;

CREATE TABLE IF NOT EXISTS
  `project-d4c8338f-55fd-48a5-813.ecommerce_dw.fact_cod_remittance`
(
  remittance_id INT64 NOT NULL,
  partner_id INT64,
  collection_id INT64,
  remitted_amount NUMERIC,
  remittance_date TIMESTAMP,
  bank_reference STRING,
  remittance_status STRING,
  dw_loaded_at TIMESTAMP NOT NULL
)
PARTITION BY DATE(remittance_date)
CLUSTER BY partner_id, collection_id;
```

These are starter examples, not the full final set of facts. The
remaining facts in Section 13 need to be added after validating the
reporting requirements and source schemas. The final fact tables should
use dimension surrogate keys where the conformed dimensions have been
implemented.

## 15. SCD Type 2 implementation pattern --- later phase

SCD Type 2 preserves history when tracked dimension attributes
change: 1. Close the old current version (`is_current = FALSE`, set
`effective_to`). 2. Insert a new version with a new surrogate key and
`is_current = TRUE`. 3. Leave unchanged rows untouched. 4. Calculate a
deterministic hash over tracked attributes. 5. Define late-arriving
change handling. 6. Ensure one current row per business key and
non-overlapping effective intervals.

Illustrative customer pattern. `stg_customer_changes` and `customer_key`
allocation are placeholders; they are not existing project objects. Do
not execute until source mapping, surrogate-key generation,
deduplication and transactional/idempotent handling are implemented.

``` sql
-- A. Close changed current versions
UPDATE `project-d4c8338f-55fd-48a5-813.ecommerce_dw.dim_customer` AS d
SET
  effective_to = CURRENT_TIMESTAMP(),
  is_current = FALSE,
  dw_updated_at = CURRENT_TIMESTAMP()
WHERE d.is_current = TRUE
  AND EXISTS (
    SELECT 1
    FROM `project-d4c8338f-55fd-48a5-813.ecommerce_dw.stg_customer_changes` AS s
    WHERE s.customer_id = d.customer_id
      AND s.record_hash != d.record_hash
  );

-- B. Insert new or changed versions
INSERT INTO `project-d4c8338f-55fd-48a5-813.ecommerce_dw.dim_customer`
(
  customer_key, customer_id, first_name, last_name, email, phone,
  customer_status, data_quality_flag, effective_from, effective_to,
  is_current, record_hash, source_created_at, source_updated_at,
  dw_created_at, dw_updated_at
)
SELECT
  s.customer_key, s.customer_id, s.first_name, s.last_name, s.email,
  s.phone, s.customer_status, s.data_quality_flag,
  CURRENT_TIMESTAMP(), NULL, TRUE, s.record_hash,
  s.created_at, s.updated_at, CURRENT_TIMESTAMP(), CURRENT_TIMESTAMP()
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_dw.stg_customer_changes` AS s
LEFT JOIN `project-d4c8338f-55fd-48a5-813.ecommerce_dw.dim_customer` AS d
  ON d.customer_id = s.customer_id
 AND d.is_current = TRUE
WHERE d.customer_id IS NULL;
```

Use a tested BigQuery script/transaction or carefully orchestrated
idempotent steps. Do not use this two-step example as a production SCD
implementation without handling key allocation, retries and concurrent
runs.

## 16. Dimensional quality checks

-   One current dimension version per business key.
-   No duplicate fact source keys at declared grain.
-   No orphan dimension references (or explicitly mapped unknown keys).
-   Fact amounts and quantities reconcile to source-aligned DW tables.
-   Date keys resolve to `dim_date`.
-   SCD effective intervals do not overlap.
-   Exactly one current row per SCD Type 2 business key.
-   No measure inflation from one-to-many joins.
-   Reprocessing a batch does not duplicate fact rows.

## 17. Cost and performance

-   Keep resources in `asia-south1` where supported and compatible.
-   Use dry runs and maximum bytes billed for large queries.
-   Partition large facts on useful event/business dates.
-   Cluster on frequently filtered/joined keys after observing actual
    query patterns.
-   Avoid `SELECT *` for large scans.
-   Monitor BigQuery storage, query bytes, scheduled jobs and data
    transfer.

## 18. Source documentation and accuracy note

The source inventory is based on the uploaded project handover document
prepared from the updated SQL schema package. It records 40 business
tables and three OMS generator-control tables, plus declared
intra-database relationships and logical cross-database keys.

The compact inventory in this README does not reproduce every
nullability/default annotation from the original DDL. Before final
deployment, inspect the original four SQL schema files and actual
Bronze/Silver schemas. Confirm names, types, nullability, defaults, PKs
and timestamp semantics. Do not infer an enforced foreign key from a
shared column name.
