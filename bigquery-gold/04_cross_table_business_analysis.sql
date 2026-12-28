-- ============================================================================
-- E-COMMERCE GOLD: CROSS-TABLE BUSINESS ANALYSIS QUERIES
-- Project : project-d4c8338f-55fd-48a5-813
-- Dataset : ecommerce_gold
-- Purpose : reusable analytical queries for business reconciliation and
--           Metabase questions/dashboards.
--
-- IMPORTANT:
-- 1) Run after 03_initial_load_and_incremental_merge.sql completes.
-- 2) These are SELECT queries; they do not modify Gold tables.
-- 3) Status values can vary by generator/source. Review the actual distinct
--    status values before relying on SUCCESS / DELIVERED / CANCELLED filters.
-- 4) Amounts are reported in the source currency (the project uses INR).
-- 5) For Metabase, save each query as a question and add dashboard filters.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- Q01. Marketplace sales and order performance by month
-- Business question: Which marketplace generates the most orders and sales?
-- Tables: fact_orders, fact_order_items, dim_marketplace, dim_date
-- ----------------------------------------------------------------------------
WITH order_item_sales AS (
  SELECT
    order_id,
    marketplace_key,
    order_date_key,
    SUM(line_total) AS item_sales,
    SUM(gross_profit) AS item_gross_profit,
    SUM(quantity) AS units_sold
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_order_items`
  GROUP BY order_id, marketplace_key, order_date_key
)
SELECT
  d.year,
  d.month,
  d.month_name,
  m.marketplace_name,
  COUNT(DISTINCT o.order_id) AS order_count,
  SUM(o.total_amount) AS order_header_amount,
  SUM(s.item_sales) AS item_sales_amount,
  SUM(s.units_sold) AS units_sold,
  SUM(s.item_gross_profit) AS item_gross_profit
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_orders` o
LEFT JOIN order_item_sales s ON s.order_id = o.order_id
LEFT JOIN `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_marketplace` m
  ON m.marketplace_key = o.marketplace_key
LEFT JOIN `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_date` d
  ON d.date_key = o.order_date_key
GROUP BY d.year, d.month, d.month_name, m.marketplace_name
ORDER BY d.year, d.month, order_header_amount DESC;

-- ----------------------------------------------------------------------------
-- Q02. Product/category sales and gross profit
-- Business question: Which categories and products drive revenue and margin?
-- Tables: fact_order_items, dim_product, dim_category
-- ----------------------------------------------------------------------------
SELECT
  c.category_name,
  p.product_name,
  p.brand,
  SUM(f.quantity) AS units_sold,
  SUM(f.line_total) AS sales_amount,
  SUM(f.seller_cost_total) AS seller_cost_amount,
  SUM(f.gross_profit) AS gross_profit,
  SAFE_DIVIDE(SUM(f.gross_profit), SUM(f.line_total)) * 100 AS gross_margin_pct
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_order_items` f
LEFT JOIN `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_product` p
  ON p.product_key = f.product_key
LEFT JOIN `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_category` c
  ON c.category_id = p.category_id
GROUP BY c.category_name, p.product_name, p.brand
ORDER BY sales_amount DESC;

-- ----------------------------------------------------------------------------
-- Q03. Seller profitability
-- Business question: What sales, cost and gross profit does each seller make?
-- Tables: fact_order_items, dim_seller
-- ----------------------------------------------------------------------------
SELECT
  s.seller_id,
  s.seller_name,
  s.seller_status,
  COUNT(DISTINCT f.order_id) AS orders_with_seller_items,
  COUNT(*) AS order_item_count,
  SUM(f.quantity) AS units_sold,
  SUM(f.line_total) AS gross_sales,
  SUM(f.seller_cost_total) AS seller_cost,
  SUM(f.gross_profit) AS gross_profit,
  SAFE_DIVIDE(SUM(f.gross_profit), SUM(f.line_total)) * 100 AS gross_margin_pct
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_order_items` f
LEFT JOIN `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_seller` s
  ON s.seller_key = f.seller_key
GROUP BY s.seller_id, s.seller_name, s.seller_status
ORDER BY gross_profit DESC;

-- ----------------------------------------------------------------------------
-- Q04. Order vs successful payment reconciliation
-- Business question: Are customer order totals matched by captured payments?
-- Tables: fact_orders, fact_payment_transactions
-- NOTE: Confirm the successful status labels in your generated data.
-- ----------------------------------------------------------------------------
WITH payments AS (
  SELECT
    order_id,
    SUM(transaction_amount) AS all_payment_amount,
    SUM(IF(UPPER(transaction_status) IN
      ('SUCCESS', 'SUCCESSFUL', 'CAPTURED', 'COMPLETED'),
      transaction_amount, 0)) AS successful_payment_amount,
    COUNT(*) AS payment_transaction_count,
    STRING_AGG(DISTINCT transaction_status, ', ') AS payment_statuses
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_payment_transactions`
  GROUP BY order_id
)
SELECT
  o.order_id,
  o.order_status,
  o.payment_mode,
  o.payment_status AS order_payment_status,
  o.total_amount AS order_amount,
  COALESCE(p.all_payment_amount, 0) AS all_payment_amount,
  COALESCE(p.successful_payment_amount, 0) AS successful_payment_amount,
  o.total_amount - COALESCE(p.successful_payment_amount, 0) AS payment_difference,
  p.payment_transaction_count,
  p.payment_statuses,
  CASE
    WHEN p.order_id IS NULL THEN 'NO_PAYMENT_RECORD'
    WHEN ABS(o.total_amount - COALESCE(p.successful_payment_amount, 0)) < 0.01
      THEN 'MATCHED'
    WHEN COALESCE(p.successful_payment_amount, 0) < o.total_amount
      THEN 'UNDERPAID_OR_PENDING'
    ELSE 'OVERPAID_OR_DUPLICATE'
  END AS reconciliation_result
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_orders` o
LEFT JOIN payments p ON p.order_id = o.order_id
ORDER BY ABS(payment_difference) DESC;

-- ----------------------------------------------------------------------------
-- Q05. Refund exposure by marketplace and status
-- Business question: How much money is being refunded, and which statuses
--                    are pending, completed or failed?
-- Tables: fact_refunds, fact_orders, dim_marketplace
-- ----------------------------------------------------------------------------
SELECT
  m.marketplace_name,
  r.refund_status,
  r.refund_reason,
  COUNT(DISTINCT r.refund_id) AS refund_count,
  SUM(r.refund_amount) AS refund_amount
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_refunds` r
LEFT JOIN `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_orders` o
  ON o.order_id = r.order_id
LEFT JOIN `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_marketplace` m
  ON m.marketplace_key = o.marketplace_key
GROUP BY m.marketplace_name, r.refund_status, r.refund_reason
ORDER BY refund_amount DESC;

-- ----------------------------------------------------------------------------
-- Q06. COD collection vs remittance reconciliation
-- Business question: Has the COD amount collected by logistics been remitted?
-- Tables: fact_cod_collections, fact_cod_remittances, fact_logistics_shipments,
--         dim_logistics_partner
-- ----------------------------------------------------------------------------
WITH remittances AS (
  SELECT
    collection_id,
    SUM(remitted_amount) AS total_remitted,
    COUNT(*) AS remittance_count,
    STRING_AGG(DISTINCT remittance_status, ', ') AS remittance_statuses
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_cod_remittances`
  GROUP BY collection_id
)
SELECT
  c.collection_id,
  c.order_id,
  c.collection_status,
  c.expected_amount,
  c.collected_amount,
  COALESCE(r.total_remitted, 0) AS total_remitted,
  c.collected_amount - COALESCE(r.total_remitted, 0) AS pending_to_remit,
  r.remittance_count,
  r.remittance_statuses,
  CASE
    WHEN r.collection_id IS NULL THEN 'NOT_REMITTED'
    WHEN ABS(c.collected_amount - r.total_remitted) < 0.01 THEN 'FULLY_REMITTED'
    WHEN r.total_remitted < c.collected_amount THEN 'PARTIALLY_REMITTED'
    ELSE 'REMITTANCE_EXCEEDS_COLLECTION'
  END AS remittance_reconciliation
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_cod_collections` c
LEFT JOIN remittances r ON r.collection_id = c.collection_id
ORDER BY ABS(pending_to_remit) DESC;

-- ----------------------------------------------------------------------------
-- Q07. Seller settlement vs payout reconciliation
-- Business question: Does the payout equal the expected seller settlement?
-- Tables: fact_seller_settlement_batches, fact_seller_payouts, dim_seller,
--         dim_marketplace
-- ----------------------------------------------------------------------------
WITH payout AS (
  SELECT
    settlement_id,
    SUM(payout_amount) AS total_paid,
    COUNT(*) AS payout_count,
    STRING_AGG(DISTINCT payout_status, ', ') AS payout_statuses
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_seller_payouts`
  GROUP BY settlement_id
)
SELECT
  b.settlement_id,
  s.seller_name,
  m.marketplace_name,
  b.settlement_status,
  b.gross_amount,
  b.commission_amount,
  b.fee_amount,
  b.tax_deduction_amount,
  b.refund_adjustment,
  b.net_payable,
  COALESCE(p.total_paid, 0) AS total_paid,
  b.net_payable - COALESCE(p.total_paid, 0) AS unpaid_or_overpaid_amount,
  p.payout_count,
  p.payout_statuses
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_seller_settlement_batches` b
LEFT JOIN payout p ON p.settlement_id = b.settlement_id
LEFT JOIN `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_seller` s
  ON s.seller_key = b.seller_key
LEFT JOIN `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_marketplace` m
  ON m.marketplace_key = b.marketplace_key
ORDER BY ABS(unpaid_or_overpaid_amount) DESC;

-- ----------------------------------------------------------------------------
-- Q08. Delivery SLA and logistics partner performance
-- Business question: Which logistics partners deliver late or have failed
--                    delivery attempts?
-- Tables: fact_shipments, fact_logistics_shipments, fact_delivery_attempts,
--         dim_logistics_partner
-- ----------------------------------------------------------------------------
WITH attempts AS (
  SELECT
    logistics_shipment_id,
    COUNT(*) AS delivery_attempt_count,
    COUNTIF(UPPER(attempt_status) IN ('FAILED', 'FAILURE', 'UNSUCCESSFUL'))
      AS failed_attempt_count
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_delivery_attempts`
  GROUP BY logistics_shipment_id
)
SELECT
  p.partner_name,
  COUNT(DISTINCT s.shipment_id) AS shipment_count,
  COUNTIF(s.actual_delivery_date IS NOT NULL) AS delivered_shipments,
  COUNTIF(s.actual_delivery_date > s.expected_delivery_date) AS late_shipments,
  AVG(IF(s.actual_delivery_date IS NOT NULL,
    DATETIME_DIFF(s.actual_delivery_date, s.dispatch_date, HOUR), NULL))
    AS avg_dispatch_to_delivery_hours,
  SUM(COALESCE(a.delivery_attempt_count, 0)) AS delivery_attempts,
  SUM(COALESCE(a.failed_attempt_count, 0)) AS failed_delivery_attempts
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_shipments` s
LEFT JOIN `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_logistics_shipments` ls
  ON ls.shipment_id = s.shipment_id
LEFT JOIN `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_logistics_partner` p
  ON p.logistics_partner_key = ls.logistics_partner_key
LEFT JOIN attempts a ON a.logistics_shipment_id = ls.logistics_shipment_id
GROUP BY p.partner_name
ORDER BY late_shipments DESC, shipment_count DESC;

-- ----------------------------------------------------------------------------
-- Q09. Current inventory and stock risk
-- Business question: Which products/warehouses have low available stock or
--                    damaged stock?
-- Tables: fact_inventory_current, dim_product, dim_warehouse
-- ----------------------------------------------------------------------------
SELECT
  w.warehouse_name,
  w.city,
  p.product_id,
  p.product_name,
  p.brand,
  i.available_quantity,
  i.reserved_quantity,
  i.damaged_quantity,
  i.total_quantity,
  i.last_updated,
  CASE
    WHEN i.available_quantity <= 0 THEN 'OUT_OF_STOCK'
    WHEN i.available_quantity <= 10 THEN 'LOW_STOCK'
    WHEN i.damaged_quantity > 0 THEN 'DAMAGED_STOCK_PRESENT'
    ELSE 'HEALTHY'
  END AS stock_health
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_inventory_current` i
LEFT JOIN `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_product` p
  ON p.product_key = i.product_key
LEFT JOIN `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_warehouse` w
  ON w.warehouse_key = i.warehouse_key
ORDER BY i.available_quantity, i.damaged_quantity DESC;

-- ----------------------------------------------------------------------------
-- Q10. Return/replacement rate by product category
-- Business question: Which categories have the highest return/replacement rate?
-- Tables: fact_order_items, fact_return_requests, dim_product, dim_category
-- ----------------------------------------------------------------------------
WITH sold AS (
  SELECT
    product_key,
    COUNT(DISTINCT order_item_id) AS sold_order_items,
    SUM(quantity) AS units_sold,
    SUM(line_total) AS sales_amount
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_order_items`
  GROUP BY product_key
),
returned AS (
  SELECT
    product_key,
    COUNT(DISTINCT request_id) AS return_request_count
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_return_requests`
  GROUP BY product_key
)
SELECT
  c.category_name,
  p.product_name,
  SUM(s.sold_order_items) AS sold_order_items,
  SUM(COALESCE(r.return_request_count, 0)) AS return_requests,
  SAFE_DIVIDE(SUM(COALESCE(r.return_request_count, 0)),
              SUM(s.sold_order_items)) * 100 AS return_request_rate_pct,
  SUM(s.units_sold) AS units_sold,
  SUM(s.sales_amount) AS sales_amount
FROM sold s
LEFT JOIN returned r ON r.product_key = s.product_key
LEFT JOIN `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_product` p
  ON p.product_key = s.product_key
LEFT JOIN `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_category` c
  ON c.category_id = p.category_id
GROUP BY c.category_name, p.product_name
ORDER BY return_request_rate_pct DESC;

-- ----------------------------------------------------------------------------
-- Q11. RCN reconciliation variance
-- Business question: What amount is expected vs reconciled, and which records
--                    remain mismatched?
-- Tables: fact_rcn_records, fact_orders, fact_payment_transactions
-- ----------------------------------------------------------------------------
SELECT
  r.rcn_source,
  r.rcn_status,
  COUNT(*) AS rcn_record_count,
  SUM(r.expected_amount) AS expected_amount,
  SUM(r.rcn_amount) AS reconciled_amount,
  SUM(r.expected_amount - r.rcn_amount) AS total_variance,
  COUNTIF(ABS(r.expected_amount - r.rcn_amount) >= 0.01) AS variance_record_count
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_rcn_records` r
GROUP BY r.rcn_source, r.rcn_status
ORDER BY ABS(total_variance) DESC;

-- ----------------------------------------------------------------------------
-- Q12. Order lifecycle funnel
-- Business question: How many orders are in each lifecycle status?
-- Tables: fact_orders, fact_order_status_events, dim_marketplace
-- ----------------------------------------------------------------------------
SELECT
  m.marketplace_name,
  o.order_status,
  o.payment_status,
  COUNT(DISTINCT o.order_id) AS order_count,
  SUM(o.total_amount) AS order_value,
  AVG(o.total_amount) AS average_order_value,
  COUNTIF(o.actual_delivery_date IS NOT NULL) AS orders_with_delivery_timestamp,
  COUNTIF(o.replacement_window_expiry_date IS NOT NULL)
    AS orders_with_replacement_expiry
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_orders` o
LEFT JOIN `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_marketplace` m
  ON m.marketplace_key = o.marketplace_key
GROUP BY m.marketplace_name, o.order_status, o.payment_status
ORDER BY order_value DESC;

-- ----------------------------------------------------------------------------
-- Q13. Bank statement vs fund-account transaction control
-- Business question: Compare bank credits/debits with internal fund movements.
-- Tables: fact_bank_statement_lines, fact_fund_account_transactions,
--         dim_fund_account
-- NOTE: This is a summary by fund account and date, not a one-to-one bank
--       transaction match. Use bank_reference_number/reference_number and
--       transaction_reference for detailed matching where source keys align.
-- ----------------------------------------------------------------------------
WITH bank AS (
  SELECT
    fund_account_key,
    transaction_date,
    SUM(COALESCE(credit_amount, 0)) AS bank_credits,
    SUM(COALESCE(debit_amount, 0)) AS bank_debits
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_bank_statement_lines`
  GROUP BY fund_account_key, transaction_date
),
ledger AS (
  SELECT
    fund_account_key,
    transaction_date,
    SUM(IF(UPPER(credit_debit) = 'CREDIT', transaction_amount, 0))
      AS ledger_credits,
    SUM(IF(UPPER(credit_debit) = 'DEBIT', transaction_amount, 0))
      AS ledger_debits
  FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.fact_fund_account_transactions`
  GROUP BY fund_account_key, transaction_date
)
SELECT
  COALESCE(b.fund_account_key, l.fund_account_key) AS fund_account_key,
  fa.account_name,
  COALESCE(b.transaction_date, l.transaction_date) AS transaction_date,
  COALESCE(b.bank_credits, 0) AS bank_credits,
  COALESCE(l.ledger_credits, 0) AS ledger_credits,
  COALESCE(b.bank_credits, 0) - COALESCE(l.ledger_credits, 0)
    AS credit_variance,
  COALESCE(b.bank_debits, 0) AS bank_debits,
  COALESCE(l.ledger_debits, 0) AS ledger_debits,
  COALESCE(b.bank_debits, 0) - COALESCE(l.ledger_debits, 0)
    AS debit_variance
FROM bank b
FULL OUTER JOIN ledger l
  ON l.fund_account_key = b.fund_account_key
 AND l.transaction_date = b.transaction_date
LEFT JOIN `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_fund_account` fa
  ON fa.fund_account_key = COALESCE(b.fund_account_key, l.fund_account_key)
ORDER BY transaction_date DESC, account_name;

-- ----------------------------------------------------------------------------
-- Q14. Seller listing price and margin analysis
-- Business question: Which seller listings have thin/negative gross margins?
-- Tables: bridge_seller_listing, dim_seller, dim_product, dim_marketplace
-- ----------------------------------------------------------------------------
SELECT
  s.seller_name,
  p.product_name,
  m.marketplace_name,
  b.listing_status,
  b.selling_price,
  b.seller_cost_price,
  b.selling_price - b.seller_cost_price AS unit_gross_profit,
  SAFE_DIVIDE(b.selling_price - b.seller_cost_price, b.selling_price) * 100
    AS unit_gross_margin_pct
FROM `project-d4c8338f-55fd-48a5-813.ecommerce_gold.bridge_seller_listing` b
LEFT JOIN `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_seller` s
  ON s.seller_key = b.seller_key
LEFT JOIN `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_product` p
  ON p.product_key = b.product_key
LEFT JOIN `project-d4c8338f-55fd-48a5-813.ecommerce_gold.dim_marketplace` m
  ON m.marketplace_key = b.marketplace_key
ORDER BY unit_gross_margin_pct;
