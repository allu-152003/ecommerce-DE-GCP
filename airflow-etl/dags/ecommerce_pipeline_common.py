"""
Shared incremental SQL Server -> Parquet -> GCS logic.
Place this file in the same Airflow dags/ directory as the four pipeline DAGs.
"""
from __future__ import annotations

import hashlib
import json
import logging
import os
import re
import tempfile
from datetime import datetime, timezone, timedelta
from pathlib import Path

import pandas as pd
from airflow.providers.microsoft.mssql.hooks.mssql import MsSqlHook
from airflow.providers.google.cloud.hooks.gcs import GCSHook

LOG = logging.getLogger(__name__)

GCP_CONN_ID = os.getenv("ECOMMERCE_GCP_CONN_ID", "google_cloud_default")
GCS_BUCKET = os.getenv("ECOMMERCE_GCS_BUCKET", "")
CHUNK_SIZE = int(os.getenv("ECOMMERCE_EXTRACT_CHUNK_SIZE", "100000"))
OVERLAP_MINUTES = int(os.getenv("ECOMMERCE_WATERMARK_OVERLAP_MINUTES", "0"))
ALLOW_SCHEMA_EVOLUTION = os.getenv("ECOMMERCE_ALLOW_SCHEMA_EVOLUTION", "false").lower() == "true"
INITIAL_WATERMARK = datetime(1909, 1, 1, tzinfo=timezone.utc)

DATABASES = {
    "ecommerce_oms_db": {
        "conn_id": os.getenv("ECOMMERCE_OMS_MSSQL_CONN_ID", "ecommerce_oms_sql"),
        "folder": "oms_db",
    },
    "ecommerce_payment_db": {
        "conn_id": os.getenv("ECOMMERCE_PAYMENT_MSSQL_CONN_ID", "ecommerce_payment_sql"),
        "folder": "payment_db",
    },
    "ecommerce_warehouse_db": {
        "conn_id": os.getenv("ECOMMERCE_WAREHOUSE_MSSQL_CONN_ID", "ecommerce_warehouse_sql"),
        "folder": "warehouse_db",
    },
    "ecommerce_logistics_db": {
        "conn_id": os.getenv("ECOMMERCE_LOGISTICS_MSSQL_CONN_ID", "ecommerce_logistics_sql"),
        "folder": "logistics_db",
    },
}

def _quote_identifier(value: str) -> str:
    # Identifiers originate in SQL Server metadata, but still validate them.
    if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", value or ""):
        raise ValueError(f"Unsafe SQL identifier: {value!r}")
    return f"[{value}]"

def _hook(database: str) -> MsSqlHook:
    return MsSqlHook(mssql_conn_id=DATABASES[database]["conn_id"])

def _fetch_one(cursor, sql, params=None):
    cursor.execute(sql, params or ())
    row = cursor.fetchone()
    return row[0] if row else None

def _ensure_metadata_columns(cursor):
    # Supports metadata SQL script versions created before these optional columns.
    cursor.execute("""
    IF COL_LENGTH('dbo.etl_table_watermarks', 'watermark_column') IS NULL
        ALTER TABLE dbo.etl_table_watermarks ADD watermark_column SYSNAME NOT NULL
            CONSTRAINT DF_etl_wm_column_runtime DEFAULT ('updated_at');
    IF COL_LENGTH('dbo.etl_table_audit', 'schema_fingerprint') IS NULL
        ALTER TABLE dbo.etl_table_audit ADD schema_fingerprint NVARCHAR(128) NULL;
    """)

def _schema_info(cursor, schema_name: str, table_name: str):
    cursor.execute("""
        SELECT COLUMN_NAME, DATA_TYPE, IS_NULLABLE,
               COALESCE(CAST(CHARACTER_MAXIMUM_LENGTH AS VARCHAR(20)), ''),
               COALESCE(CAST(NUMERIC_PRECISION AS VARCHAR(20)), ''),
               COALESCE(CAST(NUMERIC_SCALE AS VARCHAR(20)), '')
        FROM INFORMATION_SCHEMA.COLUMNS
        WHERE TABLE_SCHEMA = %s AND TABLE_NAME = %s
        ORDER BY ORDINAL_POSITION
    """, (schema_name, table_name))
    rows = cursor.fetchall()
    if not rows:
        raise RuntimeError(f"Source table {schema_name}.{table_name} was not found or has no visible columns")
    payload = "|".join("~".join(str(v) for v in row) for row in rows)
    fingerprint = hashlib.sha256(payload.encode("utf-8")).hexdigest()
    return rows, fingerprint

def _table_watermark(cursor, schema_name: str, table_name: str):
    cursor.execute("""
        SELECT watermark_column, last_successful_watermark
        FROM dbo.etl_table_watermarks
        WHERE source_schema = %s AND table_name = %s
    """, (schema_name, table_name))
    row = cursor.fetchone()
    if not row:
        # A table discovered in SQL Server but missing from metadata is added as first-load.
        cursor.execute("""
            INSERT INTO dbo.etl_table_watermarks
                (source_schema, table_name, watermark_column, last_successful_watermark, last_status)
            VALUES (%s, %s, 'updated_at', %s, 'PENDING')
        """, (schema_name, table_name, INITIAL_WATERMARK.replace(tzinfo=None)))
        return "updated_at", INITIAL_WATERMARK.replace(tzinfo=None)
    return row[0], row[1]

def _last_successful_fingerprint(cursor, schema_name: str, table_name: str):
    cursor.execute("""
        SELECT TOP (1) schema_fingerprint
        FROM dbo.etl_table_audit
        WHERE source_schema = %s AND table_name = %s
          AND status = 'SUCCESS' AND schema_fingerprint IS NOT NULL
        ORDER BY audit_id DESC
    """, (schema_name, table_name))
    row = cursor.fetchone()
    return row[0] if row else None

def _insert_audit(cursor, airflow_run_id, database, schema_name, table_name,
                  watermark_column, previous, upper, fingerprint, gcs_prefix):
    cursor.execute("""
        INSERT INTO dbo.etl_table_audit
        (airflow_run_id, source_database, source_schema, table_name,
         watermark_column, previous_watermark, upper_watermark,
         schema_fingerprint, gcs_prefix, status)
        OUTPUT INSERTED.audit_id
        VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, 'RUNNING')
    """, (airflow_run_id, database, schema_name, table_name,
          watermark_column, previous, upper, fingerprint, gcs_prefix))
    return cursor.fetchone()[0]

def _update_audit(cursor, audit_id, status, rows, files, bytes_uploaded,
                  new_watermark=None, error=None):
    cursor.execute("""
        UPDATE dbo.etl_table_audit
        SET status = %s, rows_extracted = %s, parquet_files_uploaded = %s,
            bytes_uploaded = %s, new_watermark = %s,
            ended_at_utc = SYSUTCDATETIME(), error_message = %s
        WHERE audit_id = %s
    """, (status, rows, files, bytes_uploaded, new_watermark, error, audit_id))

def _upload_chunks(database, schema_name, table_name, watermark_column,
                   previous, upper, gcs_prefix, conn):
    gcs = GCSHook(gcp_conn_id=GCP_CONN_ID)
    uploaded_files = 0
    total_rows = 0
    total_bytes = 0
    quoted_schema = _quote_identifier(schema_name)
    quoted_table = _quote_identifier(table_name)
    quoted_watermark = _quote_identifier(watermark_column)

    # SQL Server uses pymssql parameter markers (%s) through MsSqlHook.
    query = f"""
        SELECT *
        FROM {quoted_schema}.{quoted_table}
        WHERE {quoted_watermark} > %s
          AND {quoted_watermark} <= %s
        ORDER BY {quoted_watermark}
    """
    with tempfile.TemporaryDirectory(prefix="ecommerce_etl_") as temp_dir:
        chunks = pd.read_sql_query(
            query, conn,
            params=(previous, upper),
            chunksize=CHUNK_SIZE
        )
        for index, frame in enumerate(chunks):
            if frame.empty:
                continue
            local_file = Path(temp_dir) / f"part-{index:05d}.parquet"
            frame.to_parquet(local_file, index=False, engine="pyarrow", compression="snappy")
            object_name = f"{gcs_prefix}/part-{index:05d}.parquet"
            gcs.upload(
                bucket_name=GCS_BUCKET,
                object_name=object_name,
                filename=str(local_file),
                mime_type="application/vnd.apache.parquet",
                gzip=False,
            )
            # Verify that the object exists before considering this chunk complete.
            if not gcs.exists(bucket_name=GCS_BUCKET, object_name=object_name):
                raise RuntimeError(f"GCS verification failed for gs://{GCS_BUCKET}/{object_name}")
            uploaded_files += 1
            total_rows += len(frame)
            total_bytes += local_file.stat().st_size
    return total_rows, uploaded_files, total_bytes

def process_database_tables(database: str, airflow_run_id: str, dag_id: str):
    if not GCS_BUCKET:
        raise ValueError("Set ECOMMERCE_GCS_BUCKET in the Airflow environment before running the DAG.")

    hook = _hook(database)
    conn = hook.get_conn()
    summary = {"database": database, "success": [], "failed": [], "skipped": []}
    run_id = None

    try:
        conn.autocommit(False)
        cursor = conn.cursor()
        _ensure_metadata_columns(cursor)
        cursor.execute("""
            SELECT run_id
            FROM dbo.etl_pipeline_runs
            WHERE dag_id = %s AND airflow_run_id = %s
        """, (dag_id, airflow_run_id))
        existing_run = cursor.fetchone()
        if existing_run:
            run_id = existing_run[0]
            cursor.execute("""
                UPDATE dbo.etl_pipeline_runs
                SET status = 'RUNNING', ended_at_utc = NULL, error_message = NULL
                WHERE run_id = %s
            """, (run_id,))
        else:
            cursor.execute("""
                INSERT INTO dbo.etl_pipeline_runs
                    (dag_id, airflow_run_id, source_database, status, tables_total)
                OUTPUT INSERTED.run_id
                VALUES (%s, %s, %s, 'RUNNING', 0)
            """, (dag_id, airflow_run_id, database))
            run_id = cursor.fetchone()[0]
        conn.commit()

        cursor.execute("""
            SELECT source_schema, table_name
            FROM dbo.etl_table_watermarks
            ORDER BY source_schema, table_name
        """)
        tables = cursor.fetchall()
        cursor.execute("""
            UPDATE dbo.etl_pipeline_runs SET tables_total = %s WHERE run_id = %s
        """, (len(tables), run_id))
        conn.commit()

        for schema_name, table_name in tables:
            audit_id = None
            rows = files = bytes_uploaded = 0
            watermark_column = "updated_at"
            previous = INITIAL_WATERMARK.replace(tzinfo=None)
            upper = datetime.now(timezone.utc).replace(tzinfo=None)
            try:
                # A table already completed in this Airflow run is not reprocessed on task retry.
                cursor = conn.cursor()
                cursor.execute("""
                    SELECT TOP (1) status
                    FROM dbo.etl_table_audit
                    WHERE airflow_run_id = %s
                      AND source_schema = %s AND table_name = %s
                    ORDER BY audit_id DESC
                """, (airflow_run_id, schema_name, table_name))
                same_run = cursor.fetchone()
                if same_run and same_run[0] == "SUCCESS":
                    summary["skipped"].append(table_name)
                    continue

                # Each table uses its own transaction; a failed table does not block other tables.
                watermark_column, previous = _table_watermark(cursor, schema_name, table_name)
                if not watermark_column:
                    watermark_column = "updated_at"
                schema_rows, fingerprint = _schema_info(cursor, schema_name, table_name)

                available_columns = {str(r[0]).lower() for r in schema_rows}
                if watermark_column.lower() not in available_columns:
                    raise RuntimeError(
                        f"Watermark column {watermark_column!r} is missing from {schema_name}.{table_name}. "
                        "Add/fix the watermark column or update the metadata configuration."
                    )

                previous_fp = _last_successful_fingerprint(cursor, schema_name, table_name)
                schema_changed = bool(previous_fp and previous_fp != fingerprint)
                if schema_changed and not ALLOW_SCHEMA_EVOLUTION:
                    raise RuntimeError(
                        f"SCHEMA_CHANGED for {schema_name}.{table_name}. "
                        "Column definition fingerprint differs from the last successful load. "
                        "Review the change, then set ECOMMERCE_ALLOW_SCHEMA_EVOLUTION=true "
                        "for an approved run."
                    )
                if schema_changed:
                    LOG.warning("Approved schema evolution detected for %s.%s", schema_name, table_name)

                upper = _fetch_one(cursor, "SELECT SYSUTCDATETIME()")
                if previous is None:
                    previous = INITIAL_WATERMARK.replace(tzinfo=None)

                # Optional overlap is disabled by default so a later run processes only
                # records newer than the committed watermark. Enable only if downstream
                # Bronze deduplication by primary key + updated_at is implemented.
                overlap_start = previous - timedelta(minutes=OVERLAP_MINUTES)
                load_date = datetime.now(timezone.utc).strftime("%Y-%m-%d")
                # Keep the Bronze layout partitioned by load date only.
                # Example: bronze/oms_db/customers/load_date=2026-12-21/part-00000.parquet
                gcs_prefix = (
                    f"bronze/{DATABASES[database]['folder']}/{table_name}/"
                    f"load_date={load_date}"
                )
                audit_id = _insert_audit(
                    cursor, airflow_run_id, database, schema_name, table_name,
                    watermark_column, previous, upper, fingerprint, gcs_prefix
                )
                conn.commit()

                rows, files, bytes_uploaded = _upload_chunks(
                    database, schema_name, table_name, watermark_column,
                    overlap_start, upper, gcs_prefix, conn
                )

                # Advance only after every Parquet object is verified.
                cursor = conn.cursor()
                cursor.execute("""
                    UPDATE dbo.etl_table_watermarks
                    SET last_successful_watermark = %s,
                        last_successful_run_id = %s,
                        last_status = 'SUCCESS',
                        updated_at = SYSUTCDATETIME()
                    WHERE source_schema = %s AND table_name = %s
                """, (upper, airflow_run_id, schema_name, table_name))
                _update_audit(cursor, audit_id, "SUCCESS", rows, files, bytes_uploaded, upper)
                conn.commit()
                summary["success"].append(table_name)
                LOG.info("%s.%s success rows=%s files=%s", schema_name, table_name, rows, files)

            except Exception as exc:
                conn.rollback()
                error_text = str(exc)[:4000]
                LOG.exception("Table failed: %s.%s", schema_name, table_name)
                # Preserve watermark; record a failed audit when possible.
                try:
                    cursor = conn.cursor()
                    if audit_id is None:
                        wm_col = watermark_column if "watermark_column" in locals() else "updated_at"
                        prev = previous if "previous" in locals() else INITIAL_WATERMARK.replace(tzinfo=None)
                        upper_fail = upper if "upper" in locals() else datetime.now(timezone.utc).replace(tzinfo=None)
                        audit_id = _insert_audit(
                            cursor, airflow_run_id, database, schema_name, table_name,
                            wm_col, prev, upper_fail, None, None
                        )
                    _update_audit(cursor, audit_id, "FAILED", rows, files, bytes_uploaded, None, error_text)
                    cursor.execute("""
                        UPDATE dbo.etl_table_watermarks SET last_status = 'FAILED',
                            updated_at = SYSUTCDATETIME()
                        WHERE source_schema = %s AND table_name = %s
                    """, (schema_name, table_name))
                    conn.commit()
                except Exception:
                    conn.rollback()
                    LOG.exception("Could not persist failure audit for %s.%s", schema_name, table_name)
                summary["failed"].append({"table": table_name, "error": error_text})

        cursor = conn.cursor()
        final_status = "FAILED" if summary["failed"] else "SUCCESS"
        cursor.execute("""
            UPDATE dbo.etl_pipeline_runs
            SET status = %s, ended_at_utc = SYSUTCDATETIME(),
                tables_succeeded = %s, tables_failed = %s,
                error_message = %s
            WHERE run_id = %s
        """, (final_status, len(summary["success"]), len(summary["failed"]),
              json.dumps(summary["failed"])[:4000] if summary["failed"] else None, run_id))
        conn.commit()

    finally:
        conn.close()

    if summary["failed"]:
        raise RuntimeError(
            f"{database}: {len(summary['failed'])} table(s) failed. "
            f"Successful tables are checkpointed; next DAG run will retry failed tables. "
            f"Details: {summary['failed']}"
        )
    return summary
