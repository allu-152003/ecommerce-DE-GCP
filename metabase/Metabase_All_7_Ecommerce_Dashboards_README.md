# Metabase Dashboard Implementation Guide

## E-Commerce Data Engineering Project --- All 7 Dashboards

**Platform:** BigQuery + Metabase\
**Dataset:** `ecommerce_gold`\
**SQL style:** Dataset-qualified names such as
`ecommerce_gold.fact_orders`\
**Purpose:** Step-by-step implementation guide with reusable BigQuery
SQL for all seven dashboards.

------------------------------------------------------------------------

## 1. Before you start

This guide uses the existing Gold dataset and tables. It does **not**
create another database or dataset.

### 1.1 BigQuery query naming

The examples use:

``` sql
SELECT *
FROM `ecommerce_gold.fact_orders`;
```

This shorter form works when the BigQuery query context/default project
is already set to the project that contains `ecommerce_gold`. If
BigQuery reports that the dataset cannot be found, use the fully
qualified form:

``` sql
SELECT *
FROM `YOUR_PROJECT_ID.ecommerce_gold.fact_orders`;
```

Do not paste the project ID into every query unless your BigQuery
environment requires it.

### 1.2 Metabase connection prerequisites

Before building questions:

1.  Sign in to Metabase with an administrator account.
2.  Open **Admin settings → Databases**.
3.  Confirm the existing BigQuery connection is healthy.
4.  Confirm the connection uses the intended GCP project and
    `asia-south1` location.
5.  Confirm the service account has the required read access:
    -   BigQuery Data Viewer
    -   BigQuery Metadata Viewer
    -   BigQuery Job User
6.  Open **Browse data → ecommerce_gold** and confirm the Gold tables
    are visible.
7.  Sign in as `user1` and verify that the user can access only the
    intended Gold data and dashboard collection.

Do not create a second BigQuery connection if the existing connection
already works.

### 1.3 Create a collection for the dashboards

1.  In Metabase, open **Collections**.
2.  Create a collection named **E-Commerce Business Dashboards**.
3.  Inside it, create seven sub-collections:
    -   `01 - Sales and Orders`
    -   `02 - Payments and Reconciliation`
    -   `03 - Seller Settlements`
    -   `04 - Inventory and Warehouse`
    -   `05 - Logistics and Delivery`
    -   `06 - COD Collection and Remittance`
    -   `07 - Returns, Refunds and Replacements`
4.  Save each SQL question in its matching collection.
5.  Create one dashboard in each collection.
6.  Add the saved questions to the corresponding dashboard.
7.  Grant `user1` view access to the required collection, dashboards,
    and underlying saved questions.

Metabase labels and navigation can vary slightly by version.

### 1.4 Recommended dashboard filter convention

Where applicable, add: - Date filter - Marketplace filter - Seller
filter - Product filter - Warehouse filter - Logistics partner filter -
Gateway filter

Only connect a filter to a question when the corresponding field exists
in that question. For example, connect the marketplace filter to
`marketplace_name`, not to an unrelated text field.

### 1.5 Important SQL and KPI rules

-   Validate actual status values before using status filters. The
    queries below use common example values such as `delivered`,
    `cancelled`, `success`, and `failed`; change them if your data uses
    different labels.
-   Confirm the grain of each table before summing amounts. An
    order-level amount must not be summed after joining it to multiple
    order-item rows.
-   Avoid joining two one-to-many fact tables directly before
    aggregation. Aggregate each fact table to the required grain first.
-   Refund totals should distinguish successful/processed refunds from
    requested or failed refunds.
-   COD remittance must be matched to collection records using verified
    business keys. Do not assume that a bank reference always equals an
    RCN reference.
-   The SQL is written for the Gold table/column names in this project.
    Run the validation queries first and inspect results before
    publishing financial KPIs.

------------------------------------------------------------------------

# 2. Dashboard 1 --- Sales and Order Performance

## Business purpose

Show order volume, order value, average order value, order status, daily
sales trend, and marketplace performance.

### Gold tables used

-   `ecommerce_gold.fact_orders`
-   `ecommerce_gold.fact_order_items`
-   `ecommerce_gold.fact_order_status_events`
-   `ecommerce_gold.fact_return_requests`
-   `ecommerce_gold.dim_marketplace`
-   `ecommerce_gold.dim_customer`
-   `ecommerce_gold.dim_product`
-   `ecommerce_gold.dim_date`

## Step 1 --- Validate the data

### 1.1 Check order records

``` sql
SELECT *
FROM `ecommerce_gold.fact_orders`
LIMIT 20;
```

### 1.2 Check order statuses

``` sql
SELECT
    order_status,
    COUNT(*) AS order_count
FROM `ecommerce_gold.fact_orders`
GROUP BY order_status
ORDER BY order_count DESC;
```

### 1.3 Check marketplace names

``` sql
SELECT
    m.marketplace_name,
    COUNT(*) AS order_count
FROM `ecommerce_gold.fact_orders` o
LEFT JOIN `ecommerce_gold.dim_marketplace` m
    ON o.marketplace_key = m.marketplace_key
GROUP BY m.marketplace_name
ORDER BY order_count DESC;
```

### 1.4 Check duplicate order IDs

``` sql
SELECT
    order_id,
    COUNT(*) AS record_count
FROM `ecommerce_gold.fact_orders`
GROUP BY order_id
HAVING COUNT(*) > 1
ORDER BY record_count DESC;
```

If this returns records, investigate the table grain before using
`COUNT(*)`. The KPI queries below use distinct order IDs where
appropriate.

## Step 2 --- Create KPI questions

Create a new SQL question in Metabase for each query. Use **Save**, give
it the suggested name, and save it in `01 - Sales and Orders`.

### KPI 1: Total Orders

``` sql
SELECT
    COUNT(DISTINCT order_id) AS total_orders
FROM `ecommerce_gold.fact_orders`;
```

Visualization: Number.

### KPI 2: Total Order Value

``` sql
SELECT
    SUM(total_amount) AS total_order_value
FROM (
    SELECT
        order_id,
        MAX(total_amount) AS total_amount
    FROM `ecommerce_gold.fact_orders`
    GROUP BY order_id
);
```

Visualization: Number. The inner aggregation protects against duplicate
order rows, but duplicates should still be investigated.

### KPI 3: Average Order Value

``` sql
WITH orders AS (
    SELECT
        order_id,
        MAX(total_amount) AS total_amount
    FROM `ecommerce_gold.fact_orders`
    GROUP BY order_id
)
SELECT
    SAFE_DIVIDE(SUM(total_amount), COUNT(*)) AS average_order_value
FROM orders;
```

Visualization: Number.

### KPI 4: Delivered Orders

``` sql
SELECT
    COUNT(DISTINCT order_id) AS delivered_orders
FROM `ecommerce_gold.fact_orders`
WHERE LOWER(TRIM(order_status)) = 'delivered';
```

Visualization: Number. Confirm the delivered status spelling from Step
1.

### KPI 5: Cancelled Orders

``` sql
SELECT
    COUNT(DISTINCT order_id) AS cancelled_orders
FROM `ecommerce_gold.fact_orders`
WHERE LOWER(TRIM(order_status)) = 'cancelled';
```

Visualization: Number. Confirm the cancelled status spelling from Step
1.

## Step 3 --- Create charts

### Chart 1: Order status distribution

``` sql
SELECT
    COALESCE(order_status, 'Unknown') AS order_status,
    COUNT(DISTINCT order_id) AS orders
FROM `ecommerce_gold.fact_orders`
GROUP BY order_status
ORDER BY orders DESC;
```

Visualization: Donut or bar chart.

### Chart 2: Daily order trend

``` sql
SELECT
    DATE(order_datetime) AS order_date,
    COUNT(DISTINCT order_id) AS total_orders,
    SUM(order_amount) AS order_value
FROM (
    SELECT
        order_id,
        MAX(order_datetime) AS order_datetime,
        MAX(total_amount) AS order_amount
    FROM `ecommerce_gold.fact_orders`
    GROUP BY order_id
)
GROUP BY order_date
ORDER BY order_date;
```

Visualization: Line chart. Use `order_date` as the X-axis and
`total_orders` or `order_value` as the metric.

### Chart 3: Marketplace revenue

``` sql
WITH orders AS (
    SELECT
        order_id,
        marketplace_key,
        MAX(total_amount) AS total_amount
    FROM `ecommerce_gold.fact_orders`
    GROUP BY order_id, marketplace_key
)
SELECT
    m.marketplace_name,
    COUNT(DISTINCT o.order_id) AS total_orders,
    SUM(o.total_amount) AS order_value
FROM orders o
LEFT JOIN `ecommerce_gold.dim_marketplace` m
    ON o.marketplace_key = m.marketplace_key
GROUP BY m.marketplace_name
ORDER BY order_value DESC;
```

Visualization: Bar chart. This is order value, not necessarily
recognized net revenue.

### Chart 4: Top products by ordered quantity

``` sql
SELECT
    p.product_name,
    SUM(oi.quantity) AS units_ordered,
    SUM(oi.line_total) AS item_sales
FROM `ecommerce_gold.fact_order_items` oi
LEFT JOIN `ecommerce_gold.dim_product` p
    ON oi.product_key = p.product_key
GROUP BY p.product_name
ORDER BY units_ordered DESC
LIMIT 20;
```

Visualization: Horizontal bar chart.

## Step 4 --- Assemble the dashboard

1.  Create dashboard **Sales and Order Performance**.
2.  Add the five KPI cards across the top.
3.  Add order status distribution and daily order trend.
4.  Add marketplace revenue and top products.
5.  Add date and marketplace filters where supported.
6.  Save and test with `user1`.

**Business decisions:** Investigate rising cancellations, declining
marketplace sales, and changes in average order value.

------------------------------------------------------------------------

# 3. Dashboard 2 --- Payments and Financial Reconciliation

## Business purpose

Monitor payment success, failures, gateway performance, refunds, and
reconciliation differences.

### Gold tables used

-   `ecommerce_gold.fact_payment_transactions`
-   `ecommerce_gold.fact_payment_attempts`
-   `ecommerce_gold.fact_refunds`
-   `ecommerce_gold.fact_bank_statement_lines`
-   `ecommerce_gold.fact_fund_account_transactions`
-   `ecommerce_gold.fact_rcn_records`
-   `ecommerce_gold.dim_fund_account`

## Step 1 --- Validate the data

### 1.1 Inspect transactions

``` sql
SELECT *
FROM `ecommerce_gold.fact_payment_transactions`
LIMIT 20;
```

### 1.2 Discover actual payment statuses and gateways

``` sql
SELECT
    transaction_status,
    gateway_name,
    payment_mode,
    COUNT(*) AS records,
    SUM(transaction_amount) AS transaction_amount
FROM `ecommerce_gold.fact_payment_transactions`
GROUP BY transaction_status, gateway_name, payment_mode
ORDER BY records DESC;
```

### 1.3 Discover refund statuses

``` sql
SELECT
    refund_status,
    COUNT(*) AS refund_count,
    SUM(refund_amount) AS refund_amount
FROM `ecommerce_gold.fact_refunds`
GROUP BY refund_status
ORDER BY refund_count DESC;
```

### 1.4 Discover reconciliation statuses

``` sql
SELECT
    rcn_status,
    COUNT(*) AS record_count,
    SUM(expected_amount) AS expected_amount,
    SUM(rcn_amount) AS reconciled_amount
FROM `ecommerce_gold.fact_rcn_records`
GROUP BY rcn_status
ORDER BY record_count DESC;
```

## Step 2 --- Create KPI questions

The examples below assume the actual status labels are `success`,
`failed`, and `reconciled`. Replace these values if Step 1 shows
different labels.

### KPI 1: Total Payment Transactions

``` sql
SELECT
    COUNT(DISTINCT payment_id) AS total_transactions
FROM `ecommerce_gold.fact_payment_transactions`;
```

### KPI 2: Successful Payments

``` sql
SELECT
    COUNT(DISTINCT payment_id) AS successful_payments
FROM `ecommerce_gold.fact_payment_transactions`
WHERE LOWER(TRIM(transaction_status)) = 'success';
```

### KPI 3: Failed Payments

``` sql
SELECT
    COUNT(DISTINCT payment_id) AS failed_payments
FROM `ecommerce_gold.fact_payment_transactions`
WHERE LOWER(TRIM(transaction_status)) = 'failed';
```

### KPI 4: Payment Success Rate

``` sql
WITH payments AS (
    SELECT
        payment_id,
        LOWER(TRIM(transaction_status)) AS transaction_status
    FROM `ecommerce_gold.fact_payment_transactions`
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY payment_id
        ORDER BY transaction_date DESC
    ) = 1
)
SELECT
    SAFE_MULTIPLY(
        SAFE_DIVIDE(
            COUNTIF(transaction_status = 'success'),
            COUNT(*)
        ),
        100
    ) AS payment_success_rate_pct
FROM payments;
```

This is transaction-level success rate. It is not the same as
attempt-level success rate.

### KPI 5: Successful Payment Value

``` sql
SELECT
    SUM(transaction_amount) AS successful_payment_value
FROM `ecommerce_gold.fact_payment_transactions`
WHERE LOWER(TRIM(transaction_status)) = 'success';
```

Check payment ID uniqueness before using this amount in financial
reporting.

### KPI 6: Processed Refund Amount

``` sql
SELECT
    SUM(refund_amount) AS processed_refund_amount
FROM `ecommerce_gold.fact_refunds`
WHERE LOWER(TRIM(refund_status)) IN ('success', 'processed', 'completed');
```

Use only the status values that your validation query confirms represent
completed refunds.

### KPI 7: Unreconciled Amount Difference

``` sql
SELECT
    SUM(expected_amount - rcn_amount) AS unreconciled_amount_difference
FROM `ecommerce_gold.fact_rcn_records`
WHERE LOWER(TRIM(rcn_status)) != 'reconciled';
```

Interpret this as a difference, not automatically as cash pending.
Confirm the business meaning of `expected_amount` and `rcn_amount`.

## Step 3 --- Create charts

### Chart 1: Gateway performance

``` sql
SELECT
    gateway_name,
    COUNT(DISTINCT payment_id) AS total_transactions,
    COUNT(DISTINCT IF(
        LOWER(TRIM(transaction_status)) = 'success',
        payment_id,
        NULL
    )) AS successful_transactions,
    COUNT(DISTINCT IF(
        LOWER(TRIM(transaction_status)) = 'failed',
        payment_id,
        NULL
    )) AS failed_transactions,
    SAFE_MULTIPLY(
        SAFE_DIVIDE(
            COUNT(DISTINCT IF(
                LOWER(TRIM(transaction_status)) = 'success',
                payment_id,
                NULL
            )),
            COUNT(DISTINCT payment_id)
        ),
        100
    ) AS success_rate_pct
FROM `ecommerce_gold.fact_payment_transactions`
GROUP BY gateway_name
ORDER BY total_transactions DESC;
```

Visualization: Bar chart or table.

### Chart 2: Payment mode distribution

``` sql
SELECT
    payment_mode,
    COUNT(DISTINCT payment_id) AS transactions,
    SUM(transaction_amount) AS transaction_amount
FROM `ecommerce_gold.fact_payment_transactions`
GROUP BY payment_mode
ORDER BY transactions DESC;
```

Visualization: Donut chart for transaction count, or bar chart for
amount.

### Chart 3: Daily payment trend

``` sql
SELECT
    DATE(transaction_date) AS payment_date,
    COUNT(DISTINCT payment_id) AS transactions,
    SUM(transaction_amount) AS transaction_amount
FROM `ecommerce_gold.fact_payment_transactions`
GROUP BY payment_date
ORDER BY payment_date;
```

Visualization: Line chart.

### Chart 4: Payment failure analysis

``` sql
SELECT
    gateway_name,
    transaction_status,
    COUNT(DISTINCT payment_id) AS transaction_count
FROM `ecommerce_gold.fact_payment_transactions`
GROUP BY gateway_name, transaction_status
ORDER BY gateway_name, transaction_count DESC;
```

Visualization: Stacked bar chart.

### Chart 5: Refund status

``` sql
SELECT
    refund_status,
    COUNT(DISTINCT refund_id) AS refund_count,
    SUM(refund_amount) AS refund_amount
FROM `ecommerce_gold.fact_refunds`
GROUP BY refund_status
ORDER BY refund_count DESC;
```

Visualization: Donut chart or bar chart.

### Chart 6: Reconciliation status

``` sql
SELECT
    rcn_status,
    COUNT(DISTINCT rcn_id) AS reconciliation_records,
    SUM(expected_amount) AS expected_amount,
    SUM(rcn_amount) AS reconciled_amount,
    SUM(expected_amount - rcn_amount) AS amount_difference
FROM `ecommerce_gold.fact_rcn_records`
GROUP BY rcn_status
ORDER BY reconciliation_records DESC;
```

Visualization: Bar chart and detail table.

## Step 4 --- Assemble the dashboard

1.  Create **Payments and Financial Reconciliation**.
2.  Add transaction, success, failure, success-rate, successful-value,
    refund, and reconciliation KPI cards.
3.  Add gateway performance and payment mode charts.
4.  Add daily payment trend.
5.  Add payment failure and refund status charts.
6.  Add reconciliation status and investigation table.
7.  Add date and gateway filters where supported.
8.  Save and test with `user1`.

**Important:** Do not publish an unmatched-bank KPI until the correct
matching key between bank statement lines and internal
payment/reconciliation records has been verified.

**Business decisions:** Investigate failing gateways, delayed refunds,
and unresolved financial differences.

------------------------------------------------------------------------

# 4. Dashboard 3 --- Seller Settlement and Profitability

## Business purpose

Track seller sales, marketplace commissions, deductions, settlement
batches, and actual payouts.

### Gold tables used

-   `ecommerce_gold.fact_seller_settlement_batches`
-   `ecommerce_gold.fact_seller_settlement_lines`
-   `ecommerce_gold.fact_seller_payouts`
-   `ecommerce_gold.bridge_seller_listing`
-   `ecommerce_gold.dim_seller`
-   `ecommerce_gold.dim_marketplace`
-   `ecommerce_gold.dim_product`

## Step 1 --- Validate the data

``` sql
SELECT *
FROM `ecommerce_gold.fact_seller_settlement_batches`
LIMIT 20;
```

``` sql
SELECT
    settlement_status,
    COUNT(*) AS settlements,
    SUM(net_payable) AS net_payable
FROM `ecommerce_gold.fact_seller_settlement_batches`
GROUP BY settlement_status
ORDER BY settlements DESC;
```

``` sql
SELECT
    payout_status,
    COUNT(*) AS payouts,
    SUM(payout_amount) AS payout_amount
FROM `ecommerce_gold.fact_seller_payouts`
GROUP BY payout_status
ORDER BY payouts DESC;
```

## Step 2 --- Create KPI questions

### KPI 1: Gross Seller Sales

``` sql
SELECT
    SUM(gross_sales_amount) AS gross_seller_sales
FROM `ecommerce_gold.fact_seller_settlement_lines`;
```

### KPI 2: Marketplace Commission

``` sql
SELECT
    SUM(commission_amount) AS total_commission
FROM `ecommerce_gold.fact_seller_settlement_lines`;
```

### KPI 3: Total Other Fees

``` sql
SELECT
    SUM(other_fees) AS total_other_fees
FROM `ecommerce_gold.fact_seller_settlement_lines`;
```

### KPI 4: Total Net Payable

``` sql
SELECT
    SUM(net_payable) AS total_net_payable
FROM `ecommerce_gold.fact_seller_settlement_batches`;
```

### KPI 5: Actual Seller Payouts

``` sql
SELECT
    SUM(payout_amount) AS total_payout_amount
FROM `ecommerce_gold.fact_seller_payouts`
WHERE LOWER(TRIM(payout_status)) IN ('success', 'paid', 'completed');
```

Replace the example completed statuses with the actual values in your
data.

### KPI 6: Settlement status summary

``` sql
SELECT
    settlement_status,
    COUNT(DISTINCT settlement_id) AS settlement_count,
    SUM(net_payable) AS net_payable
FROM `ecommerce_gold.fact_seller_settlement_batches`
GROUP BY settlement_status
ORDER BY settlement_count DESC;
```

## Step 3 --- Create charts

### Chart 1: Seller-wise gross sales

``` sql
SELECT
    s.seller_name,
    SUM(sl.gross_sales_amount) AS gross_sales
FROM `ecommerce_gold.fact_seller_settlement_lines` sl
LEFT JOIN `ecommerce_gold.dim_seller` s
    ON sl.seller_key = s.seller_key
GROUP BY s.seller_name
ORDER BY gross_sales DESC
LIMIT 20;
```

### Chart 2: Seller-wise commission

``` sql
SELECT
    s.seller_name,
    SUM(sl.commission_amount) AS commission_amount
FROM `ecommerce_gold.fact_seller_settlement_lines` sl
LEFT JOIN `ecommerce_gold.dim_seller` s
    ON sl.seller_key = s.seller_key
GROUP BY s.seller_name
ORDER BY commission_amount DESC
LIMIT 20;
```

### Chart 3: Marketplace settlement

``` sql
SELECT
    m.marketplace_name,
    COUNT(DISTINCT b.settlement_id) AS settlement_batches,
    SUM(b.gross_amount) AS gross_amount,
    SUM(b.commission_amount) AS commission_amount,
    SUM(b.net_payable) AS net_payable
FROM `ecommerce_gold.fact_seller_settlement_batches` b
LEFT JOIN `ecommerce_gold.dim_marketplace` m
    ON b.marketplace_key = m.marketplace_key
GROUP BY m.marketplace_name
ORDER BY net_payable DESC;
```

### Chart 4: Settlement trend

``` sql
SELECT
    settlement_date_key,
    SUM(gross_amount) AS gross_amount,
    SUM(commission_amount) AS commission_amount,
    SUM(net_payable) AS net_payable
FROM `ecommerce_gold.fact_seller_settlement_batches`
GROUP BY settlement_date_key
ORDER BY settlement_date_key;
```

### Chart 5: Payout status

``` sql
SELECT
    payout_status,
    COUNT(DISTINCT payout_id) AS payout_count,
    SUM(payout_amount) AS payout_amount
FROM `ecommerce_gold.fact_seller_payouts`
GROUP BY payout_status
ORDER BY payout_count DESC;
```

### Chart 6: Seller settlement detail

``` sql
SELECT
    s.seller_name,
    b.settlement_id,
    b.settlement_period_start,
    b.settlement_period_end,
    b.gross_amount,
    b.commission_amount,
    b.fee_amount,
    b.tax_deduction_amount,
    b.refund_adjustment,
    b.net_payable,
    b.settlement_status
FROM `ecommerce_gold.fact_seller_settlement_batches` b
LEFT JOIN `ecommerce_gold.dim_seller` s
    ON b.seller_key = s.seller_key
ORDER BY b.settlement_period_end DESC
LIMIT 500;
```

## Step 4 --- Assemble the dashboard

1.  Create **Seller Settlement and Profitability**.
2.  Add gross sales, commission, fees, net payable, and actual payout
    KPI cards.
3.  Add seller-wise sales and commission charts.
4.  Add marketplace settlement comparison.
5.  Add settlement trend and payout status.
6.  Add settlement detail table.
7.  Add date, seller, and marketplace filters where supported.
8.  Save and test with `user1`.

**Important:** Do not subtract total payouts from total net payable and
label the result as pending without matching payouts to settlement IDs
and accounting for partial or multiple payouts.

**Business decisions:** Investigate settlement discrepancies, delayed
payouts, and sellers with unusual deductions.

------------------------------------------------------------------------

# 5. Dashboard 4 --- Inventory and Warehouse Operations

## Business purpose

Monitor current stock, reserved stock, damaged stock, warehouse
activity, inventory movements, and picking/packing performance.

### Gold tables used

-   `ecommerce_gold.fact_inventory_current`
-   `ecommerce_gold.fact_inventory_movements`
-   `ecommerce_gold.fact_warehouse_orders`
-   `ecommerce_gold.fact_picking_packing`
-   `ecommerce_gold.dim_warehouse`
-   `ecommerce_gold.dim_product`
-   `ecommerce_gold.dim_category`

## Step 1 --- Validate the data

``` sql
SELECT *
FROM `ecommerce_gold.fact_inventory_current`
LIMIT 20;
```

``` sql
SELECT
    SUM(available_quantity) AS available_quantity,
    SUM(reserved_quantity) AS reserved_quantity,
    SUM(damaged_quantity) AS damaged_quantity,
    SUM(total_quantity) AS total_quantity
FROM `ecommerce_gold.fact_inventory_current`;
```

``` sql
SELECT
    movement_type,
    COUNT(*) AS movement_count,
    SUM(quantity) AS quantity
FROM `ecommerce_gold.fact_inventory_movements`
GROUP BY movement_type
ORDER BY movement_count DESC;
```

``` sql
SELECT
    packing_status,
    COUNT(*) AS operation_count
FROM `ecommerce_gold.fact_picking_packing`
GROUP BY packing_status
ORDER BY operation_count DESC;
```

## Step 2 --- Create KPI questions

### KPI 1: Total Inventory

``` sql
SELECT
    SUM(total_quantity) AS total_inventory_units
FROM `ecommerce_gold.fact_inventory_current`;
```

### KPI 2: Available Inventory

``` sql
SELECT
    SUM(available_quantity) AS available_inventory_units
FROM `ecommerce_gold.fact_inventory_current`;
```

### KPI 3: Reserved Inventory

``` sql
SELECT
    SUM(reserved_quantity) AS reserved_inventory_units
FROM `ecommerce_gold.fact_inventory_current`;
```

### KPI 4: Damaged Inventory

``` sql
SELECT
    SUM(damaged_quantity) AS damaged_inventory_units
FROM `ecommerce_gold.fact_inventory_current`;
```

### KPI 5: Warehouse Count

``` sql
SELECT
    COUNT(DISTINCT warehouse_id) AS warehouse_count
FROM `ecommerce_gold.dim_warehouse`;
```

### KPI 6: Picking and Packing Operations

``` sql
SELECT
    COUNT(DISTINCT operation_id) AS total_operations
FROM `ecommerce_gold.fact_picking_packing`;
```

## Step 3 --- Create charts

### Chart 1: Inventory by warehouse

``` sql
SELECT
    w.warehouse_name,
    SUM(i.available_quantity) AS available_quantity,
    SUM(i.reserved_quantity) AS reserved_quantity,
    SUM(i.damaged_quantity) AS damaged_quantity,
    SUM(i.total_quantity) AS total_quantity
FROM `ecommerce_gold.fact_inventory_current` i
LEFT JOIN `ecommerce_gold.dim_warehouse` w
    ON i.warehouse_key = w.warehouse_key
GROUP BY w.warehouse_name
ORDER BY total_quantity DESC;
```

### Chart 2: Inventory by product

``` sql
SELECT
    p.product_name,
    SUM(i.available_quantity) AS available_quantity,
    SUM(i.reserved_quantity) AS reserved_quantity,
    SUM(i.damaged_quantity) AS damaged_quantity
FROM `ecommerce_gold.fact_inventory_current` i
LEFT JOIN `ecommerce_gold.dim_product` p
    ON i.product_key = p.product_key
GROUP BY p.product_name
ORDER BY available_quantity ASC
LIMIT 30;
```

### Chart 3: Inventory movement trend

``` sql
SELECT
    DATE(movement_timestamp) AS movement_date,
    movement_type,
    SUM(quantity) AS moved_quantity,
    COUNT(DISTINCT movement_id) AS movement_count
FROM `ecommerce_gold.fact_inventory_movements`
GROUP BY movement_date, movement_type
ORDER BY movement_date;
```

### Chart 4: Picking and packing status

``` sql
SELECT
    packing_status,
    COUNT(DISTINCT operation_id) AS operations,
    SUM(picked_quantity) AS picked_quantity,
    SUM(packed_quantity) AS packed_quantity
FROM `ecommerce_gold.fact_picking_packing`
GROUP BY packing_status
ORDER BY operations DESC;
```

### Chart 5: Warehouse fulfilment status

``` sql
SELECT
    w.warehouse_name,
    wo.fulfillment_status,
    COUNT(DISTINCT wo.warehouse_order_id) AS warehouse_orders
FROM `ecommerce_gold.fact_warehouse_orders` wo
LEFT JOIN `ecommerce_gold.dim_warehouse` w
    ON wo.warehouse_key = w.warehouse_key
GROUP BY w.warehouse_name, wo.fulfillment_status
ORDER BY warehouse_orders DESC;
```

### Chart 6: Damaged inventory by product

``` sql
SELECT
    p.product_name,
    SUM(i.damaged_quantity) AS damaged_units
FROM `ecommerce_gold.fact_inventory_current` i
LEFT JOIN `ecommerce_gold.dim_product` p
    ON i.product_key = p.product_key
GROUP BY p.product_name
HAVING SUM(i.damaged_quantity) > 0
ORDER BY damaged_units DESC
LIMIT 30;
```

## Step 4 --- Assemble the dashboard

1.  Create **Inventory and Warehouse Operations**.
2.  Add total, available, reserved, and damaged inventory KPI cards.
3.  Add inventory by warehouse and by product.
4.  Add inventory movement trend.
5.  Add picking/packing status and warehouse fulfilment charts.
6.  Add damaged inventory detail.
7.  Add warehouse and product filters.
8.  Save and test with `user1`.

**Important:** A low-stock KPI requires a reorder threshold. Add it only
after the business defines a threshold per product or SKU.

**Business decisions:** Replenish low stock, investigate damaged
products, and improve warehouse throughput.

------------------------------------------------------------------------

# 6. Dashboard 5 --- Logistics and Delivery Performance

## Business purpose

Monitor shipments, delivery statuses, courier performance, delivery
attempts, delivery time, and freight cost.

### Gold tables used

-   `ecommerce_gold.fact_shipments`
-   `ecommerce_gold.fact_shipment_tracking_events`
-   `ecommerce_gold.fact_logistics_shipments`
-   `ecommerce_gold.fact_delivery_attempts`
-   `ecommerce_gold.fact_logistics_invoices`
-   `ecommerce_gold.dim_logistics_partner`
-   `ecommerce_gold.dim_warehouse`

## Step 1 --- Validate the data

``` sql
SELECT *
FROM `ecommerce_gold.fact_shipments`
LIMIT 20;
```

``` sql
SELECT
    shipment_status,
    COUNT(*) AS shipment_count
FROM `ecommerce_gold.fact_shipments`
GROUP BY shipment_status
ORDER BY shipment_count DESC;
```

``` sql
SELECT
    attempt_status,
    COUNT(*) AS attempt_count
FROM `ecommerce_gold.fact_delivery_attempts`
GROUP BY attempt_status
ORDER BY attempt_count DESC;
```

## Step 2 --- Create KPI questions

### KPI 1: Total Shipments

``` sql
SELECT
    COUNT(DISTINCT shipment_id) AS total_shipments
FROM `ecommerce_gold.fact_shipments`;
```

### KPI 2: Delivered Shipments

``` sql
SELECT
    COUNT(DISTINCT shipment_id) AS delivered_shipments
FROM `ecommerce_gold.fact_shipments`
WHERE LOWER(TRIM(shipment_status)) = 'delivered';
```

### KPI 3: In-Transit Shipments

``` sql
SELECT
    COUNT(DISTINCT shipment_id) AS in_transit_shipments
FROM `ecommerce_gold.fact_shipments`
WHERE LOWER(TRIM(shipment_status)) = 'in_transit';
```

Use the exact in-transit status discovered in Step 1.

### KPI 4: Total Shipping Cost

``` sql
SELECT
    SUM(shipping_cost) AS total_shipping_cost
FROM `ecommerce_gold.fact_shipments`;
```

### KPI 5: Average Delivery Time in Days

``` sql
SELECT
    AVG(DATE_DIFF(
        DATE(actual_delivery_date),
        DATE(dispatch_date),
        DAY
    )) AS average_delivery_days
FROM `ecommerce_gold.fact_shipments`
WHERE dispatch_date IS NOT NULL
  AND actual_delivery_date IS NOT NULL
  AND DATE(actual_delivery_date) >= DATE(dispatch_date);
```

## Step 3 --- Create charts

### Chart 1: Shipment status distribution

``` sql
SELECT
    shipment_status,
    COUNT(DISTINCT shipment_id) AS shipments
FROM `ecommerce_gold.fact_shipments`
GROUP BY shipment_status
ORDER BY shipments DESC;
```

### Chart 2: Courier partner performance

``` sql
SELECT
    courier_partner,
    COUNT(DISTINCT shipment_id) AS total_shipments,
    COUNT(DISTINCT IF(
        LOWER(TRIM(shipment_status)) = 'delivered',
        shipment_id,
        NULL
    )) AS delivered_shipments
FROM `ecommerce_gold.fact_shipments`
GROUP BY courier_partner
ORDER BY total_shipments DESC;
```

### Chart 3: Daily shipment trend

``` sql
SELECT
    DATE(dispatch_date) AS dispatch_date,
    COUNT(DISTINCT shipment_id) AS shipments
FROM `ecommerce_gold.fact_shipments`
WHERE dispatch_date IS NOT NULL
GROUP BY dispatch_date
ORDER BY dispatch_date;
```

### Chart 4: Delivery attempts by status

``` sql
SELECT
    attempt_status,
    COUNT(DISTINCT attempt_id) AS delivery_attempts
FROM `ecommerce_gold.fact_delivery_attempts`
GROUP BY attempt_status
ORDER BY delivery_attempts DESC;
```

### Chart 5: Logistics partner delivery attempts

``` sql
SELECT
    lp.partner_name,
    da.attempt_status,
    COUNT(DISTINCT da.attempt_id) AS attempts
FROM `ecommerce_gold.fact_delivery_attempts` da
LEFT JOIN `ecommerce_gold.dim_logistics_partner` lp
    ON da.logistics_partner_key = lp.logistics_partner_key
GROUP BY lp.partner_name, da.attempt_status
ORDER BY attempts DESC;
```

### Chart 6: Shipping cost by courier

``` sql
SELECT
    courier_partner,
    COUNT(DISTINCT shipment_id) AS shipments,
    SUM(shipping_cost) AS shipping_cost,
    SAFE_DIVIDE(
        SUM(shipping_cost),
        COUNT(DISTINCT shipment_id)
    ) AS average_cost_per_shipment
FROM `ecommerce_gold.fact_shipments`
GROUP BY courier_partner
ORDER BY shipping_cost DESC;
```

### Chart 7: Shipment tracking events

``` sql
SELECT
    event_status,
    COUNT(DISTINCT tracking_event_id) AS tracking_events
FROM `ecommerce_gold.fact_shipment_tracking_events`
GROUP BY event_status
ORDER BY tracking_events DESC;
```

## Step 4 --- Assemble the dashboard

1.  Create **Logistics and Delivery Performance**.
2.  Add shipment, delivered, in-transit, shipping-cost, and
    average-delivery-time KPI cards.
3.  Add shipment status distribution.
4.  Add courier partner performance.
5.  Add daily shipment trend.
6.  Add delivery attempt and tracking event charts.
7.  Add shipping cost by courier.
8.  Add date, courier, and warehouse filters where supported.
9.  Save and test with `user1`.

**Important:** Shipment status and tracking event status are different
concepts. Use `fact_shipments` for shipment-level counts; use tracking
events for event-level analysis.

**Business decisions:** Escalate delayed shipments, review courier
performance, and control freight costs.

------------------------------------------------------------------------

# 7. Dashboard 6 --- COD Collection and Remittance

## Business purpose

Track the cash expected from COD orders, cash collected by logistics
partners, and amounts remitted to the company.

### Gold tables used

-   `ecommerce_gold.fact_cod_collection_records`
-   `ecommerce_gold.fact_cod_collections`
-   `ecommerce_gold.fact_cod_remittances`
-   `ecommerce_gold.fact_logistics_shipments`
-   `ecommerce_gold.fact_fund_account_transactions`
-   `ecommerce_gold.dim_logistics_partner`
-   `ecommerce_gold.dim_fund_account`

**Important:** There are two COD collection tables in the Gold model.
Validate their grain and relationship before combining them. Do not add
both tables together because that may double-count the same collection.

## Step 1 --- Validate the data

``` sql
SELECT *
FROM `ecommerce_gold.fact_cod_collections`
LIMIT 20;
```

``` sql
SELECT
    collection_status,
    COUNT(*) AS collection_count,
    SUM(expected_amount) AS expected_amount,
    SUM(collected_amount) AS collected_amount
FROM `ecommerce_gold.fact_cod_collections`
GROUP BY collection_status
ORDER BY collection_count DESC;
```

``` sql
SELECT
    remittance_status,
    COUNT(*) AS remittance_count,
    SUM(remitted_amount) AS remitted_amount
FROM `ecommerce_gold.fact_cod_remittances`
GROUP BY remittance_status
ORDER BY remittance_count DESC;
```

## Step 2 --- Create KPI questions

### KPI 1: COD Collection Records

``` sql
SELECT
    COUNT(DISTINCT collection_id) AS cod_collection_records
FROM `ecommerce_gold.fact_cod_collections`;
```

### KPI 2: Expected COD Amount

``` sql
SELECT
    SUM(expected_amount) AS expected_cod_amount
FROM `ecommerce_gold.fact_cod_collections`;
```

### KPI 3: Collected COD Amount

``` sql
SELECT
    SUM(collected_amount) AS collected_cod_amount
FROM `ecommerce_gold.fact_cod_collections`;
```

### KPI 4: Collection Difference

``` sql
SELECT
    SUM(expected_amount - collected_amount) AS collection_difference
FROM `ecommerce_gold.fact_cod_collections`;
```

This is an amount difference, not automatically the pending amount.
Confirm how cancelled, failed, and partially collected records are
represented.

### KPI 5: Total Remitted Amount

``` sql
SELECT
    SUM(remitted_amount) AS total_remitted_amount
FROM `ecommerce_gold.fact_cod_remittances`;
```

Use only successful remittances if the business KPI is cash actually
received:

``` sql
SELECT
    SUM(remitted_amount) AS successful_remitted_amount
FROM `ecommerce_gold.fact_cod_remittances`
WHERE LOWER(TRIM(remittance_status)) IN ('success', 'completed', 'remitted');
```

Replace the example status values with validated labels.

## Step 3 --- Create charts

### Chart 1: Collection status

``` sql
SELECT
    collection_status,
    COUNT(DISTINCT collection_id) AS collections,
    SUM(expected_amount) AS expected_amount,
    SUM(collected_amount) AS collected_amount
FROM `ecommerce_gold.fact_cod_collections`
GROUP BY collection_status
ORDER BY collections DESC;
```

### Chart 2: Remittance status

``` sql
SELECT
    remittance_status,
    COUNT(DISTINCT remittance_id) AS remittances,
    SUM(remitted_amount) AS remitted_amount
FROM `ecommerce_gold.fact_cod_remittances`
GROUP BY remittance_status
ORDER BY remittances DESC;
```

### Chart 3: Daily COD collection trend

``` sql
SELECT
    DATE(collected_at) AS collection_date,
    COUNT(DISTINCT collection_id) AS collection_count,
    SUM(collected_amount) AS collected_amount
FROM `ecommerce_gold.fact_cod_collections`
WHERE collected_at IS NOT NULL
GROUP BY collection_date
ORDER BY collection_date;
```

### Chart 4: Daily remittance trend

``` sql
SELECT
    DATE(remittance_date) AS remittance_date,
    COUNT(DISTINCT remittance_id) AS remittance_count,
    SUM(remitted_amount) AS remitted_amount
FROM `ecommerce_gold.fact_cod_remittances`
WHERE remittance_date IS NOT NULL
GROUP BY remittance_date
ORDER BY remittance_date;
```

### Chart 5: COD collections by logistics partner

``` sql
SELECT
    lp.partner_name,
    COUNT(DISTINCT c.collection_id) AS collections,
    SUM(c.expected_amount) AS expected_amount,
    SUM(c.collected_amount) AS collected_amount
FROM `ecommerce_gold.fact_cod_collections` c
LEFT JOIN `ecommerce_gold.fact_logistics_shipments` ls
    ON c.logistics_shipment_id = ls.logistics_shipment_id
LEFT JOIN `ecommerce_gold.dim_logistics_partner` lp
    ON ls.logistics_partner_key = lp.logistics_partner_key
GROUP BY lp.partner_name
ORDER BY collected_amount DESC;
```

This query assumes `fact_cod_collections.logistics_shipment_id` is
populated and matches `fact_logistics_shipments.logistics_shipment_id`.
Validate that relationship before using the result.

### Chart 6: Remittance detail

``` sql
SELECT
    remittance_id,
    logistics_partner_key,
    collection_id,
    remittance_date,
    remitted_amount,
    bank_reference,
    remittance_status
FROM `ecommerce_gold.fact_cod_remittances`
ORDER BY remittance_date DESC
LIMIT 500;
```

## Step 4 --- Assemble the dashboard

1.  Create **COD Collection and Remittance**.
2.  Add collection count, expected amount, collected amount, collection
    difference, and remitted amount KPI cards.
3.  Add collection and remittance status charts.
4.  Add daily collection and remittance trends.
5.  Add logistics partner collection comparison.
6.  Add remittance detail table.
7.  Add date and logistics partner filters where supported.
8.  Save and test with `user1`.

**Important:** Do not calculate pending remittance as total collections
minus total remittances until remittances have been matched to
collection IDs and partial remittances have been handled. A
partner-level comparison is useful operationally but is not a complete
transaction reconciliation.

**Business decisions:** Follow up on uncollected COD, delayed
remittances, and partner-level collection differences.

------------------------------------------------------------------------

# 8. Dashboard 7 --- Returns, Refunds and Replacements

## Business purpose

Monitor return requests, reasons, refund processing, reverse logistics,
and replacement activity.

### Gold tables used

-   `ecommerce_gold.fact_return_requests`
-   `ecommerce_gold.fact_refunds`
-   `ecommerce_gold.fact_reverse_logistics`
-   `ecommerce_gold.fact_orders`
-   `ecommerce_gold.fact_order_items`
-   `ecommerce_gold.fact_shipments`
-   `ecommerce_gold.fact_seller_settlement_lines`
-   `ecommerce_gold.dim_product`
-   `ecommerce_gold.dim_seller`
-   `ecommerce_gold.dim_marketplace`

## Step 1 --- Validate the data

``` sql
SELECT *
FROM `ecommerce_gold.fact_return_requests`
LIMIT 20;
```

``` sql
SELECT
    request_type,
    request_status,
    COUNT(*) AS request_count
FROM `ecommerce_gold.fact_return_requests`
GROUP BY request_type, request_status
ORDER BY request_count DESC;
```

``` sql
SELECT
    reason,
    COUNT(*) AS return_requests
FROM `ecommerce_gold.fact_return_requests`
GROUP BY reason
ORDER BY return_requests DESC;
```

``` sql
SELECT
    refund_status,
    COUNT(*) AS refund_count,
    SUM(refund_amount) AS refund_amount
FROM `ecommerce_gold.fact_refunds`
GROUP BY refund_status
ORDER BY refund_count DESC;
```

## Step 2 --- Create KPI questions

### KPI 1: Total Return Requests

``` sql
SELECT
    COUNT(DISTINCT request_id) AS total_return_requests
FROM `ecommerce_gold.fact_return_requests`;
```

### KPI 2: Returned Orders

``` sql
SELECT
    COUNT(DISTINCT order_id) AS returned_orders
FROM `ecommerce_gold.fact_return_requests`;
```

### KPI 3: Replacement Requests

``` sql
SELECT
    COUNT(DISTINCT request_id) AS replacement_requests
FROM `ecommerce_gold.fact_return_requests`
WHERE LOWER(TRIM(request_type)) = 'replacement';
```

Confirm the replacement label in Step 1.

### KPI 4: Processed Refund Amount

``` sql
SELECT
    SUM(refund_amount) AS processed_refund_amount
FROM `ecommerce_gold.fact_refunds`
WHERE LOWER(TRIM(refund_status)) IN ('success', 'processed', 'completed');
```

Replace example statuses with the actual completed statuses in your
data.

### KPI 5: Reverse Logistics Records

``` sql
SELECT
    COUNT(DISTINCT reverse_id) AS reverse_logistics_records
FROM `ecommerce_gold.fact_reverse_logistics`;
```

### KPI 6: Average Reverse Pickup-to-Receipt Time

``` sql
SELECT
    AVG(DATE_DIFF(
        DATE(received_date),
        DATE(pickup_date),
        DAY
    )) AS average_reverse_processing_days
FROM `ecommerce_gold.fact_reverse_logistics`
WHERE pickup_date IS NOT NULL
  AND received_date IS NOT NULL
  AND DATE(received_date) >= DATE(pickup_date);
```

## Step 3 --- Create charts

### Chart 1: Return request status

``` sql
SELECT
    request_status,
    COUNT(DISTINCT request_id) AS requests
FROM `ecommerce_gold.fact_return_requests`
GROUP BY request_status
ORDER BY requests DESC;
```

### Chart 2: Return reasons

``` sql
SELECT
    reason,
    COUNT(DISTINCT request_id) AS return_requests
FROM `ecommerce_gold.fact_return_requests`
GROUP BY reason
ORDER BY return_requests DESC
LIMIT 20;
```

### Chart 3: Return request type

``` sql
SELECT
    request_type,
    COUNT(DISTINCT request_id) AS requests
FROM `ecommerce_gold.fact_return_requests`
GROUP BY request_type
ORDER BY requests DESC;
```

### Chart 4: Refund status

``` sql
SELECT
    refund_status,
    COUNT(DISTINCT refund_id) AS refunds,
    SUM(refund_amount) AS refund_amount
FROM `ecommerce_gold.fact_refunds`
GROUP BY refund_status
ORDER BY refunds DESC;
```

### Chart 5: Daily return request trend

``` sql
SELECT
    d.full_date AS request_date,
    COUNT(DISTINCT r.request_id) AS return_requests
FROM `ecommerce_gold.fact_return_requests` r
LEFT JOIN `ecommerce_gold.dim_date` d
    ON r.request_date_key = d.date_key
GROUP BY request_date
ORDER BY request_date;
```

### Chart 6: Reverse logistics status

``` sql
SELECT
    return_type,
    pickup_status,
    COUNT(DISTINCT reverse_id) AS reverse_records
FROM `ecommerce_gold.fact_reverse_logistics`
GROUP BY return_type, pickup_status
ORDER BY reverse_records DESC;
```

### Chart 7: Product-wise return requests

``` sql
SELECT
    p.product_name,
    COUNT(DISTINCT r.request_id) AS return_requests
FROM `ecommerce_gold.fact_return_requests` r
LEFT JOIN `ecommerce_gold.dim_product` p
    ON r.product_key = p.product_key
GROUP BY p.product_name
ORDER BY return_requests DESC
LIMIT 30;
```

### Chart 8: Pending return cases

``` sql
SELECT
    request_id,
    order_id,
    order_item_id,
    request_type,
    reason,
    request_status,
    requested_at
FROM `ecommerce_gold.fact_return_requests`
WHERE LOWER(TRIM(request_status)) NOT IN ('completed', 'closed', 'rejected')
ORDER BY requested_at DESC
LIMIT 500;
```

This is an example open-case definition. Confirm which statuses are
terminal in your business process.

## Step 4 --- Assemble the dashboard

1.  Create **Returns, Refunds and Replacements**.
2.  Add return request, returned order, replacement, processed refund,
    and reverse logistics KPI cards.
3.  Add return status, return reasons, and request type charts.
4.  Add refund status and daily return trend.
5.  Add reverse logistics status and product-wise return analysis.
6.  Add pending return detail.
7.  Add date, product, seller, and marketplace filters where supported
    by the query.
8.  Save and test with `user1`.

**Business decisions:** Investigate high-return products, improve
product quality and descriptions, and reduce refund and
reverse-logistics delays.

------------------------------------------------------------------------

# 9. Metabase: How to create each SQL question

Repeat this workflow for every query in this document.

1.  Sign in to Metabase.
2.  Open **New → SQL query** (sometimes labelled **SQL**).
3.  Select the existing BigQuery database connection.
4.  Paste one SQL query.
5.  Select **Run**.
6.  Confirm the result columns and values look correct.
7.  Select **Visualization**.
8.  Choose the recommended visualization:
    -   One KPI value: **Number**
    -   Daily trend: **Line**
    -   Category comparison: **Bar**
    -   Status share: **Donut**
    -   Detailed records: **Table**
9.  Configure the X-axis, Y-axis, labels, and number formatting.
10. Select **Save**.
11. Enter a clear question name, such as `KPI - Total Orders`.
12. Save it in the matching dashboard collection.

## 9.1 Create a dashboard

1.  Open the relevant collection.
2.  Select **New → Dashboard**.
3.  Enter the dashboard name.
4.  Select **Create**.
5.  Select **Add cards**.
6.  Choose the saved questions for that dashboard.
7.  Arrange KPI cards across the top.
8.  Place trend charts and comparisons below.
9.  Add detail tables near the bottom.
10. Add dashboard filters.
11. Connect each filter to the appropriate card field.
12. Save the dashboard.

## 9.2 Recommended dashboard layout

A consistent layout makes all seven dashboards easier to use:

-   **Top row:** 4--6 important KPI cards.
-   **Second row:** Main trends and status distribution.
-   **Third row:** Marketplace, seller, warehouse, gateway, or partner
    comparisons.
-   **Bottom row:** Operational detail and investigation tables.

Do not place every chart on the first screen. Prioritize the metrics
that drive decisions.

## 9.3 Number formatting

For currency fields: - Use INR (₹) formatting if available. - Use a
consistent decimal policy. - Label amounts clearly as INR. - Avoid
mixing rupees, thousands, lakhs, and crores without indicating the unit.

For percentage fields: - Format as percentages. - Confirm whether the
SQL returns a value from 0--1 or 0--100 before applying percentage
formatting.

For counts: - Use whole numbers. - Use distinct business IDs where
required.

------------------------------------------------------------------------

# 10. Final validation checklist

Before sharing dashboards with business users, complete these checks.

## Data validation

-   [ ] All seven dashboards query the existing `ecommerce_gold`
    dataset.
-   [ ] All table and column names have been verified.
-   [ ] Actual order, payment, refund, settlement, shipment, COD, and
    return statuses have been inspected.
-   [ ] Duplicate business IDs have been investigated.
-   [ ] Financial totals have been checked against source or control
    totals.
-   [ ] Fact-table joins do not multiply amounts or counts.
-   [ ] COD collection-to-remittance matching logic has been verified.
-   [ ] Date fields and time zones have been checked.

## Metabase validation

-   [ ] All SQL questions are saved in the correct collection.
-   [ ] All seven dashboards have been created.
-   [ ] Visualizations use the correct chart type.
-   [ ] KPI cards show the expected units and number formats.
-   [ ] Dashboard filters are connected to the correct fields.
-   [ ] Dashboard titles and chart titles are understandable to business
    users.
-   [ ] `user1` can view the intended dashboards.
-   [ ] `user1` cannot access unauthorized data or collections.
-   [ ] Dashboard results have been tested using the `user1` account.

## Business sign-off

-   [ ] KPI definitions are agreed with the business owner.
-   [ ] Success, failure, delivered, cancelled, completed, and pending
    statuses are confirmed.
-   [ ] Financial calculations and matching rules are approved.
-   [ ] The reporting period and date logic are documented.
-   [ ] Business users understand what action to take when a KPI becomes
    abnormal.

------------------------------------------------------------------------

# 11. Recommended build order

Build and validate one dashboard at a time:

1.  Sales and Order Performance
2.  Payments and Financial Reconciliation
3.  Seller Settlement and Profitability
4.  Inventory and Warehouse Operations
5.  Logistics and Delivery Performance
6.  COD Collection and Remittance
7.  Returns, Refunds and Replacements

For each dashboard:

**Validate tables → Run KPI SQL → Save KPI questions → Run chart SQL →
Save chart questions → Create dashboard → Add filters → Test with
`user1` → Obtain business validation.**

This sequence keeps the implementation controlled and makes it easier to
find SQL or data-quality problems before they affect the next dashboard.
