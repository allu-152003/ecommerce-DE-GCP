# OMS Database --- Bronze to Silver Transformation Reference

## 1. Purpose

This README documents the Order Management System (`oms_db`) processing
from the GCS Bronze layer to the GCS Silver layer. It is a reference for
the table-specific transformations and the incremental append-only
loading approach used by the PySpark notebook.

**Scope:** 11 OMS business tables. The three OMS generator-control
tables (`generator_runs`, `generator_table_audit`, and
`generator_id_counters`) are not part of the 11 business-table
pipelines.

## 2. Data flow

``` text
SQL Server
   |
   v
GCS Bronze (Parquet)
   |
   v
PySpark on Dataproc
   |-- Read table's watermark from metadata
   |-- Read Bronze table
   |-- Select records newer than the saved watermark
   |-- Apply only the documented table-specific transformations
   |-- Append the batch to the permanent Silver Delta path
   |-- Update the table's last_timestamp after a successful append
   |
   v
GCS Silver (Delta Lake)
   |
   v
BigQuery / Gold layer (downstream)
```

## 3. OMS table inventory

  ---------------------------------------------------------------------------------------------------
                     \# Table                           Primary key        Transformation / Silver
                                                                           handling
  --------------------- ------------------------------- ------------------ --------------------------
                      1 `marketplaces`                  `marketplace_id`   Trim configured text
                                                                           fields; convert blank
                                                                           strings to NULL;
                                                                           standardise `country` to
                                                                           uppercase.

                      2 `sellers`                       `seller_id`        Trim text fields;
                                                                           lowercase valid business
                                                                           email addresses;
                                                                           standardise
                                                                           `seller_status` to
                                                                           uppercase; validate GST
                                                                           number format and set
                                                                           invalid values to NULL;
                                                                           exclude rows with a NULL
                                                                           primary key only if that
                                                                           validation rule remains
                                                                           enabled in the table
                                                                           notebook.

                      3 `customers`                     `customer_id`      Derive `full_name` from
                                                                           first and last name;
                                                                           remove the source name
                                                                           columns and
                                                                           `data_quality_flag` where
                                                                           specified; normalise valid
                                                                           phone numbers; lowercase
                                                                           email; uppercase customer
                                                                           status; filter rows with
                                                                           NULL `customer_id` only if
                                                                           that validation rule
                                                                           remains enabled.

                      4 `customer_addresses`            `address_id`       Standardise state to
                                                                           uppercase; trim configured
                                                                           text; apply proper case to
                                                                           city; retain digits in
                                                                           postal code; use the
                                                                           notebook's configured
                                                                           `is_active` handling;
                                                                           filter rows with NULL
                                                                           `address_id` only if that
                                                                           validation rule remains
                                                                           enabled.

                      5 `categories`                    `category_id`      Clean and standardise
                                                                           category name; the earlier
                                                                           notebook logic derives
                                                                           `new_parent_category_id`
                                                                           and drops
                                                                           `parent_category_id`.
                                                                           Review this mapping before
                                                                           relying on it across
                                                                           incremental batches.

                      6 `products`                      `product_id`       No business transformation
                                                                           in the simplified
                                                                           pipeline; read
                                                                           incrementally and append
                                                                           to Silver.

                      7 `seller_listings`               `listing_id`       No business transformation
                                                                           in the latest simplified
                                                                           pipeline; read
                                                                           incrementally and append
                                                                           to Silver. Partition by
                                                                           `updated_at` where
                                                                           configured.

                      8 `orders`                        `order_id`         Drop `data_quality_flag`;
                                                                           otherwise retain source
                                                                           business columns without
                                                                           additional business
                                                                           transformations in the
                                                                           simplified pipeline.
                                                                           Incremental extraction
                                                                           uses `created_at`;
                                                                           partition by `updated_at`
                                                                           as requested.

                      9 `order_items`                   `order_item_id`    No business
                                                                           transformation;
                                                                           incremental extraction and
                                                                           append to Silver only.

                     10 `order_status_history`          `history_id`       No business
                                                                           transformation;
                                                                           incremental extraction
                                                                           uses `updated_at`;
                                                                           partition by `updated_at`.

                     11 `replacement_return_requests`   `request_id`       No business
                                                                           transformation;
                                                                           incremental extraction
                                                                           uses `updated_at`;
                                                                           partition by `updated_at`.
  ---------------------------------------------------------------------------------------------------

> **Implementation note:** The first five rows record the table-specific
> cleaning rules previously defined for the OMS notebook. The simplified
> pipelines most recently agreed for `products`, `seller_listings`,
> `orders`, `order_items`, `order_status_history`, and
> `replacement_return_requests` take precedence over older
> transformation code. Keep this table updated whenever a notebook's
> actual code changes.

## 4. Incremental loading standard

Each table has its own independent pipeline and permanent Silver Delta
location.

### Processing steps

1.  Read the shared Delta metadata table.
2.  Find the metadata row for the current `table_name`.
3.  Read the saved `last_timestamp`.
4.  Read the table's Bronze Parquet data.
5.  Filter rows using the configured watermark column:
    `watermark_column > last_timestamp`.
6.  Calculate the maximum watermark from the incremental batch.
7.  If the batch contains records, append it to the table's permanent
    Silver Delta path.
8.  Only after the Silver append succeeds, update that table's
    `last_timestamp`.
9.  If no records are found, skip both the Silver write and metadata
    update.

### Metadata table

Configured path:

``` text
gs://ecommerce-data-lake-shaik-2026/silver/_control/silver_metadata_watermark/
```

The current simplified metadata design contains exactly these columns:

  -----------------------------------------------------------------------
  Column                              Purpose
  ----------------------------------- -----------------------------------
  `table_name`                        Identifies the business table.

  `watermark_column`                  Stores the configured incremental
                                      timestamp column.

  `last_timestamp`                    Stores the last successfully
                                      processed watermark value.
  -----------------------------------------------------------------------

For a first run, initialise `last_timestamp` to `1900-01-01 00:00:00`,
or use the initial value already present in the metadata table.

### Incremental filter pattern

``` python
df_incremental = df_bronze.filter(
    F.col(watermark_column).cast("timestamp") >
    F.lit(previous_watermark).cast("timestamp")
)
```

Use the actual configured watermark column for each table. Do not assume
every OMS table uses the same timestamp column.

## 5. Silver write standard

-   Format: Delta Lake.
-   Mode: `append`.
-   Path: permanent table-specific Silver path.
-   Initial append creates the Delta table if the path does not already
    contain one.
-   Every later batch appends to the same path.
-   Do not overwrite the Silver table.
-   Do not MERGE business records in Silver. Business-key MERGE/upsert
    logic belongs in the Gold layer, as planned.
-   Do not add audit, load-ID, quarantine, or derived columns unless
    they are explicitly required for that table.

Example:

``` python
(
    df_incremental.write
    .format("delta")
    .mode("append")
    .save(silver_path)
)
```

For tables explicitly configured for partitioning by `updated_at`:

``` python
(
    df_incremental.write
    .format("delta")
    .mode("append")
    .partitionBy("updated_at")
    .save(silver_path)
)
```

Partitioning by a high-cardinality timestamp can create many small
partitions/files. Check the distinctness and data distribution of
`updated_at` before applying this setting to large tables. Do not
silently replace the requested partition column with another column.

## 6. Current table-level watermark and partition notes

  -------------------------------------------------------------------------------
  Table                           Incremental column      Silver partition column
  ------------------------------- ----------------------- -----------------------
  `orders`                        `created_at`            `updated_at`

  `order_items`                   `created_at`            Not specified

  `order_status_history`          `updated_at`            `updated_at`

  `replacement_return_requests`   `updated_at`            `updated_at`

  `seller_listings`               Use the configured      `updated_at`
                                  metadata watermark      

  Other OMS tables                Use each table's        Confirm in the table
                                  configured metadata     notebook
                                  watermark               
  -------------------------------------------------------------------------------

The metadata row should remain the source of truth for the configured
watermark column where the notebook uses dynamic metadata lookup. The
table above records the explicit settings discussed for the recent
pipeline revisions; verify the remaining settings against the executed
notebook and source schema.

## 7. Important operational considerations

-   **Watermark and partition columns have different purposes.** The
    watermark decides which records are extracted. The partition column
    organises the files written to Silver. They may be different, as
    with `orders`.
-   **Null watermark values are not selected by the strict `>` filter.**
    Handle them only through an explicitly agreed source-data rule; do
    not silently add an `OR isNull` condition.
-   **Late-arriving records:** A strict `>` watermark can miss records
    that arrive later with an older or equal timestamp. Confirm that the
    source update timestamp reliably changes when a row is modified.
-   **Append retry risk:** If the Silver append succeeds but the
    metadata update fails, retrying the same batch can append duplicate
    rows. Append-only loading is not automatically exactly-once.
-   **Schema consistency:** Confirm Bronze columns and data types before
    writing to an existing Delta path. A schema change may require an
    explicit, reviewed schema-evolution decision.
-   **No unnecessary Spark actions:** Avoid repeated `.count()` calls
    when they are not needed for the pipeline.
-   **No invented business rules:** Apply only transformations that are
    documented and approved for the table.

## 8. Validation checklist

Before considering an OMS table pipeline ready:

-   [ ] Bronze path points to the correct OMS table.
-   [ ] Silver path is the permanent path for that table.
-   [ ] The configured watermark column exists in Bronze.
-   [ ] The metadata row exists and has the expected three-column
    schema.
-   [ ] The incremental filter uses the correct watermark column and `>`
    comparison.
-   [ ] Only approved table-specific transformations are present.
-   [ ] Silver write uses Delta `append`, not overwrite or business-data
    MERGE.
-   [ ] Partitioning is applied only where explicitly configured.
-   [ ] Metadata `last_timestamp` is updated only after a successful
    append.
-   [ ] A no-new-records run skips the Silver write and metadata update.

## 9. OMS GCS folder layout

``` text
gs://ecommerce-data-lake-shaik-2026/
├── bronze/
│   └── oms_db/
│       ├── marketplaces/
│       ├── sellers/
│       ├── customers/
│       ├── customer_addresses/
│       ├── categories/
│       ├── products/
│       ├── seller_listings/
│       ├── orders/
│       ├── order_items/
│       ├── order_status_history/
│       └── replacement_return_requests/
└── silver/
    ├── oms_db/
    │   ├── marketplaces/
    │   ├── sellers/
    │   ├── customers/
    │   ├── customer_addresses/
    │   ├── categories/
    │   ├── products/
    │   ├── seller_listings/
    │   ├── orders/
    │   ├── order_items/
    │   ├── order_status_history/
    │   └── replacement_return_requests/
    └── _control/
        └── silver_metadata_watermark/
```

## 10. Document maintenance

Update this README whenever a table's transformation, watermark column,
partition column, or Silver write behaviour changes. The executable
PySpark notebook is the implementation source of truth; this README is
the human-readable reference.
