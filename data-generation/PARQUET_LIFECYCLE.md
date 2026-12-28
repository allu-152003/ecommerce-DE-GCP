# Temporary Parquet file lifecycle

Each generator creates bounded Parquet batches with unique filenames in `data/temporary_batches/`, so a retained failed batch is not silently overwritten by a later attempt.
For each batch, the loader:
1. writes the generated rows to a Parquet file;
2. reads the Parquet file in bounded row groups;
3. inserts rows into SQL Server using `pyodbc.fast_executemany`;
4. commits the SQL transaction;
5. deletes the Parquet file only after the commit succeeds.

If insertion fails, the transaction is rolled back and the Parquet file is retained for inspection/retry. Do not manually delete files while a load is running. After a successful run, the temporary batch directory should be empty.

The loader does not use SQL Server's native `BULK INSERT` to read Parquet because SQL Server does not natively treat Parquet as a standard `BULK INSERT` input format. Parquet is decoded with PyArrow and sent through ODBC batch insertion.
