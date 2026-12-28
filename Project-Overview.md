# E-Commerce Data Engineering & Business Intelligence Project
## End-to-End Business Requirements, KPI Framework & Dashboard Documentation

**Project:** E-Commerce Data Platform  
**Cloud Platform:** Google Cloud Platform (GCP)  
**Source Database:** Microsoft SQL Server  
**Data Processing:** Python, PySpark  
**Orchestration:** Apache Airflow / Cloud Composer  
**Storage:** Google Cloud Storage (GCS)  
**Analytics:** BigQuery  
**Visualization:** Metabase  
**Gold Dataset:** `ecommerce_gold`  
**Region:** `asia-south1`

---

# 1. Executive Summary

Modern e-commerce businesses operate across multiple marketplaces, sellers, payment gateways, warehouses, and logistics partners. Every customer order generates business transactions across several systems, including order management, payment processing, inventory management, seller settlements, shipping, delivery, and returns.

When these systems operate independently, business teams struggle to obtain a unified view of their operations. Payment records may not match bank statements, seller settlements may contain incorrect deductions, inventory may not reflect actual availability, and delivery failures may go unnoticed.

The objective of this project is to build an end-to-end e-commerce data engineering and business intelligence platform that integrates data from multiple operational databases, processes it through a cloud-based data pipeline, and provides business users with reliable dashboards.

The project uses SQL Server as the source system, Apache Airflow for pipeline orchestration, GCS for cloud storage, PySpark for data transformation, BigQuery for analytical storage, and Metabase for business reporting.

The final solution provides seven business dashboards covering sales, payments, seller settlements, inventory, logistics, cash-on-delivery collections, and returns.

The platform is designed to help management identify revenue leakage, improve operational efficiency, monitor financial reconciliation, reduce delivery failures, control inventory, and understand seller and marketplace profitability.

# 2. Business Problem Statement

## 2.1 Existing business challenges

Consider an e-commerce company operating across marketplaces such as Flipkart, Amazon, Meesho, Myntra, and Walmart.

The company receives orders from customers, processes payments through gateways such as PayU and Razorpay, manages warehouse inventory, assigns deliveries to logistics partners, and settles payments with sellers.

Each business process generates data in a different operational system.

This creates several business challenges:

| Business area | Existing problem | Business impact |
|---|---|---|
| Sales and orders | No consolidated order visibility across marketplaces | Difficult to monitor revenue and order performance |
| Payments | Gateway transactions may not match order records | Payment failures and revenue leakage |
| Reconciliation | Bank statements and internal payment records are difficult to compare | Financial mismatches and delayed investigation |
| Seller settlements | Commission, fees, refunds, and deductions are calculated separately | Incorrect seller payouts |
| Inventory | Warehouse stock and reserved quantities are not consistently monitored | Stockouts and excess inventory |
| Logistics | Shipment and delivery events are spread across systems | Delayed deliveries and poor customer experience |
| COD | Collected cash may not be remitted by logistics partners on time | Cash flow and financial control problems |
| Returns | Return requests, pickups, refunds, and replacements are difficult to track together | Increased operational costs |

## 2.2 Core business problem

The main business problem is the absence of a centralized analytical platform that provides a consistent and reliable view of the complete e-commerce business lifecycle.

The company needs a solution that can answer questions such as:

- How much revenue are we generating?
- Which marketplace generates the highest revenue?
- How many orders are successfully delivered?
- How much money has been collected from customers?
- Are payment gateway transactions matching internal records?
- How much money is pending for reconciliation?
- Are sellers receiving the correct settlement amounts?
- Which products have low inventory?
- Which logistics partners have high delivery failure rates?
- How much COD money is pending for remittance?
- How much revenue is lost due to cancellations and returns?

This project addresses these challenges by building a centralized data warehouse and business intelligence platform.

# 3. Project Objectives

The primary objectives are:

1. Integrate data from existing OMS, Payment, Warehouse, and Logistics databases.
2. Build automated initial and incremental data ingestion pipelines.
3. Store raw and processed data in Google Cloud Storage.
4. Transform data using PySpark and maintain a structured Silver layer.
5. Create analytical Gold tables in BigQuery.
6. Implement data quality checks for nulls, duplicates, invalid records, and inconsistent relationships.
7. Monitor business transactions across the complete order lifecycle.
8. Build seven Metabase dashboards for business users.
9. Provide actionable insights into revenue, payments, settlements, inventory, delivery, COD, and returns.
10. Enable business teams to identify problems and take corrective actions using data.

# 4. End-to-End Data Architecture

## 4.1 Architecture flow

SQL Server operational databases  
→ Apache Airflow / Cloud Composer  
→ Google Cloud Storage Bronze Layer  
→ PySpark Transformation  
→ Google Cloud Storage Silver Layer  
→ BigQuery External / BigLake Tables  
→ BigQuery Gold Layer  
→ Metabase Dashboards

## 4.2 Technology responsibilities

| Technology | Responsibility |
|---|---|
| SQL Server | Stores operational e-commerce data |
| Python | Data generation, ingestion utilities, and validation |
| Apache Airflow | Orchestrates ingestion and transformation workflows |
| Google Cloud Storage | Stores Bronze and Silver data |
| PySpark | Performs cleansing, standardization, validation, and transformation |
| Delta Lake | Supports structured Silver-layer data and versioning |
| BigQuery | Stores analytical Gold tables and executes reporting queries |
| Metabase | Provides dashboards and business insights |
| Docker | Runs services such as Airflow and Metabase in containers |
| Git / GitHub | Maintains source code, SQL scripts, and documentation |

## 4.3 Data layers

**Bronze Layer**

Purpose: Preserve source data with minimal changes.

Responsibilities:
- Ingest data from existing SQL Server databases.
- Preserve source columns and business identifiers.
- Track ingestion timestamps and watermarks.
- Support initial and incremental loads.
- Retain source information for investigation and reprocessing.

**Silver Layer**

Purpose: Create cleaned, standardized, and reliable datasets.

Responsibilities:
- Handle null values and duplicates.
- Standardize timestamps and data types.
- Validate primary and foreign key relationships.
- Apply business transformations.
- Handle schema changes.
- Maintain Delta Lake tables.

**Gold Layer**

Purpose: Provide business-ready analytical tables.

Responsibilities:
- Create dimensions and fact tables.
- Apply business-level transformations.
- Maintain consistent analytical keys.
- Support reporting and KPI calculations.
- Provide data to Metabase.

# 5. Seven Business Dashboards

The seven dashboards represent different business functions. Together, they provide an end-to-end view of the e-commerce operation.

---

# Dashboard 1: Sales & Order Performance

## 1.1 Business objective

The Sales & Order Performance dashboard provides management with a consolidated view of customer orders, sales revenue, marketplace performance, and order fulfilment status.

The business needs to understand how much revenue is being generated, which marketplaces are performing well, and how many orders are successfully completed.

## 1.2 Business problems

- No single view of total orders across marketplaces.
- Difficult to compare marketplace revenue.
- Lack of visibility into cancelled and delivered orders.
- No consistent measurement of average order value.
- Difficult to identify sales trends and declining performance.

## 1.3 Key Performance Indicators

| KPI | Business meaning | Calculation |
|---|---|---|
| Total Orders | Total number of distinct customer orders | COUNT(DISTINCT order_id) |
| Total Order Value | Total value of orders | SUM(total_amount) |
| Average Order Value (AOV) | Average value per order | Total Order Value / Total Orders |
| Delivered Orders | Orders successfully delivered | Count of delivered orders |
| Cancelled Orders | Orders cancelled | Count of cancelled orders |
| Delivery Rate | Percentage of orders delivered | Delivered Orders / Eligible Orders × 100 |
| Cancellation Rate | Percentage of orders cancelled | Cancelled Orders / Total Orders × 100 |

*Eligible order populations and actual status values must be validated before implementing delivery and cancellation rates.*

## 1.4 Dashboard visualizations

1. Total Orders – KPI card.
2. Total Order Value – KPI card.
3. Average Order Value – KPI card.
4. Delivered Orders – KPI card.
5. Cancelled Orders – KPI card.
6. Order Status Distribution – Donut chart.
7. Daily Order Trend – Line chart.
8. Marketplace Revenue Comparison – Bar chart.
9. Marketplace Order Performance – Table.
10. Order Performance Over Time – Trend chart.

## 1.5 Business questions answered

- How many orders are being generated?
- Which marketplace contributes the most revenue?
- Are sales increasing or decreasing?
- What percentage of orders are cancelled?
- How many orders are successfully delivered?
- What is the average customer order value?

## 1.6 How the business can solve problems

- If cancellation rates increase, investigate payment failures, product availability, and order processing.
- If marketplace revenue decreases, review seller listings, pricing, and marketplace campaigns.
- If AOV decreases, investigate product mix and promotional strategies.
- If delivered orders decline, coordinate with warehouse and logistics teams.

## 1.7 Gold tables

- `fact_orders`
- `fact_order_items`
- `fact_order_status_events`
- `fact_return_requests`
- `dim_customer`
- `dim_product`
- `dim_marketplace`
- `dim_date`

**Expected business outcome:** Better sales visibility, improved marketplace performance monitoring, and faster identification of order-processing problems.

---

# Dashboard 2: Payments & Financial Reconciliation

## 2.1 Business objective

The Payments & Financial Reconciliation dashboard monitors customer payment transactions, gateway performance, payment failures, refunds, bank statement matching, and reconciliation differences.

Its main purpose is to ensure that the money recorded in the e-commerce platform matches the money processed by payment gateways and financial institutions.

## 2.2 Business problems

- Payment gateway transactions may not match internal payment records.
- Customers may be charged even when an order is not successfully processed.
- Payment failures may increase without being detected.
- Refunds may remain pending.
- Bank statements may contain unmatched transactions.
- Financial reconciliation may require manual investigation.

## 2.3 Key Performance Indicators

| KPI | Business meaning | Calculation |
|---|---|---|
| Total Transactions | Number of distinct payment transactions | COUNT(DISTINCT payment_id) |
| Successful Payments | Successfully completed transactions | Count of successful transactions |
| Failed Payments | Failed transactions | Count of failed transactions |
| Payment Success Rate | Percentage of successful transactions | Successful / Total × 100 |
| Successful Payment Value | Value of successful payments | SUM(transaction_amount) for successful transactions |
| Total Refund Amount | Value of refunds | SUM(refund_amount), with refund status clearly defined |
| Pending Reconciliation | Value of unresolved reconciliation differences | SUM(expected_amount - rcn_amount), subject to business rules |
| Unmatched Bank Entries | Bank entries without a confirmed internal match | Count of unmatched statement lines |

## 2.4 Dashboard visualizations

1. Total Transactions – KPI card.
2. Successful Payments – KPI card.
3. Failed Payments – KPI card.
4. Payment Success Rate – KPI card.
5. Successful Payment Value – KPI card.
6. Refund Amount – KPI card.
7. Gateway Performance – Bar chart.
8. Payment Mode Distribution – Donut chart.
9. Daily Payment Trend – Line chart.
10. Payment Failure Analysis – Bar chart.
11. Refund Status Distribution – Donut chart.
12. Reconciliation Status – Bar chart.
13. Unmatched Bank Transactions – Detail table.

## 2.5 Business questions answered

- Which payment gateway processes the highest number of transactions?
- Which gateway has the highest failure rate?
- How much money has been successfully collected?
- How much money is pending reconciliation?
- Which refunds are still pending?
- Are internal payment records matching bank statements?
- Which payment modes are most frequently used?

## 2.6 How the business can solve problems

- If a gateway's failure rate increases, investigate gateway outages and transaction errors.
- If reconciliation differences increase, investigate missing transactions, incorrect references, and amount mismatches.
- If refunds remain pending, assign them to the finance team for investigation.
- If bank entries remain unmatched, investigate using UTR numbers, gateway transaction IDs, and bank references.
- If payment success rates decline, evaluate gateway performance and alternative payment providers.

## 2.7 Gold tables

- `fact_payment_transactions`
- `fact_payment_attempts`
- `fact_refunds`
- `fact_bank_statement_lines`
- `fact_fund_account_transactions`
- `fact_rcn_records`
- `dim_payment_method`
- `dim_fund_account`

**Expected business outcome:** Improved financial control, faster reconciliation, reduced payment leakage, and better gateway monitoring.

---

# Dashboard 3: Seller Settlement & Profitability

## 3.1 Business objective

The Seller Settlement & Profitability dashboard helps management understand how much revenue is generated by sellers, how much commission is earned by the marketplace, what deductions are applied, and how much money is payable to sellers.

E-commerce marketplaces must calculate seller payouts accurately after considering commission, fees, taxes, refunds, and other adjustments.

## 3.2 Business problems

- Incorrect seller settlement calculations.
- Lack of visibility into marketplace commissions.
- Difficulty tracking seller payout status.
- Refund adjustments may not be reflected correctly.
- Seller profitability is difficult to compare.
- Pending payouts can affect seller relationships.

## 3.3 Key Performance Indicators

| KPI | Business meaning | Calculation |
|---|---|---|
| Total Seller Sales | Gross sales generated by sellers | SUM(gross_sales_amount) |
| Total Commission | Commission earned by the marketplace | SUM(commission_amount) |
| Other Fees | Additional fees charged | SUM(other_fees) |
| Tax Deductions | Total tax deductions | SUM(tax_deductions) |
| Refund Adjustments | Refund-related settlement adjustments | SUM(refund_adjustment) |
| Net Payable | Amount payable to sellers | SUM(expected_payable) |
| Total Payout Amount | Actual amount paid to sellers | SUM(payout_amount) |
| Pending Settlements | Settlement amount not yet completed | Based on validated settlement statuses |
| Marketplace Margin | Revenue retained by marketplace | Commission and applicable fees less relevant costs |

*Marketplace margin is not the same as seller profit. The definition must specify which marketplace costs are included.*

## 3.4 Dashboard visualizations

1. Total Seller Sales – KPI card.
2. Total Commission – KPI card.
3. Net Payable – KPI card.
4. Total Payouts – KPI card.
5. Pending Settlements – KPI card.
6. Seller-wise Sales – Bar chart.
7. Seller-wise Commission – Bar chart.
8. Marketplace Commission Comparison – Bar chart.
9. Settlement Status Distribution – Donut chart.
10. Settlement Trend – Line chart.
11. Seller Payout Status – Table.
12. Top Performing Sellers – Ranking table.

## 3.5 Business questions answered

- Which sellers generate the highest sales?
- Which marketplace earns the highest commission?
- How much money is payable to sellers?
- How much has already been paid?
- Which settlements are pending?
- Which sellers have high refund adjustments?
- Are seller payouts consistent with settlement calculations?

## 3.6 How the business can solve problems

- If seller payouts are delayed, identify pending settlement batches and assign them to finance.
- If commission values differ, investigate commission rules and seller listing agreements.
- If refund adjustments increase, investigate product quality and return patterns.
- If a seller's sales decline, review listing availability, pricing, and order performance.
- If payout amounts do not match net payable amounts, investigate the payout and settlement records.

## 3.7 Gold tables

- `fact_seller_settlement_batches`
- `fact_seller_settlement_lines`
- `fact_seller_payouts`
- `bridge_seller_listing`
- `dim_seller`
- `dim_marketplace`
- `dim_product`

**Expected business outcome:** Accurate seller settlements, improved commission visibility, reduced payout disputes, and better seller performance monitoring.

---

# Dashboard 4: Inventory & Warehouse Operations

## 4.1 Business objective

The Inventory & Warehouse dashboard monitors available inventory, reserved stock, damaged stock, warehouse movements, and order fulfilment operations.

The goal is to ensure that products are available when customers place orders and that warehouse operations are running efficiently.

## 4.2 Business problems

- Stockouts can result in lost sales.
- Excess inventory increases storage costs.
- Reserved and available stock may be confused.
- Damaged inventory may remain unnoticed.
- Warehouse picking and packing delays can affect dispatch.
- Inventory movement records may not match current stock.

## 4.3 Key Performance Indicators

| KPI | Business meaning | Calculation |
|---|---|---|
| Total Inventory | Total units held in warehouses | SUM(total_quantity) |
| Available Inventory | Units available for sale | SUM(available_quantity) |
| Reserved Inventory | Units reserved for orders | SUM(reserved_quantity) |
| Damaged Inventory | Damaged units | SUM(damaged_quantity) |
| Low Stock Products | Products below their replenishment threshold | Count of products below defined threshold |
| Warehouse Count | Number of warehouses | COUNT(DISTINCT warehouse_id) |
| Picking Operations | Number of picking operations | COUNT(DISTINCT operation_id) |
| Packing Completion Rate | Percentage of completed packing operations | Completed / Total × 100 |

*Low-stock thresholds must come from a defined business rule. They should not be invented from the current stock quantity.*

## 4.4 Dashboard visualizations

1. Total Inventory – KPI card.
2. Available Inventory – KPI card.
3. Reserved Inventory – KPI card.
4. Damaged Inventory – KPI card.
5. Low Stock Products – KPI card.
6. Inventory by Warehouse – Bar chart.
7. Inventory by Product Category – Bar chart.
8. Warehouse Stock Distribution – Table.
9. Inventory Movement Trend – Line chart.
10. Picking and Packing Status – Donut chart.
11. Warehouse Fulfilment Performance – Bar chart.
12. Damaged Inventory by Product – Table.

## 4.5 Business questions answered

- How much stock is available?
- Which warehouses have the highest inventory?
- Which products are running out of stock?
- How much inventory is damaged?
- Which warehouse has the highest fulfilment workload?
- Are picking and packing operations being completed efficiently?

## 4.6 How the business can solve problems

- If available stock falls below the threshold, initiate replenishment.
- If damaged stock increases, investigate storage and handling processes.
- If a warehouse has excessive inventory, consider redistribution.
- If packing delays increase, review warehouse staffing and operational capacity.
- If inventory movements do not match current stock, investigate missing or duplicate movement records.

## 4.7 Gold tables

- `fact_inventory_current`
- `fact_inventory_movements`
- `fact_warehouse_orders`
- `fact_picking_packing`
- `dim_warehouse`
- `dim_product`
- `dim_category`

**Expected business outcome:** Better stock availability, reduced inventory losses, improved warehouse efficiency, and fewer order cancellations caused by stock problems.

---

# Dashboard 5: Logistics & Delivery Performance

## 5.1 Business objective

The Logistics & Delivery dashboard monitors shipments, courier partners, shipment tracking events, delivery attempts, freight costs, and delivery performance.

The objective is to understand whether orders are reaching customers on time and identify logistics partners responsible for delivery delays or failures.

## 5.2 Business problems

- Delivery delays reduce customer satisfaction.
- Failed delivery attempts increase operational costs.
- Courier performance is difficult to compare.
- Shipment tracking data is distributed across systems.
- Freight expenses are difficult to monitor.
- Undelivered shipments may remain unresolved.

## 5.3 Key Performance Indicators

| KPI | Business meaning | Calculation |
|---|---|---|
| Total Shipments | Number of distinct shipments | COUNT(DISTINCT shipment_id) |
| Delivered Shipments | Shipments successfully delivered | Count of delivered shipments |
| In-Transit Shipments | Shipments currently in transit | Count based on validated status |
| Failed Delivery Attempts | Number of failed attempts | Count of failed delivery attempts |
| Delivery Success Rate | Percentage of delivered shipments | Delivered / Eligible Shipments × 100 |
| Average Delivery Time | Average time between dispatch and delivery | AVG(actual_delivery_date - dispatch_date) |
| Total Shipping Cost | Total recorded freight cost | SUM(shipping_cost) |
| Average Shipping Cost | Average cost per shipment | Total Shipping Cost / Total Shipments |

*Delivery success must be calculated at shipment grain, not by counting tracking events. Delivery time should exclude records without valid dispatch and delivery timestamps.*

## 5.4 Dashboard visualizations

1. Total Shipments – KPI card.
2. Delivered Shipments – KPI card.
3. In-Transit Shipments – KPI card.
4. Failed Delivery Attempts – KPI card.
5. Delivery Success Rate – KPI card.
6. Average Delivery Time – KPI card.
7. Shipment Status Distribution – Donut chart.
8. Courier Partner Performance – Bar chart.
9. Daily Shipment Trend – Line chart.
10. Delivery Attempts by Partner – Bar chart.
11. Shipping Cost by Partner – Bar chart.
12. Delayed Shipments – Detail table.

## 5.5 Business questions answered

- Which courier partner delivers the most shipments?
- Which logistics partner has the highest delivery failure rate?
- How many shipments are currently in transit?
- What is the average delivery time?
- Which locations experience frequent delivery delays?
- How much money is spent on shipping?
- Which shipments require immediate attention?

## 5.6 How the business can solve problems

- If delivery times increase, review courier service levels and dispatch processes.
- If delivery attempts fail frequently, investigate address quality and customer availability.
- If a courier partner performs poorly, review the contract or allocate shipments to better-performing partners.
- If freight costs increase, compare shipping costs across logistics partners.
- If shipments remain in transit too long, escalate them for investigation.

## 5.7 Gold tables

- `fact_shipments`
- `fact_shipment_tracking_events`
- `fact_logistics_shipments`
- `fact_delivery_attempts`
- `fact_logistics_invoices`
- `dim_logistics_partner`
- `dim_warehouse`
- `dim_date`

**Expected business outcome:** Improved on-time delivery, reduced shipping costs, better courier accountability, and improved customer satisfaction.

---

# Dashboard 6: Cash on Delivery (COD) Collection & Remittance

## 6.1 Business objective

The COD Collection & Remittance dashboard monitors cash collected by logistics partners from customers and the amount subsequently remitted to the company's bank or fund accounts.

This dashboard is particularly important because COD transactions involve physical cash collection and subsequent financial transfer.

The business must ensure that the amount collected by the courier partner is correctly remitted.

## 6.2 Business problems

- Cash collected may not match expected COD amounts.
- Logistics partners may delay remittances.
- Collected cash may remain pending.
- Remittance records may not match COD collections.
- Financial teams may struggle to identify missing COD transactions.

## 6.3 Key Performance Indicators

| KPI | Business meaning | Calculation |
|---|---|---|
| Total COD Orders | Number of COD orders | COUNT(DISTINCT order_id) for COD orders |
| Expected COD Amount | Amount expected from COD orders | SUM(expected_amount) |
| Collected COD Amount | Amount collected from customers | SUM(collected_amount) |
| Pending COD Amount | Expected amount not yet collected | Expected - Collected, subject to collection status |
| Total Remitted Amount | Amount remitted by logistics partners | SUM(remitted_amount) |
| Pending Remittance | Collected amount not yet remitted | Collected Amount - Matched Remitted Amount |
| COD Collection Rate | Percentage of expected COD collected | Collected / Expected × 100 |
| Remittance Rate | Percentage of collected COD remitted | Remitted / Collected × 100 |

*Collections and remittances must be matched at the correct collection or transaction grain. Do not subtract aggregated totals across duplicated joins.*

## 6.4 Dashboard visualizations

1. Total COD Orders – KPI card.
2. Expected COD Amount – KPI card.
3. Collected COD Amount – KPI card.
4. Pending COD Amount – KPI card.
5. Total Remitted Amount – KPI card.
6. Pending Remittance – KPI card.
7. COD Collection Status – Donut chart.
8. COD Remittance Status – Donut chart.
9. Logistics Partner-wise Collection – Bar chart.
10. Logistics Partner-wise Remittance – Bar chart.
11. Daily COD Collection Trend – Line chart.
12. Pending COD Remittance Details – Table.

## 6.5 Business questions answered

- How much COD money should be collected?
- How much money has actually been collected?
- How much COD money is pending?
- Which logistics partner has the highest pending remittance?
- How much collected money has reached the bank?
- Which remittances are delayed?
- Are expected and actual collection amounts matching?

## 6.6 How the business can solve problems

- If collections are lower than expected, investigate failed or incomplete COD deliveries.
- If remittances are delayed, escalate the issue to the responsible logistics partner.
- If collection and remittance values differ, investigate missing collection records and bank references.
- If one logistics partner has repeated discrepancies, perform a focused financial audit.
- If remittance rates decline, improve the remittance monitoring and escalation process.

## 6.7 Gold tables

- `fact_cod_collection_records`
- `fact_cod_collections`
- `fact_cod_remittances`
- `fact_shipments`
- `fact_logistics_shipments`
- `fact_fund_account_transactions`
- `dim_logistics_partner`
- `dim_fund_account`

**Expected business outcome:** Better cash-flow visibility, reduced COD leakage, faster remittance follow-up, and improved financial accountability.

---

# Dashboard 7: Returns, Refunds & Replacements

## 7.1 Business objective

The Returns, Refunds & Replacements dashboard monitors customer return requests, return reasons, reverse logistics, refunds, and replacement activity.

The goal is to understand why customers return products, how much money is refunded, how efficiently returns are processed, and how the returns process affects business profitability.

The platform also needs to monitor the replacement period and related financial holding rules.

## 7.2 Business problems

- High product return rates reduce profitability.
- Return reasons are not consistently analyzed.
- Refund processing may be delayed.
- Reverse logistics can increase operational expenses.
- Replacement requests may not be completed within the expected period.
- Refund adjustments may affect seller settlements.

## 7.3 Key Performance Indicators

| KPI | Business meaning | Calculation |
|---|---|---|
| Total Return Requests | Number of return requests | COUNT(DISTINCT request_id) |
| Returned Orders | Number of distinct orders with returns | COUNT(DISTINCT order_id) |
| Return Rate | Percentage of eligible orders with returns | Returned Orders / Eligible Orders × 100 |
| Total Refund Amount | Amount refunded or approved for refund | SUM(refund_amount), with status defined |
| Pending Refunds | Refunds awaiting completion | Count or amount based on refund status |
| Replacement Requests | Number of replacement requests | Count of replacement requests |
| Reverse Logistics Volume | Number of reverse logistics records | COUNT(DISTINCT reverse_id) |
| Average Return Processing Time | Average time to process a return | AVG(received_date - pickup_date), where valid |

*Return rate should use a clearly defined order or order-item denominator. Refund amounts should distinguish requested, approved, and successfully processed refunds.*

## 7.4 Dashboard visualizations

1. Total Return Requests – KPI card.
2. Returned Orders – KPI card.
3. Return Rate – KPI card.
4. Total Refund Amount – KPI card.
5. Pending Refunds – KPI card.
6. Replacement Requests – KPI card.
7. Return Request Status – Donut chart.
8. Return Reasons – Bar chart.
9. Refund Status Distribution – Donut chart.
10. Daily Return Trend – Line chart.
11. Reverse Logistics Performance – Bar chart.
12. Product-wise Return Analysis – Table.
13. Pending Return and Refund Cases – Detail table.

## 7.5 Business questions answered

- How many customers are returning products?
- Which products have the highest return rate?
- What are the most common return reasons?
- How much money is being refunded?
- Which refunds are still pending?
- How many replacement requests are open?
- Are reverse logistics operations completing efficiently?
- Are returns affecting seller settlements?

## 7.6 How the business can solve problems

- If a product has a high return rate, investigate quality, product descriptions, and seller fulfilment.
- If returns are frequently caused by damaged products, review packaging and warehouse handling.
- If refunds are delayed, escalate pending cases to the finance team.
- If reverse logistics is delayed, review courier partner performance.
- If replacements exceed the expected period, prioritize those customer cases.
- If refund adjustments increase seller settlement differences, investigate the order-to-refund-to-settlement relationship.

## 7.7 Gold tables

- `fact_return_requests`
- `fact_refunds`
- `fact_reverse_logistics`
- `fact_orders`
- `fact_order_items`
- `fact_shipments`
- `fact_seller_settlement_lines`
- `dim_product`
- `dim_seller`
- `dim_marketplace`
- `dim_date`

**Expected business outcome:** Reduced return-related losses, faster refund processing, better product quality monitoring, and improved customer experience.

---

# 6. How the Seven Dashboards Work Together

The seven dashboards should not be treated as seven independent reports. They represent connected stages of the same business transaction.

Consider a customer purchasing a product.

1. **Sales & Orders:** The customer places an order on a marketplace.
2. **Payments & Reconciliation:** The payment is processed and checked against financial records.
3. **Seller Settlement:** The seller's payable amount and marketplace commission are calculated.
4. **Inventory & Warehouse:** The product is reserved, picked, and packed.
5. **Logistics & Delivery:** The shipment is dispatched and delivered.
6. **COD Collection & Remittance:** If the order uses COD, the logistics partner collects and remits the cash.
7. **Returns, Refunds & Replacements:** If the customer requests a return or replacement, the process and associated financial adjustments are monitored.

Together, these dashboards provide management with visibility from order creation to final financial settlement and post-delivery customer service.

# 7. Business Scenarios the Project Should Solve

## Scenario 1: Payment collected but order not completed

**Problem:** A customer is charged, but the order is cancelled or not successfully processed.

**Investigation:**
- Check the order in `fact_orders`.
- Check the transaction in `fact_payment_transactions`.
- Review attempts in `fact_payment_attempts`.
- Review the reconciliation record in `fact_rcn_records`.
- Check whether a refund has been initiated or completed.

**Business result:** Identify transactions that require refund, investigation, or financial correction.

## Scenario 2: Seller payout mismatch

**Problem:** The seller's expected payout does not match the amount actually paid.

**Investigation:**
- Check `fact_seller_settlement_batches`.
- Check `fact_seller_settlement_lines`.
- Validate commissions, fees, tax deductions, and refund adjustments.
- Compare the expected payable amount with `fact_seller_payouts`.

**Business result:** Identify incorrect settlement calculations and payout discrepancies.

## Scenario 3: Warehouse stockout

**Problem:** Customers place orders for products that are not available.

**Investigation:**
- Check `fact_inventory_current`.
- Compare available, reserved, and damaged quantities.
- Review `fact_inventory_movements`.
- Review warehouse order and picking operations.

**Business result:** Improve replenishment planning and reduce stock-related cancellations.

## Scenario 4: Delivery delays

**Problem:** Orders remain in transit for longer than expected.

**Investigation:**
- Check `fact_shipments`.
- Review `fact_shipment_tracking_events`.
- Analyze `fact_delivery_attempts`.
- Compare logistics partner performance.

**Business result:** Identify underperforming courier partners and improve delivery operations.

## Scenario 5: COD remittance mismatch

**Problem:** A courier partner collects cash but does not remit the full amount.

**Investigation:**
- Check COD collection records.
- Match collection records to remittances.
- Compare collected and remitted amounts.
- Review bank and fund account transaction references.

**Business result:** Identify pending cash remittances and reduce financial leakage.

## Scenario 6: High product returns

**Problem:** A product has a high return rate.

**Investigation:**
- Analyze `fact_return_requests`.
- Group return requests by product and reason.
- Review refund records.
- Review reverse logistics records.
- Compare the affected seller and marketplace.

**Business result:** Identify product quality issues, improve listings, and reduce avoidable returns.

# 8. Data Quality & Business Validation

A dashboard is useful only when the underlying data is reliable.

The project should implement the following checks before reporting.

| Validation | Purpose |
|---|---|
| Primary key validation | Identify duplicate business records |
| Null validation | Identify missing mandatory fields |
| Foreign key validation | Verify relationships between facts and dimensions |
| Amount validation | Identify negative or inconsistent financial values |
| Date validation | Identify invalid or missing business timestamps |
| Status validation | Identify unexpected transaction and order statuses |
| Order consistency | Ensure order IDs match across related systems |
| Payment consistency | Verify payment and order relationships |
| Inventory consistency | Validate stock movement and current inventory |
| Reconciliation validation | Identify unmatched financial transactions |
| Incremental validation | Ensure new records are not duplicated across pipeline runs |
| Schema validation | Identify unexpected source schema changes |

## Important financial reporting rules

1. Never calculate revenue by joining order-level totals to multiple order-item rows without controlling the grain.
2. Never sum payment amounts after joining to multiple payment attempts without deduplication.
3. Never sum settlement batch totals after joining to multiple settlement lines.
4. Match COD collections and remittances using their actual business keys.
5. Distinguish refund requests from successfully processed refunds.
6. Validate actual status values before defining KPI filters.
7. Document the numerator, denominator, grain, and time period of every rate.

# 9. Metabase Dashboard Access & Security

The dashboards should be made available to business users based on their responsibilities.

For example:

| User / Team | Dashboard access |
|---|---|
| Management | All seven dashboards |
| Sales team | Sales & Orders |
| Finance team | Payments, Reconciliation, and Seller Settlements |
| Warehouse team | Inventory & Warehouse |
| Logistics team | Logistics & Delivery |
| COD finance team | COD Collection & Remittance |
| Customer service team | Returns, Refunds & Replacements |

The `user1` account should receive access only to the required dashboard collections and the underlying questions and data.

The Metabase BigQuery service account should remain read-only for analytical data access, with the required BigQuery Data Viewer, BigQuery Metadata Viewer, and BigQuery Job User roles.

# 10. End-to-End Project Implementation Plan

| Phase | Activity | Expected output |
|---|---|---|
| 1 | Generate or ingest operational data | Source database records |
| 2 | Configure source connections | SQL Server connectivity |
| 3 | Build Airflow ingestion DAGs | Automated data ingestion |
| 4 | Load data into Bronze | Raw cloud data |
| 5 | Transform with PySpark | Clean Silver datasets |
| 6 | Apply data quality checks | Validated analytical data |
| 7 | Expose Silver data through BigQuery | External / BigLake tables |
| 8 | Build Gold dimensions and facts | 38 Gold tables |
| 9 | Validate Gold data | Trusted reporting tables |
| 10 | Configure Metabase connection | BigQuery connectivity |
| 11 | Configure users and permissions | Controlled dashboard access |
| 12 | Build Dashboard 1 | Sales & Orders |
| 13 | Build Dashboard 2 | Payments & Reconciliation |
| 14 | Build Dashboard 3 | Seller Settlement & Profitability |
| 15 | Build Dashboard 4 | Inventory & Warehouse |
| 16 | Build Dashboard 5 | Logistics & Delivery |
| 17 | Build Dashboard 6 | COD Collection & Remittance |
| 18 | Build Dashboard 7 | Returns, Refunds & Replacements |
| 19 | Validate all KPI calculations | Business-approved reporting |
| 20 | Document and monitor the platform | Production-ready project documentation |

# 11. Final Business Value

The completed platform provides the following business benefits:

**Financial control**
- Identify payment and reconciliation mismatches.
- Track refunds and seller settlements.
- Monitor COD collections and remittances.

**Revenue visibility**
- Monitor sales across marketplaces.
- Identify high-performing products and sellers.
- Track order and revenue trends.

**Operational efficiency**
- Improve warehouse inventory visibility.
- Monitor picking, packing, and fulfilment.
- Identify logistics delays and delivery failures.

**Customer experience**
- Identify common return reasons.
- Monitor refund and replacement processing.
- Improve delivery and product quality.

**Data-driven decisions**
- Provide centralized reporting.
- Reduce manual Excel reporting.
- Improve business monitoring.
- Enable teams to take action based on measurable KPIs.

# 12. Project Conclusion

This project demonstrates how an e-commerce company can transform fragmented operational data into a centralized analytical platform using modern data engineering and business intelligence technologies.

By integrating SQL Server, Apache Airflow, Google Cloud Storage, PySpark, BigQuery, and Metabase, the platform creates a structured data pipeline that supports reliable analytical reporting.

The seven dashboards provide complete visibility into the business lifecycle, including sales, payments, reconciliation, seller profitability, warehouse inventory, logistics, COD remittance, and returns.

The ultimate goal is not simply to build dashboards. It is to solve real business problems, identify financial and operational risks, improve business efficiency, and help management make informed decisions using trusted data.

**Final deliverable:** An end-to-end e-commerce data engineering and business intelligence platform with automated data pipelines, validated Gold-layer models, controlled Metabase access, and seven business-focused dashboards.