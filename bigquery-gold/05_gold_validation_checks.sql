-- Post-load validation for the BigQuery Gold layer.
-- Run after 03_initial_load_and_incremental_merge.sql.
-- Expected table counts: 40 external tables and 38 native Gold tables.

SELECT 'ecommerce_external' AS dataset_name, COUNT(*) AS actual_tables,
       40 AS expected_tables
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.INFORMATION_SCHEMA.TABLES`
WHERE table_type = 'EXTERNAL'
UNION ALL
SELECT 'ecommerce_gold', COUNT(*), 38
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.INFORMATION_SCHEMA.TABLES`
WHERE table_type = 'BASE TABLE';

-- Check that every expected external table is present (edit list only if model changes).
WITH expected AS (
  SELECT table_name
  FROM UNNEST([
    'marketplaces','sellers','customers','customer_addresses','categories',
    'products','seller_listings','orders','order_items','order_status_history',
    'replacement_return_requests','payment_methods','payment_transactions',
    'payment_attempts','cod_collection_records','fund_accounts',
    'fund_account_transactions','rcn_records','bank_statement_headers',
    'bank_statement_lines','refunds','commission_rules','seller_settlement_batches',
    'seller_settlement_lines','seller_payout_transactions','warehouses',
    'inventory','inventory_movements','warehouse_orders','picking_packing',
    'shipments','shipment_tracking_events','logistics_partners',
    'partner_service_areas','logistics_shipments','delivery_attempts',
    'cod_collections','cod_remittances','reverse_logistics','logistics_invoices'
  ]) AS table_name
),
actual AS (
  SELECT table_name
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_external.INFORMATION_SCHEMA.TABLES`
  WHERE table_type = 'EXTERNAL'
)
SELECT e.table_name,
       IF(a.table_name IS NULL, 'MISSING', 'PRESENT') AS validation_status
FROM expected e
LEFT JOIN actual a USING (table_name)
ORDER BY e.table_name;

-- Key relationship check: order items without a matching order header.
SELECT COUNT(*) AS order_items_without_order
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_order_items` i
LEFT JOIN `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_orders` o
  ON o.order_id = i.order_id
WHERE o.order_id IS NULL;

-- Key relationship check: payments without a matching order.
SELECT COUNT(*) AS payments_without_order
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_payment_transactions` p
LEFT JOIN `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_orders` o
  ON o.order_id = p.order_id
WHERE o.order_id IS NULL;

-- Primary-key duplicate checks for common fact grains.
SELECT 'fact_orders' AS table_name, COUNT(*) - COUNT(DISTINCT order_id) AS duplicate_keys
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_orders`
UNION ALL
SELECT 'fact_order_items', COUNT(*) - COUNT(DISTINCT order_item_id)
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_order_items`
UNION ALL
SELECT 'fact_payment_transactions', COUNT(*) - COUNT(DISTINCT payment_id)
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_payment_transactions`
UNION ALL
SELECT 'fact_refunds', COUNT(*) - COUNT(DISTINCT refund_id)
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_refunds`;
