# BigQuery Gold layer

The Gold layer uses **BigQuery SQL**. PySpark is used for Bronze-to-Silver processing; a separate Gold PySpark stage is not part of the current design.

## Architecture diagram

![BigQuery Gold dimensional model](architecture/gold-dimensional-model.png)

[Mermaid source](architecture/gold-dimensional-model.mmd)

## Data flow

1. Silver Delta Lake tables remain in GCS.
2. BigLake external tables expose supported Delta snapshots in a staging dataset.
3. BigQuery SQL reads the external staging tables.
4. Native BigQuery dimension and fact tables are populated with `MERGE` / `INSERT` statements.
5. Aggregation tables or views support Metabase dashboards.

## Suggested datasets

- `ecommerce_staging`: BigLake external tables (logical staging references, not duplicated native data).
- `ecommerce_gold`: native BigQuery dimension and fact tables.

## External Delta table example

This is a template. Replace project, connection and bucket identifiers and validate supported Delta features before production use.

```sql
CREATE EXTERNAL TABLE
  `YOUR_PROJECT.ecommerce_staging.orders`
WITH CONNECTION `YOUR_PROJECT.asia-south1.YOUR_BIGLAKE_CONNECTION`
OPTIONS (
  format = 'DELTA_LAKE',
  uris = ['gs://YOUR_BUCKET/silver/oms/orders/']
);
```

The external table reads the current supported Delta snapshot. It is not a writable BigQuery table. Queries still incur BigQuery query-processing charges; the external reference avoids creating a duplicate native staging copy. GCS storage and applicable BigLake/BigQuery charges still apply.

## Dimensional model — proposed starting point

### Dimensions

- `dim_customer`
- `dim_product`
- `dim_seller`
- `dim_marketplace`
- `dim_date`
- `dim_warehouse`
- `dim_logistics_partner`

### Facts

- `fact_orders` (grain: one order item or one order; decide explicitly before implementation)
- `fact_payments` (grain: one payment transaction)
- `fact_refunds` (grain: one refund)
- `fact_inventory_movements` (grain: one inventory movement)
- `fact_shipments` (grain: one shipment)
- `fact_seller_settlements` (grain: one settlement line or payout; decide explicitly)

The grain must be defined before writing each fact table. Do not mix order-level and order-item-level measures in one fact without a deliberate design.

## SCD Type 2 design

Typical dimension columns:
- surrogate key (for example `customer_sk`)
- business key (for example `customer_id`)
- tracked attributes
- `effective_start_ts`
- `effective_end_ts`
- `is_current`

When tracked attributes change, expire the old current row and insert a new version. Fact loading must resolve the correct dimension surrogate key for the event timestamp.

## Planned SQL folder map

```text
bigquery-gold/
├── external_staging/
├── dimensions/
├── facts/
├── scd_type1/
├── scd_type2/
├── aggregations/
└── validations/
```

The final SQL scripts will be developed against the actual Silver schemas. They are intentionally not populated with unverified column assumptions yet.
