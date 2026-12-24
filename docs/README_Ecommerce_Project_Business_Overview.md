# E-Commerce End-to-End Data Engineering Project

## Business Problems, Business Use Cases and Interview Guide

**Project type:** Synthetic e-commerce data platform and SQL
Server-to-GCP migration\
**Source systems:** SQL Server --- OMS, Payment, Warehouse and
Logistics\
**Target:** Google Cloud Storage, PySpark, Delta Lake, BigLake, BigQuery
and Metabase\
**Orchestration:** Apache Airflow 3.4 (local Docker lab); Cloud Composer
is a future managed deployment option\
**Planned source volume:** Approximately 65 GB across four databases

------------------------------------------------------------------------

## 1. Executive summary

This project simulates the data ecosystem of a large multi-seller
e-commerce marketplace similar to Amazon or Flipkart. Its operational
data is distributed across four SQL Server databases: Order Management
System (OMS), Payment, Warehouse and Logistics. Although each database
serves a different business function, their records are connected
through shared identifiers such as order ID, seller ID, product ID,
payment ID and shipment ID.

The project builds an end-to-end batch data platform to bring these
separate systems into a common cloud analytics environment. Apache
Airflow orchestrates data extraction and scheduled processing. Extracted
data is stored as Parquet in Google Cloud Storage (GCS). PySpark and
Delta Lake are used to process data through Bronze and Silver layers.
BigLake exposes Silver Delta tables to BigQuery, where native analytical
tables and fact/dimension models can be developed. Metabase provides
business dashboards.

The purpose is not simply to move data from SQL Server to GCP. It is to
make related operational and financial data available together so
business teams can investigate the complete order lifecycle, reconcile
money movement and understand operational performance.

## 2. Business context: how an e-commerce marketplace operates

A typical order touches multiple business functions:

1.  A customer places an order. OMS records the customer, seller,
    product, order and order items.
2.  The Payment system records the payment gateway transaction, UTR
    reference, bank statement, refund, commission and seller settlement
    activity.
3.  The Warehouse system allocates stock, records inventory movements,
    picks and packs items, and prepares shipments.
4.  The Logistics system tracks the carrier, delivery attempts, COD
    collection, remittance and reverse logistics.
5.  If the order is cancelled, returned or replaced, the change can
    affect payment, inventory, seller settlement and delivery records.

These events live in separate systems. Without integration, teams may
need to inspect several systems and manually connect records to answer
basic business questions. This project creates a shared analytics
platform for those questions.

## 3. Four source databases

  -----------------------------------------------------------------------
  Database                Business responsibility Example data
  ----------------------- ----------------------- -----------------------
  OMS                     Customer and order      Customers, sellers,
                          lifecycle               products, listings,
                                                  orders, order items,
                                                  cancellations, returns
                                                  and replacement
                                                  requests

  Payment                 Money movement and      Payment methods,
                          seller finance          gateway transactions,
                                                  UTRs, payment attempts,
                                                  bank statements,
                                                  refunds, commissions,
                                                  settlements and payouts

  Warehouse               Stock and fulfilment    Warehouses, inventory,
                                                  inventory movements,
                                                  warehouse orders,
                                                  picking, packing,
                                                  shipments and tracking
                                                  events

  Logistics               Carrier and delivery    Logistics partners,
                          operations              service areas, delivery
                                                  attempts, COD
                                                  collections,
                                                  remittances, reverse
                                                  logistics and logistics
                                                  invoices
  -----------------------------------------------------------------------

The four databases are separate operational systems, but their business
records are related. The analytics platform must preserve and validate
those relationships.

## 4. Business problems addressed by the project

### 4.1 Fragmented operational data

**Problem:** Order, payment, inventory and delivery information is
stored in different databases. Investigating one order may require users
to consult several systems and manually connect the records.

**Project response:** Ingest the four databases into a shared cloud
platform, retain source-aligned tables, and build cross-system
analytical models using common business keys.

**Business value:** A more complete view of each order and its financial
and operational lifecycle.

### 4.2 Payment and bank reconciliation

**Problem:** The order amount, gateway transaction, UTR reference, bank
statement entry, refund and settlement records may not agree. Missing,
delayed or mismatched transactions are difficult to identify across
isolated systems.

**Project response:** Bring order, payment, UTR, bank statement, refund
and settlement records together. Compare expected and recorded amounts
and identify exceptions.

**Illustrative example:** An order is worth ₹25,000, while the
corresponding bank statement entry is ₹24,500. A reconciliation report
should highlight the ₹500 difference for investigation. This is an
example, not a measured project result.

**Business value:** Faster investigation of payment differences and
better visibility into outstanding amounts.

### 4.3 Seller profitability and settlement visibility

**Problem:** Customer sales do not equal the amount payable to a seller.
Marketplace commissions, fees, taxes, cancellations, refunds and other
adjustments affect the final settlement.

**Project response:** Combine order-item sales with commission rules,
payment transactions, refund adjustments, settlement batches, settlement
lines and payout transactions.

**Business value:** Analyze seller-wise gross sales, deductions,
adjustments, net payable and payout status.

### 4.4 COD collection and remittance tracking

**Problem:** For cash-on-delivery orders, a courier collects cash from
the customer and later remits it to the marketplace. Expected
collection, actual collection and remittance can differ or be delayed.

**Project response:** Connect orders and shipments with COD collection,
remittance and bank records. Compare expected collection with recorded
collection and remittance.

**Business value:** Visibility into courier-wise pending remittances,
collection differences and delayed cash transfers.

### 4.5 Returns, replacements and refunds

**Problem:** A cancellation, return or replacement affects multiple
processes. The marketplace needs to connect the customer request to the
original order, refund, reverse pickup, warehouse receipt and seller
settlement adjustment.

**Project response:** Link OMS return and replacement records with
payment refunds and logistics reverse-logistics records. Track the
configured seven-day replacement window in the simulated business rules.

**Business value:** Better visibility into return reasons, refund
progress, replacement status and the operational impact of returns.

### 4.6 Inventory and warehouse visibility

**Problem:** Stock can be available, reserved, damaged or moving between
locations. If inventory and order fulfilment are not analyzed together,
teams may struggle to explain stock discrepancies or fulfilment delays.

**Project response:** Combine warehouse, inventory, inventory movement,
warehouse order, picking and packing data with OMS order information.

**Business value:** Warehouse-wise stock visibility, inventory movement
analysis, low-stock monitoring and fulfilment reporting.

### 4.7 Shipment and delivery performance

**Problem:** An order passes through dispatch, carrier hand-offs and
potentially multiple delivery attempts. Failed attempts and reverse
pickups affect customer experience and operational cost.

**Project response:** Connect OMS orders and warehouse shipments with
logistics partners, tracking events, delivery attempts and
reverse-logistics records.

**Business value:** Delivery success analysis, failed-delivery
investigation, carrier comparison and shipment lifecycle visibility.

### 4.8 Data quality and schema evolution

**Problem:** Data pipelines must handle incomplete fields, duplicates,
inconsistent values and source schema changes. These issues can cause
failed jobs or unreliable reports.

**Project response:** The synthetic data generator can introduce
controlled data-quality cases and schema-change scenarios. Bronze
preserves source extracts; downstream validation and transformation
rules are applied according to the approved table-level requirements.

**Business value:** A practical environment for testing validation,
exception handling, schema compatibility and recovery.

### 4.9 Repeated full extraction and inefficient processing

**Problem:** Re-extracting every row from every source table on every
run increases data transfer and processing work as the source grows.

**Project response:** Perform an initial load followed by
watermark-based incremental extraction for tables with suitable
change-tracking columns. Maintain processing watermarks and advance them
only after the corresponding write succeeds.

**Business value:** Less unnecessary data movement and a repeatable
incremental ingestion pattern. Tables without a reliable watermark need
a separately agreed snapshot or change-capture strategy.

### 4.10 Pipeline reliability and traceability

**Problem:** Jobs can fail because of connectivity, permissions, schema
changes or processing errors. Teams need to identify the failed stage
and recover safely.

**Project response:** Use Airflow orchestration, retries, logs and run
monitoring. Maintain control metadata for incremental processing and
validate migration between layers.

**Business value:** More observable and recoverable batch pipelines.

## 5. Business use cases

  -----------------------------------------------------------------------
  Use case                Data to connect         Questions the business
                                                  can answer
  ----------------------- ----------------------- -----------------------
  Payment reconciliation  OMS orders, payment     Which payments are
                          transactions, UTRs,     missing, delayed or
                          bank statement lines,   mismatched? What amount
                          refunds and settlements remains unreconciled?

  Seller profitability    Order items, sellers,   What are seller gross
                          commission rules,       sales, deductions and
                          refunds, settlement     net payable amounts?
                          lines and payouts       

  COD reconciliation      Orders, shipments, COD  How much cash was
                          collections,            expected, collected and
                          remittances and bank    remitted? Which
                          receipts                remittances are
                                                  pending?

  Returns and refunds     Orders,                 Which returns are
                          return/replacement      pending? How long do
                          requests, refunds and   refunds take? Which
                          reverse logistics       replacements are within
                                                  the configured window?

  Inventory management    Products, warehouses,   What stock is
                          inventory and inventory available, reserved or
                          movements               damaged at each
                                                  warehouse?

  Warehouse fulfilment    Orders, warehouse       Where are fulfilment
                          orders, picking,        delays occurring?
                          packing and shipments   

  Delivery performance    Shipments, logistics    Which deliveries
                          partners, tracking      failed? How does
                          events and delivery     performance vary by
                          attempts                carrier?

  Data quality monitoring Source and target       Were keys, values and
                          tables, validation      cross-database
                          results and pipeline    relationships
                          metadata                preserved?

  Pipeline monitoring     Airflow runs, task logs Which table failed?
                          and watermark metadata  What was processed?
                                                  Where should processing
                                                  resume?
  -----------------------------------------------------------------------

## 6. Example end-to-end business scenario

A customer orders a mobile phone for ₹25,000.

1.  **OMS:** The order and order-item records capture the customer,
    seller, product and order amount.
2.  **Payment:** The payment system records the gateway transaction and
    reference. The bank statement later provides the corresponding bank
    entry.
3.  **Warehouse:** Inventory is allocated, stock movement is recorded,
    and the item is picked, packed and shipped.
4.  **Logistics:** The carrier receives the shipment and records
    tracking events and delivery attempts.
5.  **Settlement:** The marketplace calculates seller payable after
    applicable commission, fees and adjustments.
6.  **Analytics:** BigQuery brings the related records together so
    business teams can investigate whether the order was paid,
    fulfilled, delivered and settled correctly.

If the customer returns the item, the return request, refund, reverse
pickup, warehouse receipt and seller settlement adjustment can be
analyzed as part of the same order lifecycle.

This illustrates why the project integrates four databases rather than
analyzing them independently.

## 7. Target architecture

``` text
Synthetic e-commerce data generator (Python)
                  |
                  v
SQL Server: OMS | Payment | Warehouse | Logistics
                  |
                  v
Apache Airflow 3.4 — orchestration and scheduling
                  |
                  v
GCS Bronze — raw Parquet extracts
                  |
                  v
PySpark + Delta Lake
                  |
                  v
GCS Silver — standardized Delta tables
                  |
                  v
BigLake external tables
                  |
                  v
BigQuery native tables and analytical models
                  |
                  v
Metabase dashboards and business reporting
```

  -----------------------------------------------------------------------
  Technology                          Responsibility
  ----------------------------------- -----------------------------------
  Python, NumPy, PyArrow and          Generate linked e-commerce records
  synthetic-data libraries            and controlled test scenarios

  SQL Server                          Operational source databases

  Apache Airflow 3.4                  Schedule and orchestrate ingestion
                                      workflows

  Google Cloud Storage                Store Bronze, Silver and Gold data

  Parquet                             Columnar format for source extracts

  PySpark                             Distributed data processing and
                                      transformation

  Delta Lake                          Table storage and incremental
                                      Silver processing

  BigLake                             Provide BigQuery access to Silver
                                      Delta tables

  BigQuery                            Native analytical storage, SQL
                                      analysis and dimensional modeling

  Metabase                            Business dashboards and reporting
  -----------------------------------------------------------------------

## 8. Responsibilities of each data layer

### Bronze --- raw source data

-   Store extracted source data in Parquet.
-   Preserve source values and source table context.
-   Keep raw data available for reprocessing and investigation.

### Silver --- standardized and validated data

-   Read Bronze data using PySpark.
-   Apply only transformations approved for each table.
-   Store processed data in Delta format.
-   Use watermark-based incremental processing where a reliable
    watermark exists.
-   Preserve business identifiers needed to validate cross-database
    relationships.

### BigLake and BigQuery

-   Expose Silver Delta tables through BigLake external tables.
-   Load data into native BigQuery tables.
-   Reconcile source-aligned tables before finalizing analytical models.
-   Build fact and dimension tables after validating table grain, keys
    and relationships.

### Gold / business presentation

-   Present curated business-level datasets and metrics.
-   Organize analytical outputs around orders, payments, settlements,
    inventory and delivery.
-   Use Metabase to expose KPIs to business users.

**Implementation sequence:** Validate Bronze and Silver schemas and
transformations; migrate all four databases into BigQuery native tables;
reconcile counts, keys, nulls, amounts and cross-database relationships;
finalize fact and dimension grains; then build dashboards. Treat
proposed fact/dimension designs as a starting point until validated
against actual data.

## 9. Example dashboard requirements

### Finance dashboard

-   Order value versus payment amount
-   Gateway-to-bank reconciliation differences
-   Refund amount and refund status
-   Seller gross sales, commission and net payable
-   Pending seller settlements and payouts

### COD dashboard

-   Expected COD collection
-   Actual courier collection
-   Remitted amount
-   Pending remittance and collection differences
-   Partner-wise collection performance

### Operations dashboard

-   Orders awaiting fulfilment
-   Inventory by warehouse and product
-   Picking and packing status
-   Shipment status and delivery attempts
-   Failed deliveries and reverse pickups

### Returns dashboard

-   Return and replacement request volumes
-   Return reasons
-   Refund progress
-   Reverse pickup status
-   Replacement-window monitoring

These are proposed dashboard requirements. Final KPI formulas must be
confirmed against implemented source schemas and business definitions.

## 10. Expected project outcomes

The completed platform is intended to demonstrate the ability to:

1.  Integrate four related SQL Server operational databases into a cloud
    data platform.
2.  Ingest large volumes through scheduled and incremental pipelines.
3.  Store raw and processed data in separated lakehouse layers.
4.  Process data with PySpark and Delta Lake.
5.  Validate source-to-target data and cross-database relationships.
6.  Support financial and operational analysis through BigQuery.
7.  Provide business reporting through Metabase.
8.  Handle engineering concerns such as data quality, schema evolution,
    retries, monitoring and recovery.

This is a synthetic implementation and learning environment. It
demonstrates how these business problems can be analyzed; it does not
claim that real marketplace losses or operational issues have already
been eliminated.

## 11. How to explain the project in an interview

### 30-second explanation

I am building an end-to-end e-commerce data engineering platform that
simulates a multi-seller marketplace. The source data is maintained in
four SQL Server databases: OMS, Payment, Warehouse and Logistics. I use
Apache Airflow to orchestrate ingestion into Google Cloud Storage,
PySpark and Delta Lake to process data through Bronze and Silver layers,
and BigQuery for analytical modeling. Metabase is used for business
reporting. The main business use cases include payment reconciliation,
seller settlements, COD tracking, inventory visibility, returns analysis
and delivery performance.

### 2-minute explanation

My project simulates the data ecosystem of a large e-commerce
marketplace. It has four SQL Server databases: OMS, Payment, Warehouse
and Logistics. Each database manages a different part of the order
lifecycle, and the records are connected through common identifiers such
as order ID, seller ID, product ID and shipment ID.

The business challenge is that order, payment, inventory and delivery
information is spread across separate systems. This makes it difficult
to reconcile payments, calculate seller settlements, track COD
remittances, understand returns and monitor delivery performance.

To address this, I am building a cloud-based batch data platform on GCP.
I use Apache Airflow 3.4 to orchestrate initial and incremental
ingestion from SQL Server. The extracted data is stored as Parquet in
GCS Bronze. I use PySpark to process the data and write Delta tables to
Silver. BigLake exposes the Silver data to BigQuery, where I plan to
create native tables and business-oriented fact and dimension models.
Metabase is used for dashboards.

The key business outcomes are a unified view of the order lifecycle,
better visibility into payment and bank reconciliation, seller
profitability and payouts, COD collection, inventory and fulfilment,
returns and logistics performance.

### Interview question: "What business problem does your project solve?"

The project addresses fragmented operational data in a multi-seller
marketplace. Order, payment, warehouse and logistics records are
maintained in separate systems. By integrating these systems into a
common analytical platform, the project enables teams to trace an order
end to end and analyze financial and operational exceptions such as
payment mismatches, pending seller settlements, COD remittance
differences, inventory issues, returns and failed deliveries.

### Interview question: "Why did you choose these four databases?"

Each database represents a distinct business function in the e-commerce
order lifecycle. OMS manages the order, Payment manages the money,
Warehouse manages stock and fulfilment, and Logistics manages
transportation and delivery. Integrating them allows analysis across the
complete lifecycle instead of limiting reporting to one operational
system.

### Interview question: "What is the main value of this project?"

The main value is converting disconnected operational records into
trusted, integrated and analytics-ready data. This supports financial
reconciliation, seller settlement visibility and operational
decision-making while demonstrating scalable ingestion, transformation,
warehouse modeling and reporting.

## 12. Interview guidance: describe implementation honestly

-   Say **implemented** only for components you have actually built and
    tested.
-   Say **in progress** for components currently being developed.
-   Say **planned** for future BigQuery models, dashboards or managed
    orchestration that are not yet deployed.
-   Do not claim a dashboard has found actual discrepancies unless you
    have run the analysis and verified the results.
-   Do not describe synthetic records as production customer data.
-   Be prepared to explain one complete order journey across all four
    databases, including join keys and relationship validation.

A strong interview explanation connects three things: **the business
problem, the data engineering solution, and the business insight the
solution enables.**
