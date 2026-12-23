# Payment Database — Bronze to Silver Incremental Processing

## 1. Purpose

This README documents the current simplified PySpark processing decisions for the 14 Payment DB business tables.

**Flow:** SQL Server → GCS Bronze (Parquet) → PySpark on Dataproc → GCS Silver (Delta).

The simplified timestamp-incremental pipelines read the table watermark from the shared metadata Delta table, select records using a strict `>` comparison, append records to Silver, and update `last_timestamp` only after the Silver append succeeds.

## 2. Payment DB table inventory and incremental columns

| # | Table | Primary key | Load strategy | Incremental watermark column | Silver partition column |
|---:|---|---|---|---|---|
| 1 | `payment_methods` | `payment_method_id` | Full snapshot | None — no reliable watermark supplied | `updated_at` requested; confirm it exists in Bronze |
| 2 | `payment_transactions` | `payment_id` | Timestamp incremental | `transaction_date` | `updated_at` |
| 3 | `payment_attempts` | `attempt_id` | Timestamp incremental | `attempted_at` | Not specified |
| 4 | `cod_collection_records` | `cod_id` | Timestamp incremental | `collected_at` | `collected_at` |
| 5 | `fund_accounts` | `fund_account_id` | Timestamp incremental | `updated_at` | `updated_at` |
| 6 | `fund_account_transactions` | `fund_transaction_id` | Timestamp incremental | `transaction_date` | `transaction_date` |
| 7 | `rcn_records` | `rcn_id` | Timestamp incremental | `created_at` | `updated_at` |
| 8 | `bank_statement_headers` | `statement_id` | Timestamp incremental | `received_at` | `created_at` |
| 9 | `bank_statement_lines` | `statement_line_id` | Timestamp incremental | `transaction_date` | `transaction_date` |
| 10 | `refunds` | `refund_id` | Timestamp incremental | `initiated_at` | `initiated_at` |
| 11 | `commission_rules` | `rule_id` | Timestamp incremental | `updated_at` | `created_at` |
| 12 | `seller_settlement_batches` | `settlement_id` | Timestamp incremental | `created_at` | `created_at` |
| 13 | `seller_settlement_lines` | `settlement_line_id` | Timestamp incremental | `created_at` | `created_at` |
| 14 | `seller_payout_transactions` | `payout_id` | Timestamp incremental | `payout_date` | `payout_date` |

### Table-specific notes

- These settings reflect the simplified pipeline decisions made during the Payment DB table-by-table review.
- `payment_methods` has no reliable watermark in the supplied logic and remains a full-snapshot table. Repeated append-only full snapshots can create duplicates.
- `fund_accounts` was explicitly changed to use `updated_at` as its watermark. Confirm the column exists in Bronze and is reliably maintained.
- `commission_rules` uses `updated_at` for incremental filtering and `created_at` for Silver partitioning.
- For each table, confirm that its configured watermark and partition columns exist in Bronze.
- `payment_attempts` has no partition column specified; do not add one without an explicit decision.

## 3. Shared metadata table

The simplified metadata table has exactly three columns:

| Column | Purpose |
|---|---|
| `table_name` | Business table name |
| `watermark_column` | Configured incremental timestamp column |
| `last_timestamp` | Last successfully processed watermark value |

Metadata path:

```text
gs://ecommerce-data-lake-shaik-2026/silver/_control/silver_metadata_watermark/
```

For the first load, use the initial watermark `1900-01-01 00:00:00`. The metadata row should already exist for each incremental table. The simple metadata `update()` operation updates an existing row; it does not insert a missing row.

## 4. Incremental extraction pattern

For timestamp-incremental tables, read `last_timestamp` from shared metadata and filter using the table's configured watermark column:

```python
df_incremental = df_bronze.filter(
    F.col(watermark_column).cast("timestamp") >
    F.lit(previous_watermark).cast("timestamp")
)
```

Get the latest timestamp in the batch:

```python
latest_timestamp = df_incremental.agg(
    F.max(F.col(watermark_column).cast("timestamp"))
).first()[0]
```

When `latest_timestamp` is not `None`:

1. Append the incremental records to the permanent Silver Delta path.
2. Apply `partitionBy()` only when a partition column is explicitly configured.
3. Update metadata `last_timestamp` after the Silver append succeeds.

When `latest_timestamp` is `None`, skip the Silver write and metadata update and print that no new records were fetched.

## 5. Silver write standard

- Format: Delta Lake.
- Mode: `append`.
- Use the permanent table-specific Silver path.
- Do not overwrite Silver business data.
- Do not MERGE business records in Silver; business-key MERGE is reserved for Gold.
- Do not add transformations, deduplication, quarantine, audit columns, load IDs, or derived partition columns unless explicitly requested.
- Do not add `OR isNull` to the incremental filter.
- Avoid `.count()` when it is not required.

Example:

```python
(
    df_incremental.write
    .format("delta")
    .mode("append")
    .partitionBy(partition_column)
    .save(silver_path)
)
```

Omit `.partitionBy()` when no partition column has been specified.

## 6. Operational considerations

- **Watermark vs partition:** The watermark selects source records; the partition column organises Silver files. They can be different.
- **NULL timestamps:** A strict `>` filter excludes records whose watermark is NULL.
- **Late-arriving records:** A strict `>` watermark can miss records arriving later with an older or equal timestamp.
- **Append retry risk:** If the Silver append succeeds but metadata update fails, retrying may append the same records again. Append-only processing is not exactly-once.
- **Schema validation:** Confirm the watermark and partition columns exist in Bronze before executing the pipeline.
- **Static table caution:** Repeated full-snapshot append for `payment_methods` can create duplicates; it is not timestamp-incremental processing.

## 7. Pre-run checklist

- [ ] Correct Payment DB Bronze path is configured.
- [ ] Correct permanent Silver path is configured.
- [ ] Shared metadata path is configured.
- [ ] Metadata row exists for the table.
- [ ] Configured watermark column exists and is populated as expected.
- [ ] Incremental filter uses strict `>`.
- [ ] Silver write uses Delta `append`.
- [ ] Requested partition column exists in Bronze, if configured.
- [ ] Metadata `last_timestamp` updates only after a successful Silver append.
- [ ] No-new-records runs skip both the Silver write and metadata update.

## 8. GCS folder layout

```text
gs://ecommerce-data-lake-shaik-2026/
├── bronze/
│   └── payment_db/<table>/
└── silver/
    ├── payment_db/<table>/
    └── _control/
        └── silver_metadata_watermark/
```

Dataproc accesses GCS `gs://` paths through the Cloud Storage connector; a FUSE mount is not required for Spark I/O.
