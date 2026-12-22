"""Parquet -> pyodbc fast_executemany. Deletes each Parquet batch only after commit."""
import pyodbc, pyarrow.parquet as pq
from config.config import *

def connect(database=None, autocommit=False):
    parts=[f"DRIVER={{{ODBC_DRIVER}}}",f"SERVER={SQLSERVER_SERVER}",
           "TrustServerCertificate=yes" if TRUST_SERVER_CERTIFICATE else "TrustServerCertificate=no"]
    parts.append("Trusted_Connection=yes" if TRUSTED_CONNECTION else f"UID={SQL_USERNAME};PWD={SQL_PASSWORD}")
    if database: parts.append(f"DATABASE={database}")
    return pyodbc.connect(";".join(parts),autocommit=autocommit)

def parquet_to_sql(database, table, parquet_path, columns, delete_after_success=True):
    """Load a Parquet file into SQL Server and safely close all handles on Windows.

    The database transaction is committed only after every row group is loaded.
    The Parquet source handle and ODBC resources are closed before file cleanup.
    """
    import os
    import time

    conn = None
    cur = None
    load_succeeded = False

    try:
        conn = connect(database)
        cur = conn.cursor()
        cur.fast_executemany = True

        colsql = ",".join(f"[{c}]" for c in columns)
        marks = ",".join("?" for _ in columns)
        sql = f"INSERT INTO dbo.[{table}] ({colsql}) VALUES ({marks})"

        # Keep the file context explicit: Windows will not allow deletion while
        # the Parquet reader still owns an open handle.
        with open(parquet_path, "rb") as parquet_file:
            pf = pq.ParquetFile(parquet_file)
            for batch in pf.iter_batches(batch_size=BATCH_SIZE, columns=columns):
                rows = list(zip(*(batch.column(i).to_pylist() for i in range(len(columns)))))
                if rows:
                    cur.executemany(sql, rows)
            del pf

        conn.commit()
        load_succeeded = True

    except Exception:
        # Roll back only while the connection is still available.
        if conn is not None:
            try:
                conn.rollback()
            except Exception:
                pass
        raise

    finally:
        # Close each resource independently so one close failure does not
        # prevent the other resource from being released.
        if cur is not None:
            try:
                cur.close()
            except Exception:
                pass
        if conn is not None:
            try:
                conn.close()
            except Exception:
                pass

    if load_succeeded and delete_after_success:
        # Antivirus/indexing software can briefly hold a newly closed file.
        # Retry a few times; if still locked, keep the file and do not mark the
        # successful SQL load as failed.
        for attempt in range(4):
            try:
                os.remove(parquet_path)
                break
            except FileNotFoundError:
                break
            except PermissionError:
                if attempt == 3:
                    print(
                        f"WARNING: SQL load succeeded, but could not delete Parquet file "
                        f"'{parquet_path}'. The file was retained for manual cleanup."
                    )
                else:
                    time.sleep(0.5 * (attempt + 1))

    return True

def write_parquet_batch(rows, columns, path):
    """Write tuple/list or dict rows to Parquet using column positions, not row positions."""
    import pyarrow as pa
    import pyarrow.parquet as pq

    if not rows:
        raise ValueError("Cannot write an empty Parquet batch.")

    arrays = {column: [] for column in columns}
    for row_number, row in enumerate(rows, start=1):
        if isinstance(row, dict):
            missing = [column for column in columns if column not in row]
            if missing:
                raise ValueError(
                    f"Row {row_number} is missing required columns: {missing}"
                )
            values = [row[column] for column in columns]
        else:
            if len(row) != len(columns):
                raise ValueError(
                    f"Row {row_number} has {len(row)} values, but "
                    f"{len(columns)} columns were supplied: {columns}"
                )
            values = list(row)

        for column, value in zip(columns, values):
            arrays[column].append(value)

    table = pa.Table.from_pydict(arrays)
    pq.write_table(table, path, compression=PARQUET_COMPRESSION)
