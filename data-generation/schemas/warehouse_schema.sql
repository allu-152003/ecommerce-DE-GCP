IF DB_ID('ecommerce_warehouse_db') IS NULL CREATE DATABASE ecommerce_warehouse_db;
GO
USE ecommerce_warehouse_db;
GO
IF OBJECT_ID(N'dbo.warehouses', N'U') IS NULL CREATE TABLE dbo.warehouses(warehouse_id INT PRIMARY KEY,warehouse_name VARCHAR(120),city VARCHAR(80),state VARCHAR(80),warehouse_type VARCHAR(40),warehouse_status VARCHAR(30));
IF OBJECT_ID(N'dbo.inventory', N'U') IS NULL CREATE TABLE dbo.inventory(inventory_id BIGINT PRIMARY KEY,warehouse_id INT,product_id BIGINT,available_quantity INT,reserved_quantity INT,damaged_quantity INT,last_updated DATETIME2);
IF OBJECT_ID(N'dbo.inventory_movements', N'U') IS NULL CREATE TABLE dbo.inventory_movements(movement_id BIGINT PRIMARY KEY,warehouse_id INT,product_id BIGINT,order_id BIGINT NULL,movement_type VARCHAR(30),quantity INT,reference_number VARCHAR(100),movement_timestamp DATETIME2,event_payload NVARCHAR(500));
IF OBJECT_ID(N'dbo.warehouse_orders', N'U') IS NULL CREATE TABLE dbo.warehouse_orders(warehouse_order_id BIGINT PRIMARY KEY,order_id BIGINT,warehouse_id INT,fulfillment_status VARCHAR(30),assigned_at DATETIME2,completed_at DATETIME2 NULL);
IF OBJECT_ID(N'dbo.picking_packing', N'U') IS NULL CREATE TABLE dbo.picking_packing(operation_id BIGINT PRIMARY KEY,warehouse_order_id BIGINT,order_item_id BIGINT NULL,product_id BIGINT,picked_quantity INT,packed_quantity INT,picker_id BIGINT,packing_status VARCHAR(30),operation_timestamp DATETIME2,operation_payload NVARCHAR(400));
IF OBJECT_ID(N'dbo.shipments', N'U') IS NULL CREATE TABLE dbo.shipments(shipment_id BIGINT PRIMARY KEY,order_id BIGINT,warehouse_order_id BIGINT,courier_partner VARCHAR(80),tracking_number VARCHAR(100),shipment_status VARCHAR(30),dispatch_date DATETIME2 NULL,expected_delivery_date DATETIME2 NULL,actual_delivery_date DATETIME2 NULL,shipping_cost DECIMAL(12,2));
IF OBJECT_ID(N'dbo.shipment_tracking_events', N'U') IS NULL CREATE TABLE dbo.shipment_tracking_events(tracking_event_id BIGINT PRIMARY KEY,shipment_id BIGINT,tracking_number VARCHAR(100),event_location VARCHAR(100),event_status VARCHAR(50),event_description NVARCHAR(300),event_timestamp DATETIME2,event_payload NVARCHAR(500));
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name=N'IX_shipments_order' AND object_id=OBJECT_ID(N'dbo.shipments')) CREATE INDEX IX_shipments_order ON dbo.shipments(order_id);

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
