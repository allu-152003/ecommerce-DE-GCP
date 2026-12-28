-- ================================================================
-- E-COMMERCE GOLD LAYER: 38 TABLES (12 dimensions/bridge + 26 facts)
-- Project : project-d4c8338f-55fd-48a5-813
-- Dataset : ecommerce_gold
-- Region  : asia-south1
--
-- PURPOSE:
-- Creates EMPTY Gold table structures only. It does not load data.
-- Safe to rerun: CREATE TABLE IF NOT EXISTS.
--
-- IMPORTANT:
-- 1) This script does NOT create another dataset.
-- 2) It does NOT create/alter ecommerce_external.
-- 3) It does NOT insert or merge data from Silver.
-- 4) Confirm the dataset already exists in asia-south1.
-- ================================================================

-- -------------------------
-- DIMENSIONS + BRIDGE (12)
-- -------------------------

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_date` (
  date_key INT64 NOT NULL,
  full_date DATE,
  day INT64,
  month INT64,
  month_name STRING,
  quarter INT64,
  year INT64,
  week_of_year INT64,
  day_name STRING,
  is_weekend BOOL
);

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_customer` (
  customer_key INT64,
  customer_id INT64,
  first_name STRING,
  last_name STRING,
  email STRING,
  phone STRING,
  registration_date DATETIME,
  customer_status STRING,
  data_quality_flag STRING,
  created_at TIMESTAMP,
  updated_at TIMESTAMP
)
CLUSTER BY customer_id;

ALTER TABLE
  `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_customer`
ADD COLUMN IF NOT EXISTS full_name STRING;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_customer_address` (
  address_key INT64,
  address_id INT64,
  customer_id INT64,
  address_line STRING,
  city STRING,
  state STRING,
  postal_code STRING,
  is_default BOOL,
  created_at TIMESTAMP
)
CLUSTER BY customer_id, city;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_product` (
  product_key INT64,
  product_id INT64,
  product_name STRING,
  brand STRING,
  category_id INT64,
  category_name STRING,
  created_at TIMESTAMP,
  updated_at TIMESTAMP
)
CLUSTER BY product_id, category_id;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_category` (
  category_key INT64,
  category_id INT64,
  category_name STRING,
  parent_category_id INT64
)
CLUSTER BY category_id, parent_category_id;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_seller` (
  seller_key INT64,
  seller_id INT64,
  seller_name STRING,
  business_email STRING,
  gst_number STRING,
  seller_status STRING,
  registration_date DATETIME,
  created_at TIMESTAMP,
  updated_at TIMESTAMP
)
CLUSTER BY seller_id, seller_status;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_marketplace` (
  marketplace_key INT64,
  marketplace_id INT64,
  marketplace_name STRING,
  country STRING
)
CLUSTER BY marketplace_id;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_warehouse` (
  warehouse_key INT64,
  warehouse_id INT64,
  warehouse_name STRING,
  city STRING,
  state STRING,
  warehouse_type STRING,
  warehouse_status STRING
)
CLUSTER BY warehouse_id, city;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_logistics_partner` (
  logistics_partner_key INT64,
  partner_id INT64,
  partner_name STRING,
  partner_type STRING,
  partner_status STRING
)
CLUSTER BY partner_id;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_payment_method` (
  payment_method_key INT64,
  payment_method_id INT64,
  method_type STRING,
  provider STRING,
  is_active BOOL
)
CLUSTER BY payment_method_id, provider;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_fund_account` (
  fund_account_key INT64,
  fund_account_id INT64,
  account_name STRING,
  account_type STRING,
  bank_name STRING,
  account_mask STRING
)
CLUSTER BY fund_account_id;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.bridge_seller_listing` (
  listing_id INT64,
  seller_key INT64,
  product_key INT64,
  marketplace_key INT64,
  selling_price NUMERIC,
  seller_cost_price NUMERIC,
  listing_status STRING,
  created_at TIMESTAMP
)
CLUSTER BY seller_key, product_key, marketplace_key;

-- -------------------------
-- SALES + ORDER FACTS (4)
-- -------------------------

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_orders` (
  order_id INT64,
  customer_key INT64,
  marketplace_key INT64,
  address_key INT64,
  order_date_key INT64,
  order_datetime DATETIME,
  order_status STRING,
  payment_mode STRING,
  payment_status STRING,
  total_amount NUMERIC,
  actual_delivery_date DATETIME,
  replacement_window_expiry_date DATETIME,
  data_quality_flag STRING,
  created_at TIMESTAMP
)
PARTITION BY DATE(order_datetime)
CLUSTER BY marketplace_key, customer_key;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_order_items` (
  order_item_id INT64,
  order_id INT64,
  customer_key INT64,
  product_key INT64,
  seller_key INT64,
  marketplace_key INT64,
  listing_id INT64,
  order_date_key INT64,
  quantity INT64,
  unit_price NUMERIC,
  line_total NUMERIC,
  seller_cost_total NUMERIC,
  gross_profit NUMERIC,
  created_at TIMESTAMP
)
PARTITION BY DATE(created_at)
CLUSTER BY seller_key, product_key, marketplace_key;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_order_status_events` (
  history_id INT64,
  order_id INT64,
  status_date_key INT64,
  new_status STRING,
  changed_at DATETIME,
  remarks STRING
)
PARTITION BY DATE(changed_at)
CLUSTER BY order_id, new_status;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_return_requests` (
  request_id INT64,
  order_id INT64,
  order_item_id INT64,
  customer_key INT64,
  product_key INT64,
  request_date_key INT64,
  request_type STRING,
  reason STRING,
  request_status STRING,
  requested_at DATETIME
)
PARTITION BY DATE(requested_at)
CLUSTER BY product_key, request_type;

-- -------------------------
-- PAYMENT + RECONCILIATION FACTS (6)
-- -------------------------

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_payment_transactions` (
  payment_id INT64,
  order_id INT64,
  customer_key INT64,
  payment_date_key INT64,
  gateway_name STRING,
  gateway_transaction_id STRING,
  utr_no STRING,
  transaction_amount NUMERIC,
  transaction_status STRING,
  payment_mode STRING,
  transaction_date DATETIME,
  data_quality_flag STRING
)
PARTITION BY DATE(transaction_date)
CLUSTER BY order_id, gateway_name;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_payment_attempts` (
  attempt_id INT64,
  payment_id INT64,
  order_id INT64,
  attempt_date_key INT64,
  attempt_number INT64,
  gateway_name STRING,
  attempt_amount NUMERIC,
  attempt_status STRING,
  attempted_at DATETIME
)
PARTITION BY DATE(attempted_at)
CLUSTER BY order_id, gateway_name;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_refunds` (
  refund_id INT64,
  payment_id INT64,
  order_id INT64,
  refund_date_key INT64,
  refund_amount NUMERIC,
  refund_reason STRING,
  refund_status STRING,
  initiated_at DATETIME
)
PARTITION BY DATE(initiated_at)
CLUSTER BY order_id, refund_status;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_bank_statement_lines` (
  statement_line_id INT64,
  statement_id INT64,
  fund_account_key INT64,
  transaction_date_key INT64,
  bank_reference_number STRING,
  transaction_reference STRING,
  credit_amount NUMERIC,
  debit_amount NUMERIC,
  transaction_date DATETIME,
  description STRING
)
PARTITION BY DATE(transaction_date)
CLUSTER BY fund_account_key, bank_reference_number;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_fund_account_transactions` (
  fund_transaction_id INT64,
  fund_account_key INT64,
  order_id INT64,
  transaction_date_key INT64,
  transaction_type STRING,
  transaction_amount NUMERIC,
  credit_debit STRING,
  transaction_date DATETIME,
  reference_number STRING
)
PARTITION BY DATE(transaction_date)
CLUSTER BY fund_account_key, order_id;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_rcn_records` (
  rcn_id INT64,
  order_id INT64,
  payment_id INT64,
  rcn_reference_number STRING,
  rcn_source STRING,
  expected_amount NUMERIC,
  rcn_amount NUMERIC,
  rcn_status STRING,
  created_at DATETIME
)
PARTITION BY DATE(created_at)
CLUSTER BY order_id, rcn_status;

-- -------------------------
-- SELLER SETTLEMENT FACTS (3)
-- -------------------------

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_seller_settlement_batches` (
  settlement_id INT64,
  seller_key INT64,
  marketplace_key INT64,
  settlement_date_key INT64,
  settlement_period_start DATE,
  settlement_period_end DATE,
  gross_amount NUMERIC,
  commission_amount NUMERIC,
  fee_amount NUMERIC,
  tax_deduction_amount NUMERIC,
  refund_adjustment NUMERIC,
  net_payable NUMERIC,
  settlement_status STRING,
  created_at DATETIME
)
PARTITION BY settlement_period_end
CLUSTER BY seller_key, marketplace_key;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_seller_settlement_lines` (
  settlement_line_id INT64,
  settlement_id INT64,
  seller_key INT64,
  marketplace_key INT64,
  order_id INT64,
  order_item_id INT64,
  gross_sales_amount NUMERIC,
  commission_amount NUMERIC,
  other_fees NUMERIC,
  tax_deductions NUMERIC,
  refund_adjustment NUMERIC,
  expected_payable NUMERIC,
  line_status STRING,
  created_at DATETIME
)
PARTITION BY DATE(created_at)
CLUSTER BY seller_key, settlement_id;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_seller_payouts` (
  payout_id INT64,
  settlement_id INT64,
  seller_key INT64,
  payout_date_key INT64,
  payout_reference STRING,
  payout_amount NUMERIC,
  payout_status STRING,
  payout_date DATETIME
)
PARTITION BY DATE(payout_date)
CLUSTER BY seller_key, settlement_id;

-- -------------------------
-- INVENTORY + WAREHOUSE FACTS (4)
-- -------------------------

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_inventory_current` (
  inventory_id INT64,
  warehouse_key INT64,
  product_key INT64,
  available_quantity INT64,
  reserved_quantity INT64,
  damaged_quantity INT64,
  total_quantity INT64,
  last_updated DATETIME
)
CLUSTER BY warehouse_key, product_key;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_inventory_movements` (
  movement_id INT64,
  warehouse_key INT64,
  product_key INT64,
  order_id INT64,
  movement_date_key INT64,
  movement_type STRING,
  quantity INT64,
  reference_number STRING,
  movement_timestamp DATETIME,
  event_payload JSON
)
PARTITION BY DATE(movement_timestamp)
CLUSTER BY warehouse_key, product_key;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_warehouse_orders` (
  warehouse_order_id INT64,
  order_id INT64,
  warehouse_key INT64,
  assigned_date_key INT64,
  fulfillment_status STRING,
  assigned_at DATETIME,
  completed_at DATETIME
)
PARTITION BY DATE(assigned_at)
CLUSTER BY warehouse_key, fulfillment_status;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_picking_packing` (
  operation_id INT64,
  warehouse_order_id INT64,
  product_key INT64,
  order_item_id INT64,
  operation_date_key INT64,
  picked_quantity INT64,
  packed_quantity INT64,
  picker_id STRING,
  packing_status STRING,
  operation_timestamp DATETIME,
  operation_payload JSON
)
PARTITION BY DATE(operation_timestamp)
CLUSTER BY warehouse_order_id, product_key;

-- -------------------------
-- LOGISTICS FACTS (5)
-- -------------------------

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_shipments` (
  shipment_id INT64,
  order_id INT64,
  warehouse_order_id INT64,
  warehouse_key INT64,
  shipment_date_key INT64,
  courier_partner STRING,
  tracking_number STRING,
  shipment_status STRING,
  dispatch_date DATETIME,
  expected_delivery_date DATETIME,
  actual_delivery_date DATETIME,
  shipping_cost NUMERIC
)
PARTITION BY DATE(dispatch_date)
CLUSTER BY order_id, shipment_status;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_shipment_tracking_events` (
  tracking_event_id INT64,
  shipment_id INT64,
  event_date_key INT64,
  tracking_number STRING,
  event_location STRING,
  event_status STRING,
  event_description STRING,
  event_timestamp DATETIME,
  event_payload JSON
)
PARTITION BY DATE(event_timestamp)
CLUSTER BY shipment_id, event_status;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_logistics_shipments` (
  logistics_shipment_id INT64,
  shipment_id INT64,
  logistics_partner_key INT64,
  booking_date_key INT64,
  tracking_number STRING,
  shipment_status STRING,
  booked_at DATETIME
)
PARTITION BY DATE(booked_at)
CLUSTER BY logistics_partner_key, shipment_id;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_delivery_attempts` (
  attempt_id INT64,
  logistics_shipment_id INT64,
  logistics_partner_key INT64,
  attempt_date_key INT64,
  attempt_status STRING,
  attempt_date DATETIME,
  failure_reason STRING,
  recipient_relation STRING
)
PARTITION BY DATE(attempt_date)
CLUSTER BY logistics_partner_key, attempt_status;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_logistics_invoices` (
  invoice_id INT64,
  logistics_partner_key INT64,
  shipment_id INT64,
  invoice_date_key INT64,
  freight_amount NUMERIC,
  cod_fee NUMERIC,
  invoice_status STRING,
  invoice_date DATETIME
)
PARTITION BY DATE(invoice_date)
CLUSTER BY logistics_partner_key, invoice_status;

-- -------------------------
-- COD FACTS (3)
-- -------------------------

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_cod_collection_records` (
  cod_id INT64,
  order_id INT64,
  shipment_id INT64,
  collection_date_key INT64,
  expected_amount NUMERIC,
  collected_amount NUMERIC,
  collection_status STRING,
  collected_at DATETIME
)
PARTITION BY DATE(collected_at)
CLUSTER BY order_id, collection_status;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_cod_collections` (
  collection_id INT64,
  logistics_shipment_id INT64,
  order_id INT64,
  collection_date_key INT64,
  expected_amount NUMERIC,
  collected_amount NUMERIC,
  collection_status STRING,
  collected_at DATETIME,
  data_quality_flag STRING
)
PARTITION BY DATE(collected_at)
CLUSTER BY order_id, collection_status;

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_cod_remittances` (
  remittance_id INT64,
  logistics_partner_key INT64,
  collection_id INT64,
  remittance_date_key INT64,
  remitted_amount NUMERIC,
  remittance_date DATETIME,
  bank_reference STRING,
  remittance_status STRING
)
PARTITION BY DATE(remittance_date)
CLUSTER BY logistics_partner_key, collection_id;

-- -------------------------
-- RETURNS + REVERSE LOGISTICS (1)
-- -------------------------

CREATE TABLE IF NOT EXISTS `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_reverse_logistics` (
  reverse_id INT64,
  order_id INT64,
  shipment_id INT64,
  logistics_partner_key INT64,
  reverse_date_key INT64,
  return_type STRING,
  pickup_status STRING,
  pickup_date DATETIME,
  received_date DATETIME
)
PARTITION BY DATE(pickup_date)
CLUSTER BY order_id, logistics_partner_key;

-- -------------------------
-- VALIDATION: EXPECTED TABLE COUNT = 38
-- -------------------------

SELECT
  COUNT(*) AS gold_table_count
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.INFORMATION_SCHEMA.TABLES`
WHERE table_type = 'BASE TABLE';

SELECT
  table_name,
  table_type
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.INFORMATION_SCHEMA.TABLES`
WHERE table_type = 'BASE TABLE'
ORDER BY table_name;

-- Expected: 38 tables from this script.
-- Existing tables are not overwritten because every statement uses
-- CREATE TABLE IF NOT EXISTS.
