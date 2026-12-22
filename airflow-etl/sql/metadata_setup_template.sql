/*
Run this script separately in each source database:
  ecommerce_oms_db
  ecommerce_payment_db
  ecommerce_warehouse_db
  ecommerce_logistics_db

The Airflow common module expects these tables and columns. The template is
idempotent for table creation. Seed the watermark table with the business tables
belonging to the current database (see the INSERT examples below).
*/
IF OBJECT_ID('dbo.etl_table_watermarks', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.etl_table_watermarks (
        source_schema SYSNAME NOT NULL,
        table_name SYSNAME NOT NULL,
        watermark_column SYSNAME NOT NULL
            CONSTRAINT DF_etl_table_watermarks_column DEFAULT ('updated_at'),
        last_successful_watermark DATETIME2(3) NOT NULL
            CONSTRAINT DF_etl_table_watermarks_initial DEFAULT ('1909-01-01T00:00:00'),
        last_successful_run_id NVARCHAR(250) NULL,
        last_status VARCHAR(20) NOT NULL
            CONSTRAINT DF_etl_table_watermarks_status DEFAULT ('PENDING'),
        updated_at DATETIME2(3) NOT NULL
            CONSTRAINT DF_etl_table_watermarks_updated DEFAULT SYSUTCDATETIME(),
        CONSTRAINT PK_etl_table_watermarks PRIMARY KEY (source_schema, table_name)
    );
END;
GO

IF OBJECT_ID('dbo.etl_table_audit', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.etl_table_audit (
        audit_id BIGINT IDENTITY(1,1) NOT NULL PRIMARY KEY,
        airflow_run_id NVARCHAR(250) NOT NULL,
        source_database SYSNAME NOT NULL,
        source_schema SYSNAME NOT NULL,
        table_name SYSNAME NOT NULL,
        watermark_column SYSNAME NULL,
        previous_watermark DATETIME2(3) NULL,
        upper_watermark DATETIME2(3) NULL,
        schema_fingerprint NVARCHAR(128) NULL,
        gcs_prefix NVARCHAR(2048) NULL,
        status VARCHAR(20) NOT NULL,
        rows_extracted BIGINT NOT NULL CONSTRAINT DF_etl_table_audit_rows DEFAULT (0),
        parquet_files_uploaded INT NOT NULL CONSTRAINT DF_etl_table_audit_files DEFAULT (0),
        bytes_uploaded BIGINT NOT NULL CONSTRAINT DF_etl_table_audit_bytes DEFAULT (0),
        new_watermark DATETIME2(3) NULL,
        started_at_utc DATETIME2(3) NOT NULL CONSTRAINT DF_etl_table_audit_started DEFAULT SYSUTCDATETIME(),
        ended_at_utc DATETIME2(3) NULL,
        error_message NVARCHAR(4000) NULL
    );
END;
GO

IF OBJECT_ID('dbo.etl_pipeline_runs', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.etl_pipeline_runs (
        run_id BIGINT IDENTITY(1,1) NOT NULL PRIMARY KEY,
        dag_id NVARCHAR(250) NOT NULL,
        airflow_run_id NVARCHAR(250) NOT NULL,
        source_database SYSNAME NOT NULL,
        status VARCHAR(20) NOT NULL,
        tables_total INT NOT NULL CONSTRAINT DF_etl_pipeline_runs_total DEFAULT (0),
        tables_succeeded INT NOT NULL CONSTRAINT DF_etl_pipeline_runs_succeeded DEFAULT (0),
        tables_failed INT NOT NULL CONSTRAINT DF_etl_pipeline_runs_failed DEFAULT (0),
        started_at_utc DATETIME2(3) NOT NULL CONSTRAINT DF_etl_pipeline_runs_started DEFAULT SYSUTCDATETIME(),
        ended_at_utc DATETIME2(3) NULL,
        error_message NVARCHAR(4000) NULL,
        CONSTRAINT UQ_etl_pipeline_runs UNIQUE (dag_id, airflow_run_id)
    );
END;
GO

/*
Seed only the business tables in the database where this script is running.
The four table lists are documented in data-generation/README.md.
Use the relevant INSERT block from metadata_seed_tables.sql.
*/
