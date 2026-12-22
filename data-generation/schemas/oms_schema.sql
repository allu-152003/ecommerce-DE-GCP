IF DB_ID('ecommerce_oms_db') IS NULL CREATE DATABASE ecommerce_oms_db;
GO
USE ecommerce_oms_db;
GO
IF OBJECT_ID(N'dbo.marketplaces', N'U') IS NULL CREATE TABLE dbo.marketplaces(marketplace_id INT PRIMARY KEY,marketplace_name VARCHAR(80),country VARCHAR(50));
IF OBJECT_ID(N'dbo.sellers', N'U') IS NULL CREATE TABLE dbo.sellers(seller_id BIGINT PRIMARY KEY,seller_name NVARCHAR(180),business_email VARCHAR(255),gst_number VARCHAR(30),seller_status VARCHAR(30),registration_date DATETIME2);
IF OBJECT_ID(N'dbo.customers', N'U') IS NULL CREATE TABLE dbo.customers(customer_id BIGINT PRIMARY KEY,first_name NVARCHAR(80),last_name NVARCHAR(80),email VARCHAR(255),phone VARCHAR(25),registration_date DATETIME2,customer_status VARCHAR(30),data_quality_flag VARCHAR(40));
IF OBJECT_ID(N'dbo.customer_addresses', N'U') IS NULL CREATE TABLE dbo.customer_addresses(address_id BIGINT PRIMARY KEY,customer_id BIGINT,address_line NVARCHAR(250),city NVARCHAR(80),state NVARCHAR(80),postal_code VARCHAR(15),is_default BIT,created_at DATETIME2,FOREIGN KEY(customer_id) REFERENCES dbo.customers(customer_id));
IF OBJECT_ID(N'dbo.categories', N'U') IS NULL CREATE TABLE dbo.categories(category_id INT PRIMARY KEY,category_name VARCHAR(100),parent_category_id INT NULL);
IF OBJECT_ID(N'dbo.products', N'U') IS NULL CREATE TABLE dbo.products(product_id BIGINT PRIMARY KEY,category_id INT,product_name NVARCHAR(200),brand VARCHAR(80),product_description NVARCHAR(500),FOREIGN KEY(category_id) REFERENCES dbo.categories(category_id));
IF OBJECT_ID(N'dbo.seller_listings', N'U') IS NULL CREATE TABLE dbo.seller_listings(listing_id BIGINT PRIMARY KEY,seller_id BIGINT,product_id BIGINT,marketplace_id INT,selling_price DECIMAL(14,2),seller_cost_price DECIMAL(14,2),listing_status VARCHAR(30),created_at DATETIME2,FOREIGN KEY(seller_id) REFERENCES dbo.sellers(seller_id),FOREIGN KEY(product_id) REFERENCES dbo.products(product_id),FOREIGN KEY(marketplace_id) REFERENCES dbo.marketplaces(marketplace_id));
IF OBJECT_ID(N'dbo.orders', N'U') IS NULL CREATE TABLE dbo.orders(order_id BIGINT PRIMARY KEY,customer_id BIGINT,marketplace_id INT,address_id BIGINT NULL,order_date DATETIME2,order_status VARCHAR(30),payment_mode VARCHAR(20),payment_status VARCHAR(30),total_amount DECIMAL(16,2),actual_delivery_date DATETIME2 NULL,replacement_window_expiry_date DATETIME2 NULL,created_at DATETIME2,data_quality_flag VARCHAR(40),FOREIGN KEY(customer_id) REFERENCES dbo.customers(customer_id),FOREIGN KEY(marketplace_id) REFERENCES dbo.marketplaces(marketplace_id));
IF OBJECT_ID(N'dbo.order_items', N'U') IS NULL CREATE TABLE dbo.order_items(order_item_id BIGINT PRIMARY KEY,order_id BIGINT,listing_id BIGINT,seller_id BIGINT,product_id BIGINT,quantity SMALLINT,unit_price DECIMAL(14,2),line_total DECIMAL(16,2),seller_cost_total DECIMAL(16,2),created_at DATETIME2,FOREIGN KEY(order_id) REFERENCES dbo.orders(order_id),FOREIGN KEY(listing_id) REFERENCES dbo.seller_listings(listing_id));
IF OBJECT_ID(N'dbo.order_status_history', N'U') IS NULL CREATE TABLE dbo.order_status_history(history_id BIGINT PRIMARY KEY,order_id BIGINT,new_status VARCHAR(30),changed_at DATETIME2,remarks NVARCHAR(300),FOREIGN KEY(order_id) REFERENCES dbo.orders(order_id));
IF OBJECT_ID(N'dbo.replacement_return_requests', N'U') IS NULL CREATE TABLE dbo.replacement_return_requests(request_id BIGINT PRIMARY KEY,order_id BIGINT,order_item_id BIGINT,request_type VARCHAR(20),reason VARCHAR(150),request_status VARCHAR(30),requested_at DATETIME2,FOREIGN KEY(order_id) REFERENCES dbo.orders(order_id),FOREIGN KEY(order_item_id) REFERENCES dbo.order_items(order_item_id));
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name=N'IX_orders_date' AND object_id=OBJECT_ID(N'dbo.orders')) CREATE INDEX IX_orders_date ON dbo.orders(order_date);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name=N'IX_order_items_seller' AND object_id=OBJECT_ID(N'dbo.order_items')) CREATE INDEX IX_order_items_seller ON dbo.order_items(seller_id,order_id);

-- Central generation metadata and durable ID high-water marks.
IF OBJECT_ID(N'dbo.generator_runs',N'U') IS NULL CREATE TABLE dbo.generator_runs (run_id UNIQUEIDENTIFIER NOT NULL PRIMARY KEY, run_mode VARCHAR(20) NOT NULL, started_at DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME(), completed_at DATETIME2 NULL, status VARCHAR(20) NOT NULL, requested_target_gb DECIMAL(10,2) NULL, new_orders_requested BIGINT NULL, first_order_id BIGINT NULL, last_order_id BIGINT NULL, error_message NVARCHAR(2000) NULL);
IF OBJECT_ID(N'dbo.generator_table_audit',N'U') IS NULL CREATE TABLE dbo.generator_table_audit (audit_id BIGINT IDENTITY(1,1) PRIMARY KEY, run_id UNIQUEIDENTIFIER NOT NULL, database_name SYSNAME NOT NULL, table_name SYSNAME NOT NULL, rows_before BIGINT NOT NULL, rows_after BIGINT NOT NULL, rows_inserted BIGINT NOT NULL, captured_at DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME());
IF OBJECT_ID(N'dbo.generator_id_counters',N'U') IS NULL CREATE TABLE dbo.generator_id_counters (entity_name VARCHAR(80) PRIMARY KEY, last_id BIGINT NOT NULL, updated_at DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME());

GO
-- INCREMENTAL WATERMARK COLUMNS AND UPDATE TRIGGERS
/*
    Incremental extraction audit columns.
    - created_at: record creation timestamp; existing business values are preserved.
    - updated_at: insert timestamp by default; refreshed on every UPDATE.
    - UTC is used consistently.
    This block is idempotent and safe to rerun.
*/
SET NOCOUNT ON;

DECLARE @table_name SYSNAME;
DECLARE @pk_join NVARCHAR(MAX);
DECLARE @trigger_name SYSNAME;
DECLARE @sql NVARCHAR(MAX);
DECLARE @constraint_name SYSNAME;

DECLARE table_cursor CURSOR LOCAL FAST_FORWARD FOR
SELECT t.name
FROM sys.tables AS t
INNER JOIN sys.schemas AS s ON s.schema_id = t.schema_id
WHERE s.name = N'dbo'
  AND t.is_ms_shipped = 0;

OPEN table_cursor;
FETCH NEXT FROM table_cursor INTO @table_name;

WHILE @@FETCH_STATUS = 0
BEGIN
    /* Add created_at if absent; preserve any existing business created_at. */
    IF COL_LENGTH(N'dbo.' + @table_name, N'created_at') IS NULL
    BEGIN
        SET @constraint_name = N'DF_' + LEFT(@table_name, 105) + N'_created_at';
        SET @sql = N'ALTER TABLE dbo.' + QUOTENAME(@table_name) +
            N' ADD created_at DATETIME2(3) NOT NULL CONSTRAINT ' +
            QUOTENAME(@constraint_name) + N' DEFAULT SYSUTCDATETIME() WITH VALUES;';
        EXEC sys.sp_executesql @sql;
    END
    ELSE IF NOT EXISTS
    (
        SELECT 1
        FROM sys.default_constraints dc
        INNER JOIN sys.columns c
            ON c.object_id = dc.parent_object_id
           AND c.column_id = dc.parent_column_id
        WHERE dc.parent_object_id = OBJECT_ID(N'dbo.' + @table_name)
          AND c.name = N'created_at'
    )
    BEGIN
        SET @constraint_name = N'DF_' + LEFT(@table_name, 105) + N'_created_at';
        SET @sql = N'ALTER TABLE dbo.' + QUOTENAME(@table_name) +
            N' ADD CONSTRAINT ' + QUOTENAME(@constraint_name) +
            N' DEFAULT SYSUTCDATETIME() FOR created_at;';
        EXEC sys.sp_executesql @sql;
    END;

    /* Add updated_at as a non-null watermark column. */
    IF COL_LENGTH(N'dbo.' + @table_name, N'updated_at') IS NULL
    BEGIN
        SET @constraint_name = N'DF_' + LEFT(@table_name, 104) + N'_updated_at';
        SET @sql = N'ALTER TABLE dbo.' + QUOTENAME(@table_name) +
            N' ADD updated_at DATETIME2(3) NOT NULL CONSTRAINT ' +
            QUOTENAME(@constraint_name) + N' DEFAULT SYSUTCDATETIME() WITH VALUES;';
        EXEC sys.sp_executesql @sql;
    END
    ELSE
    BEGIN
        IF NOT EXISTS
        (
            SELECT 1
            FROM sys.default_constraints dc
            INNER JOIN sys.columns c
                ON c.object_id = dc.parent_object_id
               AND c.column_id = dc.parent_column_id
            WHERE dc.parent_object_id = OBJECT_ID(N'dbo.' + @table_name)
              AND c.name = N'updated_at'
        )
        BEGIN
            SET @constraint_name = N'DF_' + LEFT(@table_name, 104) + N'_updated_at';
            SET @sql = N'ALTER TABLE dbo.' + QUOTENAME(@table_name) +
                N' ADD CONSTRAINT ' + QUOTENAME(@constraint_name) +
                N' DEFAULT SYSUTCDATETIME() FOR updated_at;';
            EXEC sys.sp_executesql @sql;
        END;

        SET @sql = N'UPDATE dbo.' + QUOTENAME(@table_name) +
            N' SET updated_at = SYSUTCDATETIME() WHERE updated_at IS NULL;';
        EXEC sys.sp_executesql @sql;

        IF EXISTS
        (
            SELECT 1 FROM sys.columns
            WHERE object_id = OBJECT_ID(N'dbo.' + @table_name)
              AND name = N'updated_at'
              AND is_nullable = 1
        )
        BEGIN
            SET @sql = N'ALTER TABLE dbo.' + QUOTENAME(@table_name) +
                N' ALTER COLUMN updated_at DATETIME2(3) NOT NULL;';
            EXEC sys.sp_executesql @sql;
        END;
    END;

    /* Build a set-based UPDATE trigger using the table's primary key. */
    SELECT @pk_join = STRING_AGG(
        CAST(N'target_table.' + QUOTENAME(c.name) + N' = i.' + QUOTENAME(c.name) AS NVARCHAR(MAX)),
        N' AND '
    )
    FROM sys.indexes AS ix
    INNER JOIN sys.index_columns AS ic
        ON ic.object_id = ix.object_id AND ic.index_id = ix.index_id
    INNER JOIN sys.columns AS c
        ON c.object_id = ic.object_id AND c.column_id = ic.column_id
    WHERE ix.object_id = OBJECT_ID(N'dbo.' + @table_name)
      AND ix.is_primary_key = 1;

    IF @pk_join IS NOT NULL
    BEGIN
        SET @trigger_name = N'trg_' + LEFT(@table_name, 105) + N'_updated_at';
        SET @sql = N'CREATE OR ALTER TRIGGER dbo.' + QUOTENAME(@trigger_name) +
            N' ON dbo.' + QUOTENAME(@table_name) + N'
            AFTER UPDATE
            AS
            BEGIN
                SET NOCOUNT ON;
                IF TRIGGER_NESTLEVEL() > 1 RETURN;

                UPDATE target_table
                   SET updated_at = SYSUTCDATETIME()
                FROM dbo.' + QUOTENAME(@table_name) + N' AS target_table
                INNER JOIN inserted AS i
                    ON ' + @pk_join + N';
            END;';
        EXEC sys.sp_executesql @sql;
    END
    ELSE
    BEGIN
        PRINT N'SKIPPED UPDATE trigger: dbo.' + @table_name +
              N' has no primary key. Add a stable key or use CDC for this table.';
    END;

    FETCH NEXT FROM table_cursor INTO @table_name;
END;

CLOSE table_cursor;
DEALLOCATE table_cursor;

PRINT N'Watermark columns and update triggers checked for all dbo tables.';
GO
