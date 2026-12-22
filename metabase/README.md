# Metabase dashboards

Metabase will connect to the native BigQuery Gold dataset after the fact and dimension tables are validated.

## Planned dashboards

1. Orders and revenue: order volume, gross sales, cancellations and marketplace trends.
2. Payments and reconciliation: payment success, gateway distribution, UTR coverage and bank-statement matching.
3. Refunds: refund amounts, reasons, statuses and refund aging.
4. Seller settlements: gross sales, commission, fees, tax deductions, refund adjustments and net payable.
5. Warehouse and inventory: available/reserved/damaged stock, movement volume and fulfillment.
6. Logistics: shipment status, delivery attempts, COD collections and remittances.

## Setup outline

1. Deploy or run Metabase in a suitable environment.
2. Configure a BigQuery connection using a dedicated service account with read-only access to the Gold dataset.
3. Validate a simple query against a Gold table.
4. Create models/questions and dashboards.
5. Avoid granting Metabase write access to production Gold tables.
