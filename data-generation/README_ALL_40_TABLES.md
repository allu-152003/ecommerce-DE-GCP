# All-40-table generator update

This package keeps the four existing SQL schema files unchanged and adds `generators/05_generate_remaining_tables.py` to populate the business tables that the original four generators did not populate.

The four schemas contain 40 business tables total:
- OMS: 11
- Payment: 14
- Warehouse: 7
- Logistics: 8

The existing four generators populate the core order, payment, warehouse and delivery tables. The added generator populates the remaining 11 tables: `bank_statement_headers`, `bank_statement_lines`, `refunds`, `seller_settlement_batches`, `seller_settlement_lines`, `seller_payout_transactions`, `inventory`, `inventory_movements`, `picking_packing`, `partner_service_areas`, and `reverse_logistics`.

The new module uses existing SQL Server tables and existing Parquet-to-SQL loading helpers. No business schema SQL file is changed.

`--target-gb` is interpreted as the target TOTAL allocated SQL Server database-file size across the four databases, including data already present. It is not a guaranteed exact payload-byte target. The loop stops at/after target or when the configured disk safety reserve is reached. Batch size can overshoot slightly because SQL Server allocates pages/files in increments.

The Python files were syntax-checked with `py_compile`. This package has not been executed against the user's SQL Server instance; perform a backup and validate on a small target before relying on a large run.

If earlier runs populated core tables but left the 11 added tables empty, this update backfills those empty tables from existing orders once. After a table has rows, later batches process only new orders for it. This is designed to avoid leaving the first batches without refund, settlement, inventory movement, pick/pack, service-area, or reverse-logistics records.
