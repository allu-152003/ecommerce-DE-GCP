# Dataproc PySpark – Bronze Layer Data Ingestion

## 1. Project Overview

This document explains how to configure Google Cloud Dataproc with JupyterLab, create a PySpark DataFrame, and ingest sample e-commerce data into the Google Cloud Storage (GCS) Bronze layer in Parquet format.

### Architecture

```text
JupyterLab
    |
    v
Dataproc Cluster
    |
    v
PySpark DataFrame
    |
    v
Add Ingestion Timestamp
    |
    v
GCS Bronze Layer
    |
    v
Parquet Files
```

## 2. GCP Configuration

| Configuration | Value |
|---|---|
| GCP Project ID | project-d4c8338f-55fd-48a5-813 |
| Region | asia-south1 |
| Zone | asia-south1-b |
| Dataproc Cluster | ecommerce-jupyter |
| Machine Type | n2-standard-4 |
| vCPUs | 4 |
| Memory | 16 GB |
| Spark Version | 3.5.3 |
| Python Version | 3.x |
| GCS Bucket | ecommerce-data-lake-shaik-2026 |

## 3. GCS Data Lake Structure

The project uses a Bronze, Silver, and Gold data lake architecture.

```text
gs://ecommerce-data-lake-shaik-2026/

    bronze/
        oms_db/
        payment_db/
        warehouse_db/
        logistics_db/
        test_orders/

    silver/
        oms_db/
        payment_db/
        warehouse_db/
        logistics_db/

    gold/
        dimensions/
        facts/
```

**Current implementation:** This exercise writes sample data only to `bronze/test_orders/`. It does not modify the existing project datasets.

## 4. Access JupyterLab

1. Open Google Cloud Console.
2. Navigate to Dataproc.
3. Select the `ecommerce-jupyter` cluster.
4. Open the Web Interfaces section.
5. Select JupyterLab.
6. Open a new notebook.
7. Select the PySpark kernel.

### Important: Python Kernel vs PySpark Kernel

- Python kernel: Provides a normal Python environment. It does not necessarily initialize a Spark session.
- PySpark kernel: Intended to provide the Dataproc Spark environment.

Use the PySpark kernel for Spark DataFrame operations.

## 5. Create a Sample E-commerce DataFrame

The following example creates sample order data using PySpark.

```python
data = [
    (1001, 501, "Samsung Galaxy S24", 75000, 1, "Completed"),
    (1002, 502, "iPhone 15", 80000, 2, "Completed"),
    (1003, 503, "LG Television", 45000, 1, "Pending"),
    (1004, 504, "Sony Headphones", 5000, 3, "Cancelled"),
    (1005, 505, "Dell Laptop", 65000, 1, "Completed")
]

columns = [
    "order_id",
    "customer_id",
    "product_name",
    "price",
    "quantity",
    "order_status"
]

df = spark.createDataFrame(data, columns)

df.show()
```

### Expected Output

```text
+--------+-----------+------------------+-----+--------+------------+
|order_id|customer_id|product_name      |price|quantity|order_status|
+--------+-----------+------------------+-----+--------+------------+
|1001    |501        |Samsung Galaxy S24|75000|1       |Completed   |
|1002    |502        |iPhone 15         |80000|2       |Completed   |
|1003    |503        |LG Television     |45000|1       |Pending     |
|1004    |504        |Sony Headphones   |5000 |3       |Cancelled   |
|1005    |505        |Dell Laptop       |65000|1       |Completed   |
+--------+-----------+------------------+-----+--------+------------+
```

## 6. Check DataFrame Schema

```python
df.printSchema()
```

Expected schema:

```text
root
 |-- order_id: long
 |-- customer_id: long
 |-- product_name: string
 |-- price: long
 |-- quantity: long
 |-- order_status: string
```

## 7. Add Ingestion Timestamp

Add an ingestion timestamp to identify when the records were loaded into the Bronze layer.

```python
from pyspark.sql.functions import current_timestamp

bronze_df = df.withColumn(
    "ingestion_timestamp",
    current_timestamp()
)

bronze_df.show(truncate=False)
```

## 8. Write Data to GCS Bronze Layer

The sample DataFrame is written in Parquet format.

```python
bronze_path = "gs://ecommerce-data-lake-shaik-2026/bronze/test_orders/"

bronze_df.write \
    .format("parquet") \
    .mode("overwrite") \
    .save(bronze_path)

print("Data successfully written to Bronze layer!")
```

### Explanation

| Operation | Description |
|---|---|
| `format("parquet")` | Stores the data in Parquet format |
| `mode("overwrite")` | Replaces data in the specified test folder |
| `save(bronze_path)` | Writes data to the GCS Bronze location |

**Note:** Use overwrite only for this isolated test folder. For production incremental ingestion, use an appropriate append or partitioned-write strategy.

## 9. Read Data Back from GCS

Validate that the data was successfully written.

```python
loaded_df = spark.read \
    .format("parquet") \
    .load(bronze_path)

loaded_df.show(truncate=False)
```

## 10. Validate Record Count

```python
record_count = loaded_df.count()

print("Total records:", record_count)
```

Expected output:

```text
Total records: 5
```

## 11. Final GCS Folder Structure

After successful execution, the Bronze test folder should contain Parquet output files.

```text
ecommerce-data-lake-shaik-2026/
    |
    └── bronze/
        |
        └── test_orders/
            |
            ├── part-00000-....parquet
            └── _SUCCESS
```

The exact number of Parquet part files depends on Spark partitioning.

## 12. Troubleshooting Notes

### Issue 1: NameError – spark is not defined

**Cause:** The notebook Python environment does not have a SparkSession variable named `spark`.

**Resolution:** Select the Dataproc PySpark kernel and verify its initialization. Do not create additional Spark applications unnecessarily.

### Issue 2: YARN – Initial job has not accepted any resources

**Cause:** YARN may not have sufficient available memory or vcores to schedule Spark tasks.

Useful diagnostic commands:

```python
import subprocess

subprocess.run(["yarn", "node", "-list", "-all"])
subprocess.run(["yarn", "application", "-list"])
```

Check available cluster resources before starting additional Spark applications.

### Issue 3: GCS access errors

Verify that the Dataproc cluster's service account has the required permissions to access the GCS bucket.

## 13. Current Project Progress

| Task | Status |
|---|---|
| GCP project configuration | Completed |
| Dataproc cluster creation | Completed |
| JupyterLab access | Completed |
| PySpark kernel selection | Completed |
| Sample DataFrame creation | Exercise prepared |
| Ingestion timestamp | Exercise prepared |
| Parquet write to Bronze | Exercise prepared |
| Read-back validation | Exercise prepared |

**Important:** The DataFrame ingestion code is documented as the next exercise. Mark the ingestion steps completed only after successful execution and validation.

## 14. Next Implementation Steps

1. Read existing Parquet files from the GCS Bronze layer.
2. Explore schemas and data quality.
3. Apply PySpark transformations.
4. Handle null values and duplicates.
5. Write transformed datasets in Delta format to the GCS Silver layer.
6. Implement incremental processing using watermark columns.
7. Build Gold-layer fact and dimension tables.
8. Connect Gold data to BigQuery and Metabase.

---

**Technology Stack:** Google Cloud Platform, Dataproc, JupyterLab, Apache Spark, PySpark, Google Cloud Storage, Parquet, Delta Lake.
