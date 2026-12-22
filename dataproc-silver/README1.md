# E-commerce Data Engineering — Bronze to Silver

This repository contains four PySpark notebooks implementing table-specific Bronze-to-Silver processing for 40 e-commerce business tables using Google Cloud Dataproc, GCS and Delta Lake.

## Notebooks

| Notebook | Tables |
|---|---:|
| `OMS_DB_Bronze_to_Silver.ipynb` | 11 |
| `PAYMENT_DB_Bronze_to_Silver.ipynb` | 14 |
| `WAREHOUSE_DB_Bronze_to_Silver.ipynb` | 7 |
| `LOGISTICS_DB_Bronze_to_Silver.ipynb` | 8 |
| **Total** | **40** |

## Documentation

See [`SILVER_LAYER_DOCUMENTATION.md`](SILVER_LAYER_DOCUMENTATION.md) for:
- Silver architecture and GCS folder layout
- Business logic and transformations for all 40 tables
- Watermark, deduplication, quarantine and Delta MERGE design
- Dataproc/JupyterLab execution steps
- Initial 10 GB validation plan
- Limitations and completion criteria

## Design notes

- Each business table has its own explicit PySpark transformation cell; no generic parameterised table-processing function is used.
- Legitimate NULL values and source columns are preserved.
- Missing-primary-key records are routed to table-specific quarantine paths.
- A shared Delta control table tracks watermarks and run statistics.
- Dataproc accesses GCS using `gs://` paths through the Cloud Storage connector; FUSE mounting is not required.

## Current validation status

The notebooks were syntax/structure checked locally. They have **not yet been executed on Dataproc against the user's GCS bucket**, so cloud runtime success, actual NULL distributions, row counts and business reconciliation results remain to be validated with the initial approximately 10 GB Bronze dataset.

## Expected GCS layout

```text
gs://ecommerce-data/
  bronze/
    oms_db/<table>/
    payment_db/<table>/
    warehouse_db/<table>/
    logistics_db/<table>/
  silver/
    oms_db/<table>/
    payment_db/<table>/
    warehouse_db/<table>/
    logistics_db/<table>/
    _control/silver_metadata_watermark/
    _quarantine/<database>/<table>/
```

Confirm the actual bucket paths and update the notebook configuration cells before execution.
