# Change log — business-driven generator revision

## Scope preserved
- Existing four SQL Server databases retained: `ecommerce_oms_db`, `ecommerce_payment_db`, `ecommerce_warehouse_db`, `ecommerce_logistics_db`.
- Existing 40 operational tables retained.
- Existing schemas, Parquet-to-SQL loader, batch sizing, run metadata and folder structure retained.
- No new database or operational table added.

## Updated files
- `generators/01_generate_oms.py`: order totals derive from line items; marketplace-consistent multi-seller baskets; chronological order status history; delivery/return/replacement/RTO lifecycle.
- `generators/02_generate_payment.py`: payment outcomes follow OMS payment mode/status; attempt history; gateway clearing and fund ledger; missing UTR/status mismatch/duplicate charge scenarios; COD expectations from order amounts.
- `generators/03_generate_warehouse.py`: only eligible orders enter warehouse fulfilment; shipments and tracking events follow order state; RTO is represented in forward logistics.
- `generators/04_generate_logistics.py`: courier partner mapping; delivery attempts; COD collection/remittance tied to OMS order values; invoice freight derived from shipment freight.
- `generators/05_generate_remaining_tables.py`: refunds, cancellation refunds, bank statements, COD remittance ledger entries, category commission, seller settlements/payouts, inventory movements, pick-pack and reverse logistics.
- `generators/common.py`: unique temporary Parquet filenames and seeded Faker data.
- `config/config.py`: central configurable exception rates.
- `main.py`: refuses to append new data when the latest run is still RUNNING or FAILED, avoiding compounding a partially committed multi-database batch.
- `validate_business_data.py`: business-level SQL validation checks.
- `README.md`: updated run and validation guidance.

## Validation performed while preparing this revision
- All Python files passed `py_compile`.
- All literal `insert_parquet` column lists were compared against the existing SQL schema definitions; no missing columns or unknown tables were found.
- The four schema files and `main.py` still describe exactly 40 operational tables.
- A live SQL Server end-to-end execution was not possible in this environment. Run the documented small pilot before scaling.
