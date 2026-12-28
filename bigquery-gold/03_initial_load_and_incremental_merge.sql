
-- E-COMMERCE GOLD LAYER: INITIAL LOAD + INCREMENTAL UPSERTS
-- Project : project-d4c8338f-55fd-48a5-813
-- Source  : project-d4c8338f-55fd-48a5-813.ecommerce_external  (BigLake Delta external tables over Silver)
-- Target  : project-d4c8338f-55fd-48a5-813.ecommerce_gold      (existing native BigQuery Gold tables)
-- Region  : asia-south1
--
-- WHAT THIS SCRIPT DOES
--   * MERGE (insert new + update existing) rows into the 38 existing Gold tables.
--   * Uses the four existing Silver database domains; creates no dataset/table.
--   * Uses deterministic FARM_FINGERPRINT surrogate keys derived from business IDs.
--   * Deduplicates each source by its primary key, preferring latest updated_at.
--   * Preserves NULLs and safely parses source event payloads as JSON.
--   * Can be rerun after a partial failure; each MERGE is idempotent by key.
--
-- IMPORTANT MAPPING NOTES
--   1. Run only after all 40 ecommerce_external tables exist and are queryable.
--   2. The 38 target tables must already exist in ecommerce_gold.
--   3. bank_statement_headers enriches fact_bank_statement_lines; it has no
--      separate target in the agreed 38-table Gold model.
--   4. commission_rules and partner_service_areas have no target in that model,
--      so they are deliberately not loaded into Gold.
--   5. dim_date is generated for 2020-01-01 through 2035-12-31. Extend the
--      range in the GENERATE_DATE_ARRAY if your source data falls outside it.
--   6. This script reads all current Silver rows each run. MERGE makes the
--      target repeatable; it does not implement a source-watermark filter.
--   7. No DELETE is performed when a row disappears from Silver.
--
-- EXECUTION
--   Paste the complete file into BigQuery Studio and run as a multi-statement
--   query. If a statement fails, read its exact error, fix that mapping, and
--   rerun the complete script (successful MERGEs are safe to repeat).
-- ============================================================================

-- PRE-FLIGHT: expected counts are 40 external tables and 38 Gold base tables.
SELECT 'ecommerce_external' AS dataset_name, COUNT(*) AS table_count,
       40 AS expected_count
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.INFORMATION_SCHEMA.TABLES`
WHERE table_type = 'EXTERNAL'
UNION ALL
SELECT 'ecommerce_gold' AS dataset_name, COUNT(*) AS table_count,
       38 AS expected_count
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.INFORMATION_SCHEMA.TABLES`
WHERE table_type = 'BASE TABLE';

-- ============================================================================
-- 01. DATE DIMENSION
-- ============================================================================
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_date` AS T
USING (
  SELECT
    CAST(FORMAT_DATE('%Y%m%d', d) AS INT64) AS date_key,
    d AS full_date,
    EXTRACT(DAY FROM d) AS day,
    EXTRACT(MONTH FROM d) AS month,
    FORMAT_DATE('%B', d) AS month_name,
    EXTRACT(QUARTER FROM d) AS quarter,
    EXTRACT(YEAR FROM d) AS year,
    EXTRACT(WEEK FROM d) AS week_of_year,
    FORMAT_DATE('%A', d) AS day_name,
    EXTRACT(DAYOFWEEK FROM d) IN (1, 7) AS is_weekend
  FROM UNNEST(GENERATE_DATE_ARRAY(DATE '2020-01-01', DATE '2035-12-31')) AS d
) AS S
ON T.date_key = S.date_key
WHEN MATCHED THEN UPDATE SET
  full_date = S.full_date,
  day = S.day,
  month = S.month,
  month_name = S.month_name,
  quarter = S.quarter,
  year = S.year,
  week_of_year = S.week_of_year,
  day_name = S.day_name,
  is_weekend = S.is_weekend
WHEN NOT MATCHED THEN
INSERT (date_key, full_date, day, month, month_name, quarter, year, week_of_year, day_name, is_weekend)
VALUES (S.date_key, S.full_date, S.day, S.month, S.month_name, S.quarter, S.year, S.week_of_year, S.day_name, S.is_weekend);

-- ============================================================================
-- 02. DIMENSIONS AND SELLER LISTING BRIDGE
-- ============================================================================
-- Marketplace dimension
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_marketplace` AS T
USING (
  SELECT
    FARM_FINGERPRINT(CONCAT('marketplace:', CAST(s.marketplace_id AS STRING))) AS marketplace_key,
    s.marketplace_id AS marketplace_id,
    s.marketplace_name AS marketplace_name,
    s.country AS country
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.marketplaces` AS s
  WHERE s.marketplace_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.marketplace_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.marketplace_id = S.marketplace_id
WHEN MATCHED THEN
UPDATE SET
  marketplace_key = S.marketplace_key,
  marketplace_name = S.marketplace_name,
  country = S.country
WHEN NOT MATCHED THEN
INSERT (marketplace_key, marketplace_id, marketplace_name, country)
VALUES (S.marketplace_key, S.marketplace_id, S.marketplace_name, S.country);

-- Seller dimension
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_seller` AS T
USING (
  SELECT
    FARM_FINGERPRINT(CONCAT('seller:', CAST(s.seller_id AS STRING))) AS seller_key,
    s.seller_id AS seller_id,
    s.seller_name AS seller_name,
    s.business_email AS business_email,
    s.gst_number AS gst_number,
    s.seller_status AS seller_status,
    CAST(s.registration_date AS DATETIME) AS registration_date,
    CAST(s.created_at AS TIMESTAMP) AS created_at,
    CAST(s.updated_at AS TIMESTAMP) AS updated_at
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.sellers` AS s
  WHERE s.seller_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.seller_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.seller_id = S.seller_id
WHEN MATCHED THEN
UPDATE SET
  seller_key = S.seller_key,
  seller_name = S.seller_name,
  business_email = S.business_email,
  gst_number = S.gst_number,
  seller_status = S.seller_status,
  registration_date = S.registration_date,
  created_at = S.created_at,
  updated_at = S.updated_at
WHEN NOT MATCHED THEN
INSERT (seller_key, seller_id, seller_name, business_email, gst_number, seller_status, registration_date, created_at, updated_at)
VALUES (S.seller_key, S.seller_id, S.seller_name, S.business_email, S.gst_number, S.seller_status, S.registration_date, S.created_at, S.updated_at);

-- Customer dimension
MERGE
  `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_customer` AS T

USING (
    SELECT
        FARM_FINGERPRINT(
            CONCAT('customer:', CAST(s.customer_id AS STRING))
        ) AS customer_key,

        s.customer_id,
        s.full_name,
        s.email,
        s.phone,
        CAST(s.registration_date AS DATETIME) AS registration_date,
        s.customer_status,
        CAST(s.created_at AS TIMESTAMP) AS created_at,
        CAST(s.updated_at AS TIMESTAMP) AS updated_at

    FROM
        `project-d4c8338f-55fd-48a5-813.ecommerce_external.customers` AS s

    WHERE
        s.customer_id IS NOT NULL

    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY s.customer_id
        ORDER BY
            s.updated_at DESC NULLS LAST,
            s.created_at DESC NULLS LAST
    ) = 1

) AS S

ON T.customer_id = S.customer_id

WHEN MATCHED THEN
    UPDATE SET
        customer_key = S.customer_key,
        full_name = S.full_name,
        email = S.email,
        phone = S.phone,
        registration_date = S.registration_date,
        customer_status = S.customer_status,
        created_at = COALESCE(T.created_at, S.created_at),
        updated_at = S.updated_at

WHEN NOT MATCHED THEN
    INSERT (
        customer_key,
        customer_id,
        full_name,
        email,
        phone,
        registration_date,
        customer_status,
        created_at,
        updated_at
    )
    VALUES (
        S.customer_key,
        S.customer_id,
        S.full_name,
        S.email,
        S.phone,
        S.registration_date,
        S.customer_status,
        S.created_at,
        S.updated_at
    );

-- Customer address dimension
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_customer_address` AS T
USING (
  SELECT
    FARM_FINGERPRINT(CONCAT('address:', CAST(s.address_id AS STRING))) AS address_key,
    s.address_id AS address_id,
    s.customer_id AS customer_id,
    s.address_line AS address_line,
    s.city AS city,
    s.state AS state,
    s.postal_code AS postal_code,
    s.is_default AS is_default,
    CAST(s.created_at AS TIMESTAMP) AS created_at
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.customer_addresses` AS s
  WHERE s.address_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.address_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.address_id = S.address_id
WHEN MATCHED THEN
UPDATE SET
  address_key = S.address_key,
  customer_id = S.customer_id,
  address_line = S.address_line,
  city = S.city,
  state = S.state,
  postal_code = S.postal_code,
  is_default = S.is_default,
  created_at = S.created_at
WHEN NOT MATCHED THEN
INSERT (address_key, address_id, customer_id, address_line, city, state, postal_code, is_default, created_at)
VALUES (S.address_key, S.address_id, S.customer_id, S.address_line, S.city, S.state, S.postal_code, S.is_default, S.created_at);

-- Category dimension
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_category` AS T
USING (
  SELECT
    FARM_FINGERPRINT(CONCAT('category:', CAST(s.category_id AS STRING))) AS category_key,
    s.category_id AS category_id,
    s.category_name AS category_name,
    s.new_parent_category_id AS parent_category_id
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.categories` AS s
  WHERE s.category_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.category_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.category_id = S.category_id
WHEN MATCHED THEN
UPDATE SET
  category_key = S.category_key,
  category_name = S.category_name,
  parent_category_id = S.parent_category_id
WHEN NOT MATCHED THEN
INSERT (category_key, category_id, category_name )
VALUES (S.category_key, S.category_id, S.category_name);

-- Product dimension; category name is looked up from OMS categories
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_product` AS T
USING (
  SELECT
    FARM_FINGERPRINT(CONCAT('product:', CAST(s.product_id AS STRING))) AS product_key,
    s.product_id AS product_id,
    s.product_name AS product_name,
    s.brand AS brand,
    s.category_id AS category_id,
    c.category_name AS category_name,
    CAST(s.created_at AS TIMESTAMP) AS created_at,
    CAST(s.updated_at AS TIMESTAMP) AS updated_at
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.products` AS s LEFT JOIN `project-d4c8338f-55fd-48a5-813.ecommerce_external.categories` AS c ON c.category_id = s.category_id
  WHERE s.product_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.product_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.product_id = S.product_id
WHEN MATCHED THEN
UPDATE SET
  product_key = S.product_key,
  product_name = S.product_name,
  brand = S.brand,
  category_id = S.category_id,
  category_name = S.category_name,
  created_at = S.created_at,
  updated_at = S.updated_at
WHEN NOT MATCHED THEN
INSERT (product_key, product_id, product_name, brand, category_id, category_name, created_at, updated_at)
VALUES (S.product_key, S.product_id, S.product_name, S.brand, S.category_id, S.category_name, S.created_at, S.updated_at);

-- Warehouse dimension
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_warehouse` AS T
USING (
  SELECT
    FARM_FINGERPRINT(CONCAT('warehouse:', CAST(s.warehouse_id AS STRING))) AS warehouse_key,
    s.warehouse_id AS warehouse_id,
    s.warehouse_name AS warehouse_name,
    s.city AS city,
    s.state AS state,
    s.warehouse_type AS warehouse_type,
    s.warehouse_status AS warehouse_status
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.warehouses` AS s
  WHERE s.warehouse_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.warehouse_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.warehouse_id = S.warehouse_id
WHEN MATCHED THEN
UPDATE SET
  warehouse_key = S.warehouse_key,
  warehouse_name = S.warehouse_name,
  city = S.city,
  state = S.state,
  warehouse_type = S.warehouse_type,
  warehouse_status = S.warehouse_status
WHEN NOT MATCHED THEN
INSERT (warehouse_key, warehouse_id, warehouse_name, city, state, warehouse_type, warehouse_status)
VALUES (S.warehouse_key, S.warehouse_id, S.warehouse_name, S.city, S.state, S.warehouse_type, S.warehouse_status);

-- Logistics partner dimension
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_logistics_partner` AS T
USING (
  SELECT
    FARM_FINGERPRINT(CONCAT('logistics_partner:', CAST(s.partner_id AS STRING))) AS logistics_partner_key,
    s.partner_id AS partner_id,
    s.partner_name AS partner_name,
    s.partner_type AS partner_type,
    s.partner_status AS partner_status
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.logistics_partners` AS s
  WHERE s.partner_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.partner_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.partner_id = S.partner_id
WHEN MATCHED THEN
UPDATE SET
  logistics_partner_key = S.logistics_partner_key,
  partner_name = S.partner_name,
  partner_type = S.partner_type,
  partner_status = S.partner_status
WHEN NOT MATCHED THEN
INSERT (logistics_partner_key, partner_id, partner_name, partner_type, partner_status)
VALUES (S.logistics_partner_key, S.partner_id, S.partner_name, S.partner_type, S.partner_status);

-- Payment method dimension
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_payment_method` AS T
USING (
  SELECT
    FARM_FINGERPRINT(CONCAT('payment_method:', CAST(s.payment_method_id AS STRING))) AS payment_method_key,
    s.payment_method_id AS payment_method_id,
    s.method_type AS method_type,
    s.provider AS provider,
    s.is_active AS is_active
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.payment_methods` AS s
  WHERE s.payment_method_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.payment_method_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.payment_method_id = S.payment_method_id
WHEN MATCHED THEN
UPDATE SET
  payment_method_key = S.payment_method_key,
  method_type = S.method_type,
  provider = S.provider,
  is_active = S.is_active
WHEN NOT MATCHED THEN
INSERT (payment_method_key, payment_method_id, method_type, provider, is_active)
VALUES (S.payment_method_key, S.payment_method_id, S.method_type, S.provider, S.is_active);

-- Fund account dimension
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_fund_account` AS T
USING (
  SELECT
    FARM_FINGERPRINT(CONCAT('fund_account:', CAST(s.fund_account_id AS STRING))) AS fund_account_key,
    s.fund_account_id AS fund_account_id,
    s.account_name AS account_name,
    s.account_type AS account_type,
    s.bank_name AS bank_name,
    s.account_mask AS account_mask
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.fund_accounts` AS s
  WHERE s.fund_account_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.fund_account_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.fund_account_id = S.fund_account_id
WHEN MATCHED THEN
UPDATE SET
  fund_account_key = S.fund_account_key,
  account_name = S.account_name,
  account_type = S.account_type,
  bank_name = S.bank_name,
  account_mask = S.account_mask
WHEN NOT MATCHED THEN
INSERT (fund_account_key, fund_account_id, account_name, account_type, bank_name, account_mask)
VALUES (S.fund_account_key, S.fund_account_id, S.account_name, S.account_type, S.bank_name, S.account_mask);

-- Seller listing bridge; dimension keys reuse source business IDs
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.bridge_seller_listing` AS T
USING (
  SELECT
    s.listing_id AS listing_id,
    FARM_FINGERPRINT(CONCAT('seller:', CAST(s.seller_id AS STRING))) AS seller_key,
    FARM_FINGERPRINT(CONCAT('product:', CAST(s.product_id AS STRING))) AS product_key,
    FARM_FINGERPRINT(CONCAT('marketplace:', CAST(s.marketplace_id AS STRING))) AS marketplace_key,
    CAST(s.selling_price AS NUMERIC) AS selling_price,
    CAST(s.seller_cost_price AS NUMERIC) AS seller_cost_price,
    s.listing_status AS listing_status,
    CAST(s.created_at AS TIMESTAMP) AS created_at
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.seller_listings` AS s
  WHERE s.listing_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.listing_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.listing_id = S.listing_id
WHEN MATCHED THEN
UPDATE SET
  seller_key = S.seller_key,
  product_key = S.product_key,
  marketplace_key = S.marketplace_key,
  selling_price = S.selling_price,
  seller_cost_price = S.seller_cost_price,
  listing_status = S.listing_status,
  created_at = S.created_at
WHEN NOT MATCHED THEN
INSERT (listing_id, seller_key, product_key, marketplace_key, selling_price, seller_cost_price, listing_status, created_at)
VALUES (S.listing_id, S.seller_key, S.product_key, S.marketplace_key, S.selling_price, S.seller_cost_price, S.listing_status, S.created_at);

-- ============================================================================
-- 03. SALES AND ORDER FACTS
-- ============================================================================
-- One row per order
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_orders` AS T
USING (
  SELECT
    s.order_id AS order_id,
    FARM_FINGERPRINT(CONCAT('customer:', CAST(s.customer_id AS STRING))) AS customer_key,
    FARM_FINGERPRINT(CONCAT('marketplace:', CAST(s.marketplace_id AS STRING))) AS marketplace_key,
    FARM_FINGERPRINT(CONCAT('address:', CAST(s.address_id AS STRING))) AS address_key,
    CAST(FORMAT_DATE('%Y%m%d', DATE(s.order_date)) AS INT64) AS order_date_key,
    CAST(s.order_date AS DATETIME) AS order_datetime,
    s.order_status AS order_status,
    s.payment_mode AS payment_mode,
    s.payment_status AS payment_status,
    CAST(s.total_amount AS NUMERIC) AS total_amount,
    CAST(s.actual_delivery_date AS DATETIME) AS actual_delivery_date,
    CAST(s.replacement_window_expiry_date AS DATETIME) AS replacement_window_expiry_date,
    CAST(s.created_at AS TIMESTAMP) AS created_at
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.orders` AS s
  WHERE s.order_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.order_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.order_id = S.order_id
WHEN MATCHED THEN
UPDATE SET
  customer_key = S.customer_key,
  marketplace_key = S.marketplace_key,
  address_key = S.address_key,
  order_date_key = S.order_date_key,
  order_datetime = S.order_datetime,
  order_status = S.order_status,
  payment_mode = S.payment_mode,
  payment_status = S.payment_status,
  total_amount = S.total_amount,
  actual_delivery_date = S.actual_delivery_date,
  replacement_window_expiry_date = S.replacement_window_expiry_date,
  created_at = S.created_at
WHEN NOT MATCHED THEN
INSERT (order_id, customer_key, marketplace_key, address_key, order_date_key, order_datetime, order_status, payment_mode, payment_status, total_amount, actual_delivery_date, replacement_window_expiry_date, created_at)
VALUES (S.order_id, S.customer_key, S.marketplace_key, S.address_key, S.order_date_key, S.order_datetime, S.order_status, S.payment_mode, S.payment_status, S.total_amount, S.actual_delivery_date, S.replacement_window_expiry_date, S.created_at);

-- One row per order item; order header supplies customer, marketplace and order date
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_order_items` AS T
USING (
  SELECT
    s.order_item_id AS order_item_id,
    s.order_id AS order_id,
    FARM_FINGERPRINT(CONCAT('customer:', CAST(o.customer_id AS STRING))) AS customer_key,
    FARM_FINGERPRINT(CONCAT('product:', CAST(s.product_id AS STRING))) AS product_key,
    FARM_FINGERPRINT(CONCAT('seller:', CAST(s.seller_id AS STRING))) AS seller_key,
    FARM_FINGERPRINT(CONCAT('marketplace:', CAST(o.marketplace_id AS STRING))) AS marketplace_key,
    s.listing_id AS listing_id,
    CAST(FORMAT_DATE('%Y%m%d', DATE(o.order_date)) AS INT64) AS order_date_key,
    CAST(s.quantity AS INT64) AS quantity,
    CAST(s.unit_price AS NUMERIC) AS unit_price,
    CAST(s.line_total AS NUMERIC) AS line_total,
    CAST(s.seller_cost_total AS NUMERIC) AS seller_cost_total,
    CAST(s.line_total AS NUMERIC) - CAST(s.seller_cost_total AS NUMERIC) AS gross_profit,
    CAST(s.created_at AS TIMESTAMP) AS created_at
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.order_items` AS s LEFT JOIN (SELECT order_id, customer_id, marketplace_id, order_date FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.orders` WHERE order_id IS NOT NULL QUALIFY ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY updated_at DESC NULLS LAST, created_at DESC NULLS LAST) = 1) AS o ON o.order_id = s.order_id
  WHERE s.order_item_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.order_item_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.order_item_id = S.order_item_id
WHEN MATCHED THEN
UPDATE SET
  order_id = S.order_id,
  customer_key = S.customer_key,
  product_key = S.product_key,
  seller_key = S.seller_key,
  marketplace_key = S.marketplace_key,
  listing_id = S.listing_id,
  order_date_key = S.order_date_key,
  quantity = S.quantity,
  unit_price = S.unit_price,
  line_total = S.line_total,
  seller_cost_total = S.seller_cost_total,
  gross_profit = S.gross_profit,
  created_at = S.created_at
WHEN NOT MATCHED THEN
INSERT (order_item_id, order_id, customer_key, product_key, seller_key, marketplace_key, listing_id, order_date_key, quantity, unit_price, line_total, seller_cost_total, gross_profit, created_at)
VALUES (S.order_item_id, S.order_id, S.customer_key, S.product_key, S.seller_key, S.marketplace_key, S.listing_id, S.order_date_key, S.quantity, S.unit_price, S.line_total, S.seller_cost_total, S.gross_profit, S.created_at);

-- One row per order status event
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_order_status_events` AS T
USING (
  SELECT
    s.history_id AS history_id,
    s.order_id AS order_id,
    CAST(FORMAT_DATE('%Y%m%d', DATE(s.changed_at)) AS INT64) AS status_date_key,
    s.new_status AS new_status,
    CAST(s.changed_at AS DATETIME) AS changed_at,
    s.remarks AS remarks
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.order_status_history` AS s
  WHERE s.history_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.history_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.history_id = S.history_id
WHEN MATCHED THEN
UPDATE SET
  order_id = S.order_id,
  status_date_key = S.status_date_key,
  new_status = S.new_status,
  changed_at = S.changed_at,
  remarks = S.remarks
WHEN NOT MATCHED THEN
INSERT (history_id, order_id, status_date_key, new_status, changed_at, remarks)
VALUES (S.history_id, S.order_id, S.status_date_key, S.new_status, S.changed_at, S.remarks);

-- One row per return/replacement request; order and item joins supply customer/product keys
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_return_requests` AS T
USING (
  SELECT
    s.request_id AS request_id,
    s.order_id AS order_id,
    s.order_item_id AS order_item_id,
    FARM_FINGERPRINT(CONCAT('customer:', CAST(o.customer_id AS STRING))) AS customer_key,
    FARM_FINGERPRINT(CONCAT('product:', CAST(oi.product_id AS STRING))) AS product_key,
    CAST(FORMAT_DATE('%Y%m%d', DATE(s.requested_at)) AS INT64) AS request_date_key,
    s.request_type AS request_type,
    s.reason AS reason,
    s.request_status AS request_status,
    CAST(s.requested_at AS DATETIME) AS requested_at
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.replacement_return_requests` AS s LEFT JOIN (SELECT order_id, customer_id FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.orders` WHERE order_id IS NOT NULL QUALIFY ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY updated_at DESC NULLS LAST, created_at DESC NULLS LAST) = 1) AS o ON o.order_id = s.order_id LEFT JOIN (SELECT order_item_id, product_id FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.order_items` WHERE order_item_id IS NOT NULL QUALIFY ROW_NUMBER() OVER (PARTITION BY order_item_id ORDER BY updated_at DESC NULLS LAST, created_at DESC NULLS LAST) = 1) AS oi ON oi.order_item_id = s.order_item_id
  WHERE s.request_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.request_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.request_id = S.request_id
WHEN MATCHED THEN
UPDATE SET
  order_id = S.order_id,
  order_item_id = S.order_item_id,
  customer_key = S.customer_key,
  product_key = S.product_key,
  request_date_key = S.request_date_key,
  request_type = S.request_type,
  reason = S.reason,
  request_status = S.request_status,
  requested_at = S.requested_at
WHEN NOT MATCHED THEN
INSERT (request_id, order_id, order_item_id, customer_key, product_key, request_date_key, request_type, reason, request_status, requested_at)
VALUES (S.request_id, S.order_id, S.order_item_id, S.customer_key, S.product_key, S.request_date_key, S.request_type, S.reason, S.request_status, S.requested_at);

-- ============================================================================
-- 04. PAYMENT AND RECONCILIATION FACTS
-- ============================================================================
-- One row per payment transaction
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_payment_transactions` AS T
USING (
  SELECT
    s.payment_id AS payment_id,
    s.order_id AS order_id,
    FARM_FINGERPRINT(CONCAT('customer:', CAST(s.customer_id AS STRING))) AS customer_key,
    CAST(FORMAT_DATE('%Y%m%d', DATE(s.transaction_date)) AS INT64) AS payment_date_key,
    s.gateway_name AS gateway_name,
    s.gateway_transaction_id AS gateway_transaction_id,
    s.utr_no AS utr_no,
    CAST(s.transaction_amount AS NUMERIC) AS transaction_amount,
    s.transaction_status AS transaction_status,
    s.payment_mode AS payment_mode,
    CAST(s.transaction_date AS DATETIME) AS transaction_date
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.payment_transactions` AS s
  WHERE s.payment_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.payment_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.payment_id = S.payment_id
WHEN MATCHED THEN
UPDATE SET
  order_id = S.order_id,
  customer_key = S.customer_key,
  payment_date_key = S.payment_date_key,
  gateway_name = S.gateway_name,
  gateway_transaction_id = S.gateway_transaction_id,
  utr_no = S.utr_no,
  transaction_amount = S.transaction_amount,
  transaction_status = S.transaction_status,
  payment_mode = S.payment_mode,
  transaction_date = S.transaction_date
WHEN NOT MATCHED THEN
INSERT (payment_id, order_id, customer_key, payment_date_key, gateway_name, gateway_transaction_id, utr_no, transaction_amount, transaction_status, payment_mode, transaction_date)
VALUES (S.payment_id, S.order_id, S.customer_key, S.payment_date_key, S.gateway_name, S.gateway_transaction_id, S.utr_no, S.transaction_amount, S.transaction_status, S.payment_mode, S.transaction_date);

-- One row per payment attempt
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_payment_attempts` AS T
USING (
  SELECT
    s.attempt_id AS attempt_id,
    s.payment_id AS payment_id,
    s.order_id AS order_id,
    CAST(FORMAT_DATE('%Y%m%d', DATE(s.attempted_at)) AS INT64) AS attempt_date_key,
    CAST(s.attempt_number AS INT64) AS attempt_number,
    s.gateway_name AS gateway_name,
    CAST(s.attempt_amount AS NUMERIC) AS attempt_amount,
    s.attempt_status AS attempt_status,
    CAST(s.attempted_at AS DATETIME) AS attempted_at
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.payment_attempts` AS s
  WHERE s.attempt_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.attempt_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.attempt_id = S.attempt_id
WHEN MATCHED THEN
UPDATE SET
  payment_id = S.payment_id,
  order_id = S.order_id,
  attempt_date_key = S.attempt_date_key,
  attempt_number = S.attempt_number,
  gateway_name = S.gateway_name,
  attempt_amount = S.attempt_amount,
  attempt_status = S.attempt_status,
  attempted_at = S.attempted_at
WHEN NOT MATCHED THEN
INSERT (attempt_id, payment_id, order_id, attempt_date_key, attempt_number, gateway_name, attempt_amount, attempt_status, attempted_at)
VALUES (S.attempt_id, S.payment_id, S.order_id, S.attempt_date_key, S.attempt_number, S.gateway_name, S.attempt_amount, S.attempt_status, S.attempted_at);

-- One row per refund
-- One row per refund
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_refunds` AS T
USING (
  SELECT
    s.refund_id AS refund_id,
    SAFE_CAST(s.payment_id AS INT64) AS payment_id,
    s.order_id AS order_id,
    CAST(FORMAT_DATE('%Y%m%d', DATE(s.initiated_at)) AS INT64) AS refund_date_key,
    CAST(s.refund_amount AS NUMERIC) AS refund_amount,
    s.refund_reason AS refund_reason,
    s.refund_status AS refund_status,
    CAST(s.initiated_at AS DATETIME) AS initiated_at
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.refunds` AS s
  WHERE s.refund_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.refund_id
    ORDER BY s.updated_at DESC NULLS LAST,
             s.created_at DESC NULLS LAST
  ) = 1
) AS S

ON T.refund_id = S.refund_id

WHEN MATCHED THEN
UPDATE SET
  payment_id = S.payment_id,
  order_id = S.order_id,
  refund_date_key = S.refund_date_key,
  refund_amount = S.refund_amount,
  refund_reason = S.refund_reason,
  refund_status = S.refund_status,
  initiated_at = S.initiated_at

WHEN NOT MATCHED THEN
INSERT (
  refund_id,
  payment_id,
  order_id,
  refund_date_key,
  refund_amount,
  refund_reason,
  refund_status,
  initiated_at
)
VALUES (
  S.refund_id,
  S.payment_id,
  S.order_id,
  S.refund_date_key,
  S.refund_amount,
  S.refund_reason,
  S.refund_status,
  S.initiated_at
);

-- One row per bank statement line; header lookup supplies fund account key
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_bank_statement_lines` AS T
USING (
  SELECT
    s.statement_line_id AS statement_line_id,
    s.statement_id AS statement_id,
    FARM_FINGERPRINT(CONCAT('fund_account:', CAST(h.fund_account_id AS STRING))) AS fund_account_key,
    CAST(FORMAT_DATE('%Y%m%d', DATE(s.transaction_date)) AS INT64) AS transaction_date_key,
    s.bank_reference_number AS bank_reference_number,
    s.transaction_reference AS transaction_reference,
    CAST(s.credit_amount AS NUMERIC) AS credit_amount,
    CAST(s.debit_amount AS NUMERIC) AS debit_amount,
    CAST(s.transaction_date AS DATETIME) AS transaction_date,
    s.description AS description
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.bank_statement_lines` AS s LEFT JOIN (SELECT statement_id, fund_account_id FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.bank_statement_headers` WHERE statement_id IS NOT NULL QUALIFY ROW_NUMBER() OVER (PARTITION BY statement_id ORDER BY updated_at DESC NULLS LAST, created_at DESC NULLS LAST) = 1) AS h ON h.statement_id = s.statement_id
  WHERE s.statement_line_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.statement_line_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.statement_line_id = S.statement_line_id
WHEN MATCHED THEN
UPDATE SET
  statement_id = S.statement_id,
  fund_account_key = S.fund_account_key,
  transaction_date_key = S.transaction_date_key,
  bank_reference_number = S.bank_reference_number,
  transaction_reference = S.transaction_reference,
  credit_amount = S.credit_amount,
  debit_amount = S.debit_amount,
  transaction_date = S.transaction_date,
  description = S.description
WHEN NOT MATCHED THEN
INSERT (statement_line_id, statement_id, fund_account_key, transaction_date_key, bank_reference_number, transaction_reference, credit_amount, debit_amount, transaction_date, description)
VALUES (S.statement_line_id, S.statement_id, S.fund_account_key, S.transaction_date_key, S.bank_reference_number, S.transaction_reference, S.credit_amount, S.debit_amount, S.transaction_date, S.description);

-- One row per fund-account transaction
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_fund_account_transactions` AS T
USING (
  SELECT
    s.fund_transaction_id AS fund_transaction_id,
    FARM_FINGERPRINT(CONCAT('fund_account:', CAST(s.fund_account_id AS STRING))) AS fund_account_key,
    s.order_id AS order_id,
    CAST(FORMAT_DATE('%Y%m%d', DATE(s.transaction_date)) AS INT64) AS transaction_date_key,
    s.transaction_type AS transaction_type,
    CAST(s.transaction_amount AS NUMERIC) AS transaction_amount,
    s.credit_debit AS credit_debit,
    CAST(s.transaction_date AS DATETIME) AS transaction_date,
    s.reference_number AS reference_number
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.fund_account_transactions` AS s
  WHERE s.fund_transaction_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.fund_transaction_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.fund_transaction_id = S.fund_transaction_id
WHEN MATCHED THEN
UPDATE SET
  fund_account_key = S.fund_account_key,
  order_id = S.order_id,
  transaction_date_key = S.transaction_date_key,
  transaction_type = S.transaction_type,
  transaction_amount = S.transaction_amount,
  credit_debit = S.credit_debit,
  transaction_date = S.transaction_date,
  reference_number = S.reference_number
WHEN NOT MATCHED THEN
INSERT (fund_transaction_id, fund_account_key, order_id, transaction_date_key, transaction_type, transaction_amount, credit_debit, transaction_date, reference_number)
VALUES (S.fund_transaction_id, S.fund_account_key, S.order_id, S.transaction_date_key, S.transaction_type, S.transaction_amount, S.credit_debit, S.transaction_date, S.reference_number);

-- One row per RCN record
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_rcn_records` AS T
USING (
  SELECT
    s.rcn_id AS rcn_id,
    SAFE_CAST(s.order_id AS INT64) AS order_id,
    SAFE_CAST(s.payment_id AS INT64) AS payment_id,
    s.rcn_reference_number AS rcn_reference_number,
    s.rcn_source AS rcn_source,
    CAST(s.expected_amount AS NUMERIC) AS expected_amount,
    CAST(s.rcn_amount AS NUMERIC) AS rcn_amount,
    s.rcn_status AS rcn_status,
    CAST(s.created_at AS DATETIME) AS created_at
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.rcn_records` AS s
  WHERE s.rcn_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.rcn_id
    ORDER BY s.updated_at DESC NULLS LAST,
             s.created_at DESC NULLS LAST
  ) = 1
) AS S

ON T.rcn_id = S.rcn_id

WHEN MATCHED THEN
UPDATE SET
  order_id = S.order_id,
  payment_id = S.payment_id,
  rcn_reference_number = S.rcn_reference_number,
  rcn_source = S.rcn_source,
  expected_amount = S.expected_amount,
  rcn_amount = S.rcn_amount,
  rcn_status = S.rcn_status,
  created_at = S.created_at

WHEN NOT MATCHED THEN
INSERT (
  rcn_id,
  order_id,
  payment_id,
  rcn_reference_number,
  rcn_source,
  expected_amount,
  rcn_amount,
  rcn_status,
  created_at
)
VALUES (
  S.rcn_id,
  S.order_id,
  S.payment_id,
  S.rcn_reference_number,
  S.rcn_source,
  S.expected_amount,
  S.rcn_amount,
  S.rcn_status,
  S.created_at
);

-- ============================================================================
-- 05. SELLER SETTLEMENT FACTS
-- ============================================================================
-- One row per seller settlement batch
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_seller_settlement_batches` AS T
USING (
  SELECT
    s.settlement_id AS settlement_id,
    FARM_FINGERPRINT(CONCAT('seller:', CAST(s.seller_id AS STRING))) AS seller_key,
    FARM_FINGERPRINT(CONCAT('marketplace:', CAST(s.marketplace_id AS STRING))) AS marketplace_key,
    CAST(FORMAT_DATE('%Y%m%d', DATE(s.settlement_period_end)) AS INT64) AS settlement_date_key,
    s.settlement_period_start AS settlement_period_start,
    s.settlement_period_end AS settlement_period_end,
    CAST(s.gross_amount AS NUMERIC) AS gross_amount,
    CAST(s.commission_amount AS NUMERIC) AS commission_amount,
    CAST(s.fee_amount AS NUMERIC) AS fee_amount,
    CAST(s.tax_deduction_amount AS NUMERIC) AS tax_deduction_amount,
    CAST(s.refund_adjustment AS NUMERIC) AS refund_adjustment,
    CAST(s.net_payable AS NUMERIC) AS net_payable,
    s.settlement_status AS settlement_status,
    CAST(s.created_at AS DATETIME) AS created_at
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.seller_settlement_batches` AS s
  WHERE s.settlement_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.settlement_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.settlement_id = S.settlement_id
WHEN MATCHED THEN
UPDATE SET
  seller_key = S.seller_key,
  marketplace_key = S.marketplace_key,
  settlement_date_key = S.settlement_date_key,
  settlement_period_start = S.settlement_period_start,
  settlement_period_end = S.settlement_period_end,
  gross_amount = S.gross_amount,
  commission_amount = S.commission_amount,
  fee_amount = S.fee_amount,
  tax_deduction_amount = S.tax_deduction_amount,
  refund_adjustment = S.refund_adjustment,
  net_payable = S.net_payable,
  settlement_status = S.settlement_status,
  created_at = S.created_at
WHEN NOT MATCHED THEN
INSERT (settlement_id, seller_key, marketplace_key, settlement_date_key, settlement_period_start, settlement_period_end, gross_amount, commission_amount, fee_amount, tax_deduction_amount, refund_adjustment, net_payable, settlement_status, created_at)
VALUES (S.settlement_id, S.seller_key, S.marketplace_key, S.settlement_date_key, S.settlement_period_start, S.settlement_period_end, S.gross_amount, S.commission_amount, S.fee_amount, S.tax_deduction_amount, S.refund_adjustment, S.net_payable, S.settlement_status, S.created_at);

-- One row per seller settlement line
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_seller_settlement_lines` AS T
USING (
  SELECT
    s.settlement_line_id AS settlement_line_id,
    s.settlement_id AS settlement_id,
    FARM_FINGERPRINT(CONCAT('seller:', CAST(s.seller_id AS STRING))) AS seller_key,
    FARM_FINGERPRINT(CONCAT('marketplace:', CAST(s.marketplace_id AS STRING))) AS marketplace_key,
    s.order_id AS order_id,
    s.order_item_id AS order_item_id,
    CAST(s.gross_sales_amount AS NUMERIC) AS gross_sales_amount,
    CAST(s.commission_amount AS NUMERIC) AS commission_amount,
    CAST(s.other_fees AS NUMERIC) AS other_fees,
    CAST(s.tax_deductions AS NUMERIC) AS tax_deductions,
    CAST(s.refund_adjustment AS NUMERIC) AS refund_adjustment,
    CAST(s.expected_payable AS NUMERIC) AS expected_payable,
    s.line_status AS line_status,
    CAST(s.created_at AS DATETIME) AS created_at
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.seller_settlement_lines` AS s
  WHERE s.settlement_line_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.settlement_line_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.settlement_line_id = S.settlement_line_id
WHEN MATCHED THEN
UPDATE SET
  settlement_id = S.settlement_id,
  seller_key = S.seller_key,
  marketplace_key = S.marketplace_key,
  order_id = S.order_id,
  order_item_id = S.order_item_id,
  gross_sales_amount = S.gross_sales_amount,
  commission_amount = S.commission_amount,
  other_fees = S.other_fees,
  tax_deductions = S.tax_deductions,
  refund_adjustment = S.refund_adjustment,
  expected_payable = S.expected_payable,
  line_status = S.line_status,
  created_at = S.created_at
WHEN NOT MATCHED THEN
INSERT (settlement_line_id, settlement_id, seller_key, marketplace_key, order_id, order_item_id, gross_sales_amount, commission_amount, other_fees, tax_deductions, refund_adjustment, expected_payable, line_status, created_at)
VALUES (S.settlement_line_id, S.settlement_id, S.seller_key, S.marketplace_key, S.order_id, S.order_item_id, S.gross_sales_amount, S.commission_amount, S.other_fees, S.tax_deductions, S.refund_adjustment, S.expected_payable, S.line_status, S.created_at);

-- One row per seller payout transaction
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_seller_payouts` AS T
USING (
  SELECT
    s.payout_id AS payout_id,
    s.settlement_id AS settlement_id,
    FARM_FINGERPRINT(CONCAT('seller:', CAST(s.seller_id AS STRING))) AS seller_key,
    CAST(FORMAT_DATE('%Y%m%d', DATE(s.payout_date)) AS INT64) AS payout_date_key,
    s.payout_reference AS payout_reference,
    CAST(s.payout_amount AS NUMERIC) AS payout_amount,
    s.payout_status AS payout_status,
    CAST(s.payout_date AS DATETIME) AS payout_date
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.seller_payout_transactions` AS s
  WHERE s.payout_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.payout_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.payout_id = S.payout_id
WHEN MATCHED THEN
UPDATE SET
  settlement_id = S.settlement_id,
  seller_key = S.seller_key,
  payout_date_key = S.payout_date_key,
  payout_reference = S.payout_reference,
  payout_amount = S.payout_amount,
  payout_status = S.payout_status,
  payout_date = S.payout_date
WHEN NOT MATCHED THEN
INSERT (payout_id, settlement_id, seller_key, payout_date_key, payout_reference, payout_amount, payout_status, payout_date)
VALUES (S.payout_id, S.settlement_id, S.seller_key, S.payout_date_key, S.payout_reference, S.payout_amount, S.payout_status, S.payout_date);

-- ============================================================================
-- 06. INVENTORY AND WAREHOUSE FACTS
-- ============================================================================
-- Current inventory snapshot; total_quantity is derived from available + reserved + damaged
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_inventory_current` AS T
USING (
  SELECT
    s.inventory_id AS inventory_id,
    FARM_FINGERPRINT(CONCAT('warehouse:', CAST(s.warehouse_id AS STRING))) AS warehouse_key,
    FARM_FINGERPRINT(CONCAT('product:', CAST(s.product_id AS STRING))) AS product_key,
    CAST(s.available_quantity AS INT64) AS available_quantity,
    CAST(s.reserved_quantity AS INT64) AS reserved_quantity,
    CAST(s.damaged_quantity AS INT64) AS damaged_quantity,
    CASE WHEN s.available_quantity IS NULL AND s.reserved_quantity IS NULL AND s.damaged_quantity IS NULL THEN NULL ELSE COALESCE(CAST(s.available_quantity AS INT64), 0) + COALESCE(CAST(s.reserved_quantity AS INT64), 0) + COALESCE(CAST(s.damaged_quantity AS INT64), 0) END AS total_quantity,
    CAST(s.last_updated AS DATETIME) AS last_updated
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.inventory` AS s
  WHERE s.inventory_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.inventory_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.inventory_id = S.inventory_id
WHEN MATCHED THEN
UPDATE SET
  warehouse_key = S.warehouse_key,
  product_key = S.product_key,
  available_quantity = S.available_quantity,
  reserved_quantity = S.reserved_quantity,
  damaged_quantity = S.damaged_quantity,
  total_quantity = S.total_quantity,
  last_updated = S.last_updated
WHEN NOT MATCHED THEN
INSERT (inventory_id, warehouse_key, product_key, available_quantity, reserved_quantity, damaged_quantity, total_quantity, last_updated)
VALUES (S.inventory_id, S.warehouse_key, S.product_key, S.available_quantity, S.reserved_quantity, S.damaged_quantity, S.total_quantity, S.last_updated);

-- One row per inventory movement; invalid event_payload JSON becomes NULL
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_inventory_movements` AS T
USING (
  SELECT
    s.movement_id AS movement_id,
    FARM_FINGERPRINT(CONCAT('warehouse:', CAST(s.warehouse_id AS STRING))) AS warehouse_key,
    FARM_FINGERPRINT(CONCAT('product:', CAST(s.product_id AS STRING))) AS product_key,
    s.order_id AS order_id,
    CAST(FORMAT_DATE('%Y%m%d', DATE(s.movement_timestamp)) AS INT64) AS movement_date_key,
    s.movement_type AS movement_type,
    CAST(s.quantity AS INT64) AS quantity,
    s.reference_number AS reference_number,
    CAST(s.movement_timestamp AS DATETIME) AS movement_timestamp,
    SAFE.PARSE_JSON(CAST(s.event_payload AS STRING)) AS event_payload
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.inventory_movements` AS s
  WHERE s.movement_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.movement_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.movement_id = S.movement_id
WHEN MATCHED THEN
UPDATE SET
  warehouse_key = S.warehouse_key,
  product_key = S.product_key,
  order_id = S.order_id,
  movement_date_key = S.movement_date_key,
  movement_type = S.movement_type,
  quantity = S.quantity,
  reference_number = S.reference_number,
  movement_timestamp = S.movement_timestamp,
  event_payload = S.event_payload
WHEN NOT MATCHED THEN
INSERT (movement_id, warehouse_key, product_key, order_id, movement_date_key, movement_type, quantity, reference_number, movement_timestamp, event_payload)
VALUES (S.movement_id, S.warehouse_key, S.product_key, S.order_id, S.movement_date_key, S.movement_type, S.quantity, S.reference_number, S.movement_timestamp, S.event_payload);

-- One row per warehouse order
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_warehouse_orders` AS T
USING (
  SELECT
    s.warehouse_order_id AS warehouse_order_id,
    s.order_id AS order_id,
    FARM_FINGERPRINT(CONCAT('warehouse:', CAST(s.warehouse_id AS STRING))) AS warehouse_key,
    CAST(FORMAT_DATE('%Y%m%d', DATE(s.assigned_at)) AS INT64) AS assigned_date_key,
    s.fulfillment_status AS fulfillment_status,
    CAST(s.assigned_at AS DATETIME) AS assigned_at,
    CAST(s.completed_at AS DATETIME) AS completed_at
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.warehouse_orders` AS s
  WHERE s.warehouse_order_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.warehouse_order_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.warehouse_order_id = S.warehouse_order_id
WHEN MATCHED THEN
UPDATE SET
  order_id = S.order_id,
  warehouse_key = S.warehouse_key,
  assigned_date_key = S.assigned_date_key,
  fulfillment_status = S.fulfillment_status,
  assigned_at = S.assigned_at,
  completed_at = S.completed_at
WHEN NOT MATCHED THEN
INSERT (warehouse_order_id, order_id, warehouse_key, assigned_date_key, fulfillment_status, assigned_at, completed_at)
VALUES (S.warehouse_order_id, S.order_id, S.warehouse_key, S.assigned_date_key, S.fulfillment_status, S.assigned_at, S.completed_at);

-- One row per picking/packing operation; picker_id is cast to STRING and payload is safely parsed
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_picking_packing` AS T
USING (
  SELECT
    s.operation_id AS operation_id,
    s.warehouse_order_id AS warehouse_order_id,
    FARM_FINGERPRINT(CONCAT('product:', CAST(s.product_id AS STRING))) AS product_key,
    s.order_item_id AS order_item_id,
    CAST(FORMAT_DATE('%Y%m%d', DATE(s.operation_timestamp)) AS INT64) AS operation_date_key,
    CAST(s.picked_quantity AS INT64) AS picked_quantity,
    CAST(s.packed_quantity AS INT64) AS packed_quantity,
    CAST(s.picker_id AS STRING) AS picker_id,
    s.packing_status AS packing_status,
    CAST(s.operation_timestamp AS DATETIME) AS operation_timestamp,
    SAFE.PARSE_JSON(CAST(s.operation_payload AS STRING)) AS operation_payload
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.picking_packing` AS s
  WHERE s.operation_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.operation_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.operation_id = S.operation_id
WHEN MATCHED THEN
UPDATE SET
  warehouse_order_id = S.warehouse_order_id,
  product_key = S.product_key,
  order_item_id = S.order_item_id,
  operation_date_key = S.operation_date_key,
  picked_quantity = S.picked_quantity,
  packed_quantity = S.packed_quantity,
  picker_id = S.picker_id,
  packing_status = S.packing_status,
  operation_timestamp = S.operation_timestamp,
  operation_payload = S.operation_payload
WHEN NOT MATCHED THEN
INSERT (operation_id, warehouse_order_id, product_key, order_item_id, operation_date_key, picked_quantity, packed_quantity, picker_id, packing_status, operation_timestamp, operation_payload)
VALUES (S.operation_id, S.warehouse_order_id, S.product_key, S.order_item_id, S.operation_date_key, S.picked_quantity, S.packed_quantity, S.picker_id, S.packing_status, S.operation_timestamp, S.operation_payload);

-- ============================================================================
-- 07. LOGISTICS FACTS
-- ============================================================================
-- One row per warehouse shipment; warehouse order lookup supplies warehouse key
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_shipments` AS T
USING (
  SELECT
    s.shipment_id AS shipment_id,
    s.order_id AS order_id,
    s.warehouse_order_id AS warehouse_order_id,
    FARM_FINGERPRINT(CONCAT('warehouse:', CAST(wo.warehouse_id AS STRING))) AS warehouse_key,
    CAST(FORMAT_DATE('%Y%m%d', DATE(s.dispatch_date)) AS INT64) AS shipment_date_key,
    s.courier_partner AS courier_partner,
    s.tracking_number AS tracking_number,
    s.shipment_status AS shipment_status,
    CAST(s.dispatch_date AS DATETIME) AS dispatch_date,
    CAST(s.expected_delivery_date AS DATETIME) AS expected_delivery_date,
    CAST(s.actual_delivery_date AS DATETIME) AS actual_delivery_date,
    CAST(s.shipping_cost AS NUMERIC) AS shipping_cost
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.shipments` AS s LEFT JOIN (SELECT warehouse_order_id, warehouse_id FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.warehouse_orders` WHERE warehouse_order_id IS NOT NULL QUALIFY ROW_NUMBER() OVER (PARTITION BY warehouse_order_id ORDER BY updated_at DESC NULLS LAST, created_at DESC NULLS LAST) = 1) AS wo ON wo.warehouse_order_id = s.warehouse_order_id
  WHERE s.shipment_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.shipment_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.shipment_id = S.shipment_id
WHEN MATCHED THEN
UPDATE SET
  order_id = S.order_id,
  warehouse_order_id = S.warehouse_order_id,
  warehouse_key = S.warehouse_key,
  shipment_date_key = S.shipment_date_key,
  courier_partner = S.courier_partner,
  tracking_number = S.tracking_number,
  shipment_status = S.shipment_status,
  dispatch_date = S.dispatch_date,
  expected_delivery_date = S.expected_delivery_date,
  actual_delivery_date = S.actual_delivery_date,
  shipping_cost = S.shipping_cost
WHEN NOT MATCHED THEN
INSERT (shipment_id, order_id, warehouse_order_id, warehouse_key, shipment_date_key, courier_partner, tracking_number, shipment_status, dispatch_date, expected_delivery_date, actual_delivery_date, shipping_cost)
VALUES (S.shipment_id, S.order_id, S.warehouse_order_id, S.warehouse_key, S.shipment_date_key, S.courier_partner, S.tracking_number, S.shipment_status, S.dispatch_date, S.expected_delivery_date, S.actual_delivery_date, S.shipping_cost);

-- One row per shipment tracking event; invalid event_payload JSON becomes NULL
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_shipment_tracking_events` AS T
USING (
  SELECT
    s.tracking_event_id AS tracking_event_id,
    s.shipment_id AS shipment_id,
    CAST(FORMAT_DATE('%Y%m%d', DATE(s.event_timestamp)) AS INT64) AS event_date_key,
    s.tracking_number AS tracking_number,
    s.event_location AS event_location,
    s.event_status AS event_status,
    s.event_description AS event_description,
    CAST(s.event_timestamp AS DATETIME) AS event_timestamp,
    SAFE.PARSE_JSON(CAST(s.event_payload AS STRING)) AS event_payload
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.shipment_tracking_events` AS s
  WHERE s.tracking_event_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.tracking_event_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.tracking_event_id = S.tracking_event_id
WHEN MATCHED THEN
UPDATE SET
  shipment_id = S.shipment_id,
  event_date_key = S.event_date_key,
  tracking_number = S.tracking_number,
  event_location = S.event_location,
  event_status = S.event_status,
  event_description = S.event_description,
  event_timestamp = S.event_timestamp,
  event_payload = S.event_payload
WHEN NOT MATCHED THEN
INSERT (tracking_event_id, shipment_id, event_date_key, tracking_number, event_location, event_status, event_description, event_timestamp, event_payload)
VALUES (S.tracking_event_id, S.shipment_id, S.event_date_key, S.tracking_number, S.event_location, S.event_status, S.event_description, S.event_timestamp, S.event_payload);

-- One row per logistics shipment booking
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_logistics_shipments` AS T
USING (
  SELECT
    s.logistics_shipment_id AS logistics_shipment_id,
    s.shipment_id AS shipment_id,
    FARM_FINGERPRINT(CONCAT('logistics_partner:', CAST(s.partner_id AS STRING))) AS logistics_partner_key,
    CAST(FORMAT_DATE('%Y%m%d', DATE(s.booked_at)) AS INT64) AS booking_date_key,
    s.tracking_number AS tracking_number,
    s.shipment_status AS shipment_status,
    CAST(s.booked_at AS DATETIME) AS booked_at
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.logistics_shipments` AS s
  WHERE s.logistics_shipment_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.logistics_shipment_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.logistics_shipment_id = S.logistics_shipment_id
WHEN MATCHED THEN
UPDATE SET
  shipment_id = S.shipment_id,
  logistics_partner_key = S.logistics_partner_key,
  booking_date_key = S.booking_date_key,
  tracking_number = S.tracking_number,
  shipment_status = S.shipment_status,
  booked_at = S.booked_at
WHEN NOT MATCHED THEN
INSERT (logistics_shipment_id, shipment_id, logistics_partner_key, booking_date_key, tracking_number, shipment_status, booked_at)
VALUES (S.logistics_shipment_id, S.shipment_id, S.logistics_partner_key, S.booking_date_key, S.tracking_number, S.shipment_status, S.booked_at);

-- One row per delivery attempt; logistics shipment lookup supplies partner key
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_delivery_attempts` AS T
USING (
  SELECT
    s.attempt_id AS attempt_id,
    s.logistics_shipment_id AS logistics_shipment_id,
    FARM_FINGERPRINT(CONCAT('logistics_partner:', CAST(ls.partner_id AS STRING))) AS logistics_partner_key,
    CAST(FORMAT_DATE('%Y%m%d', DATE(s.attempt_date)) AS INT64) AS attempt_date_key,
    s.attempt_status AS attempt_status,
    CAST(s.attempt_date AS DATETIME) AS attempt_date,
    s.failure_reason AS failure_reason,
    s.recipient_relation AS recipient_relation
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.delivery_attempts` AS s LEFT JOIN (SELECT logistics_shipment_id, partner_id FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.logistics_shipments` WHERE logistics_shipment_id IS NOT NULL QUALIFY ROW_NUMBER() OVER (PARTITION BY logistics_shipment_id ORDER BY updated_at DESC NULLS LAST, created_at DESC NULLS LAST) = 1) AS ls ON ls.logistics_shipment_id = s.logistics_shipment_id
  WHERE s.attempt_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.attempt_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.attempt_id = S.attempt_id
WHEN MATCHED THEN
UPDATE SET
  logistics_shipment_id = S.logistics_shipment_id,
  logistics_partner_key = S.logistics_partner_key,
  attempt_date_key = S.attempt_date_key,
  attempt_status = S.attempt_status,
  attempt_date = S.attempt_date,
  failure_reason = S.failure_reason,
  recipient_relation = S.recipient_relation
WHEN NOT MATCHED THEN
INSERT (attempt_id, logistics_shipment_id, logistics_partner_key, attempt_date_key, attempt_status, attempt_date, failure_reason, recipient_relation)
VALUES (S.attempt_id, S.logistics_shipment_id, S.logistics_partner_key, S.attempt_date_key, S.attempt_status, S.attempt_date, S.failure_reason, S.recipient_relation);

-- One row per logistics invoice
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_logistics_invoices` AS T
USING (
  SELECT
    s.invoice_id AS invoice_id,
    FARM_FINGERPRINT(CONCAT('logistics_partner:', CAST(s.partner_id AS STRING))) AS logistics_partner_key,
    s.shipment_id AS shipment_id,
    CAST(FORMAT_DATE('%Y%m%d', DATE(s.invoice_date)) AS INT64) AS invoice_date_key,
    CAST(s.freight_amount AS NUMERIC) AS freight_amount,
    CAST(s.cod_fee AS NUMERIC) AS cod_fee,
    s.invoice_status AS invoice_status,
    CAST(s.invoice_date AS DATETIME) AS invoice_date
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.logistics_invoices` AS s
  WHERE s.invoice_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.invoice_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.invoice_id = S.invoice_id
WHEN MATCHED THEN
UPDATE SET
  logistics_partner_key = S.logistics_partner_key,
  shipment_id = S.shipment_id,
  invoice_date_key = S.invoice_date_key,
  freight_amount = S.freight_amount,
  cod_fee = S.cod_fee,
  invoice_status = S.invoice_status,
  invoice_date = S.invoice_date
WHEN NOT MATCHED THEN
INSERT (invoice_id, logistics_partner_key, shipment_id, invoice_date_key, freight_amount, cod_fee, invoice_status, invoice_date)
VALUES (S.invoice_id, S.logistics_partner_key, S.shipment_id, S.invoice_date_key, S.freight_amount, S.cod_fee, S.invoice_status, S.invoice_date);

-- ============================================================================
-- 08. COD AND REVERSE LOGISTICS FACTS
-- ============================================================================
-- Payment database COD collection record
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_cod_collection_records` AS T
USING (
  SELECT
    s.cod_id AS cod_id,
    s.order_id AS order_id,
    s.shipment_id AS shipment_id,
    CAST(FORMAT_DATE('%Y%m%d', DATE(s.collected_at)) AS INT64) AS collection_date_key,
    CAST(s.expected_amount AS NUMERIC) AS expected_amount,
    CAST(s.collected_amount AS NUMERIC) AS collected_amount,
    s.collection_status AS collection_status,
    CAST(s.collected_at AS DATETIME) AS collected_at
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.cod_collection_records` AS s
  WHERE s.cod_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.cod_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.cod_id = S.cod_id
WHEN MATCHED THEN
UPDATE SET
  order_id = S.order_id,
  shipment_id = S.shipment_id,
  collection_date_key = S.collection_date_key,
  expected_amount = S.expected_amount,
  collected_amount = S.collected_amount,
  collection_status = S.collection_status,
  collected_at = S.collected_at
WHEN NOT MATCHED THEN
INSERT (cod_id, order_id, shipment_id, collection_date_key, expected_amount, collected_amount, collection_status, collected_at)
VALUES (S.cod_id, S.order_id, S.shipment_id, S.collection_date_key, S.expected_amount, S.collected_amount, S.collection_status, S.collected_at);

-- Logistics database COD collections; retained separately from payment COD records
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_cod_collections` AS T
USING (
  SELECT
    s.collection_id AS collection_id,
    s.logistics_shipment_id AS logistics_shipment_id,
    s.order_id AS order_id,
    CAST(FORMAT_DATE('%Y%m%d', DATE(s.collected_at)) AS INT64) AS collection_date_key,
    CAST(s.expected_amount AS NUMERIC) AS expected_amount,
    CAST(s.collected_amount AS NUMERIC) AS collected_amount,
    s.collection_status AS collection_status,
    CAST(s.collected_at AS DATETIME) AS collected_at
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.cod_collections` AS s
  WHERE s.collection_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.collection_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.collection_id = S.collection_id
WHEN MATCHED THEN
UPDATE SET
  logistics_shipment_id = S.logistics_shipment_id,
  order_id = S.order_id,
  collection_date_key = S.collection_date_key,
  expected_amount = S.expected_amount,
  collected_amount = S.collected_amount,
  collection_status = S.collection_status,
  collected_at = S.collected_at
WHEN NOT MATCHED THEN
INSERT (collection_id, logistics_shipment_id, order_id, collection_date_key, expected_amount, collected_amount, collection_status, collected_at)
VALUES (S.collection_id, S.logistics_shipment_id, S.order_id, S.collection_date_key, S.expected_amount, S.collected_amount, S.collection_status, S.collected_at);

-- One row per COD remittance
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_cod_remittances` AS T
USING (
  SELECT
    s.remittance_id AS remittance_id,
    FARM_FINGERPRINT(CONCAT('logistics_partner:', CAST(s.partner_id AS STRING))) AS logistics_partner_key,
    s.collection_id AS collection_id,
    CAST(FORMAT_DATE('%Y%m%d', DATE(s.remittance_date)) AS INT64) AS remittance_date_key,
    CAST(s.remitted_amount AS NUMERIC) AS remitted_amount,
    CAST(s.remittance_date AS DATETIME) AS remittance_date,
    s.bank_reference AS bank_reference,
    s.remittance_status AS remittance_status
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.cod_remittances` AS s
  WHERE s.remittance_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.remittance_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.remittance_id = S.remittance_id
WHEN MATCHED THEN
UPDATE SET
  logistics_partner_key = S.logistics_partner_key,
  collection_id = S.collection_id,
  remittance_date_key = S.remittance_date_key,
  remitted_amount = S.remitted_amount,
  remittance_date = S.remittance_date,
  bank_reference = S.bank_reference,
  remittance_status = S.remittance_status
WHEN NOT MATCHED THEN
INSERT (remittance_id, logistics_partner_key, collection_id, remittance_date_key, remitted_amount, remittance_date, bank_reference, remittance_status)
VALUES (S.remittance_id, S.logistics_partner_key, S.collection_id, S.remittance_date_key, S.remitted_amount, S.remittance_date, S.bank_reference, S.remittance_status);

-- One row per reverse logistics operation
MERGE `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_reverse_logistics` AS T
USING (
  SELECT
    s.reverse_id AS reverse_id,
    s.order_id AS order_id,
    s.shipment_id AS shipment_id,
    FARM_FINGERPRINT(CONCAT('logistics_partner:', CAST(s.partner_id AS STRING))) AS logistics_partner_key,
    CAST(FORMAT_DATE('%Y%m%d', DATE(s.pickup_date)) AS INT64) AS reverse_date_key,
    s.return_type AS return_type,
    s.pickup_status AS pickup_status,
    CAST(s.pickup_date AS DATETIME) AS pickup_date,
    CAST(s.received_date AS DATETIME) AS received_date
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.reverse_logistics` AS s
  WHERE s.reverse_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY s.reverse_id
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC NULLS LAST
  ) = 1
) AS S
ON T.reverse_id = S.reverse_id
WHEN MATCHED THEN
UPDATE SET
  order_id = S.order_id,
  shipment_id = S.shipment_id,
  logistics_partner_key = S.logistics_partner_key,
  reverse_date_key = S.reverse_date_key,
  return_type = S.return_type,
  pickup_status = S.pickup_status,
  pickup_date = S.pickup_date,
  received_date = S.received_date
WHEN NOT MATCHED THEN
INSERT (reverse_id, order_id, shipment_id, logistics_partner_key, reverse_date_key, return_type, pickup_status, pickup_date, received_date)
VALUES (S.reverse_id, S.order_id, S.shipment_id, S.logistics_partner_key, S.reverse_date_key, S.return_type, S.pickup_status, S.pickup_date, S.received_date);

-- ============================================================================
-- 09. VALIDATION
-- ============================================================================
-- Gold table inventory. Expected table count: 38.
SELECT table_name, table_type
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.INFORMATION_SCHEMA.TABLES`
WHERE table_type = 'BASE TABLE'
ORDER BY table_name;

SELECT COUNT(*) AS gold_table_count
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.INFORMATION_SCHEMA.TABLES`
WHERE table_type = 'BASE TABLE';

-- Sample checks after the MERGEs:
SELECT 'fact_orders' AS table_name, COUNT(*) AS row_count
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_orders`
UNION ALL
SELECT 'fact_order_items', COUNT(*)
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_order_items`
UNION ALL
SELECT 'fact_payment_transactions', COUNT(*)
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_payment_transactions`
UNION ALL
SELECT 'fact_seller_settlement_batches', COUNT(*)
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_seller_settlement_batches`
UNION ALL
SELECT 'fact_shipments', COUNT(*)
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_shipments`
UNION ALL
SELECT 'fact_cod_collections', COUNT(*)
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_cod_collections`;

-- Dimension keys are deterministic FARM_FINGERPRINT values derived from the
-- corresponding business IDs; the natural business IDs remain in dimension tables.
