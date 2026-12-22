IF DB_ID('ecommerce_payment_db') IS NULL CREATE DATABASE ecommerce_payment_db;
GO
USE ecommerce_payment_db;
GO
IF OBJECT_ID(N'dbo.payment_methods', N'U') IS NULL CREATE TABLE dbo.payment_methods(payment_method_id INT PRIMARY KEY,method_type VARCHAR(30),provider VARCHAR(60),is_active BIT);
IF OBJECT_ID(N'dbo.payment_transactions', N'U') IS NULL CREATE TABLE dbo.payment_transactions(payment_id BIGINT PRIMARY KEY,order_id BIGINT,customer_id BIGINT,gateway_name VARCHAR(50),gateway_transaction_id VARCHAR(120),utr_no VARCHAR(40) NULL,transaction_amount DECIMAL(16,2),transaction_status VARCHAR(30),payment_mode VARCHAR(20),transaction_date DATETIME2,data_quality_flag VARCHAR(40));
IF OBJECT_ID(N'dbo.payment_attempts', N'U') IS NULL CREATE TABLE dbo.payment_attempts(attempt_id BIGINT PRIMARY KEY,payment_id BIGINT NULL,order_id BIGINT,attempt_number TINYINT,gateway_name VARCHAR(50),attempt_amount DECIMAL(16,2),attempt_status VARCHAR(30),attempted_at DATETIME2);
IF OBJECT_ID(N'dbo.cod_collection_records', N'U') IS NULL CREATE TABLE dbo.cod_collection_records(cod_id BIGINT PRIMARY KEY,order_id BIGINT,shipment_id BIGINT NULL,expected_amount DECIMAL(16,2),collected_amount DECIMAL(16,2),collection_status VARCHAR(30),collected_at DATETIME2 NULL);
IF OBJECT_ID(N'dbo.fund_accounts', N'U') IS NULL CREATE TABLE dbo.fund_accounts(fund_account_id INT PRIMARY KEY,account_name VARCHAR(100),account_type VARCHAR(30),bank_name VARCHAR(80),account_mask VARCHAR(30));
IF OBJECT_ID(N'dbo.fund_account_transactions', N'U') IS NULL CREATE TABLE dbo.fund_account_transactions(fund_transaction_id BIGINT PRIMARY KEY,fund_account_id INT,order_id BIGINT NULL,transaction_type VARCHAR(30),transaction_amount DECIMAL(16,2),credit_debit CHAR(1),transaction_date DATETIME2,reference_number VARCHAR(100),FOREIGN KEY(fund_account_id) REFERENCES dbo.fund_accounts(fund_account_id));
IF OBJECT_ID(N'dbo.rcn_records', N'U') IS NULL CREATE TABLE dbo.rcn_records(rcn_id BIGINT PRIMARY KEY,rcn_reference_number VARCHAR(100),order_id BIGINT,payment_id BIGINT NULL,rcn_source VARCHAR(30),expected_amount DECIMAL(16,2),rcn_amount DECIMAL(16,2),rcn_status VARCHAR(30),created_at DATETIME2);
IF OBJECT_ID(N'dbo.bank_statement_headers', N'U') IS NULL CREATE TABLE dbo.bank_statement_headers(statement_id BIGINT PRIMARY KEY,fund_account_id INT,source_file_name VARCHAR(200),statement_from DATE,statement_to DATE,received_at DATETIME2,FOREIGN KEY(fund_account_id) REFERENCES dbo.fund_accounts(fund_account_id));
IF OBJECT_ID(N'dbo.bank_statement_lines', N'U') IS NULL CREATE TABLE dbo.bank_statement_lines(statement_line_id BIGINT PRIMARY KEY,statement_id BIGINT,bank_reference_number VARCHAR(100),transaction_reference VARCHAR(100),credit_amount DECIMAL(16,2),debit_amount DECIMAL(16,2),transaction_date DATETIME2,description NVARCHAR(250),FOREIGN KEY(statement_id) REFERENCES dbo.bank_statement_headers(statement_id));
IF OBJECT_ID(N'dbo.refunds', N'U') IS NULL CREATE TABLE dbo.refunds(refund_id BIGINT PRIMARY KEY,payment_id BIGINT NULL,order_id BIGINT,refund_amount DECIMAL(16,2),refund_reason VARCHAR(150),refund_status VARCHAR(30),initiated_at DATETIME2);
IF OBJECT_ID(N'dbo.commission_rules', N'U') IS NULL CREATE TABLE dbo.commission_rules(rule_id INT PRIMARY KEY,marketplace_id INT,category_id INT,commission_rate DECIMAL(7,4),effective_from DATE,effective_to DATE NULL);
IF OBJECT_ID(N'dbo.seller_settlement_batches', N'U') IS NULL CREATE TABLE dbo.seller_settlement_batches(settlement_id BIGINT PRIMARY KEY,seller_id BIGINT,marketplace_id INT,settlement_period_start DATE,settlement_period_end DATE,gross_amount DECIMAL(18,2),commission_amount DECIMAL(18,2),fee_amount DECIMAL(18,2),tax_deduction_amount DECIMAL(18,2),refund_adjustment DECIMAL(18,2),net_payable DECIMAL(18,2),settlement_status VARCHAR(30),created_at DATETIME2);
IF OBJECT_ID(N'dbo.seller_settlement_lines', N'U') IS NULL CREATE TABLE dbo.seller_settlement_lines(settlement_line_id BIGINT PRIMARY KEY,settlement_id BIGINT,seller_id BIGINT,marketplace_id INT,order_id BIGINT,order_item_id BIGINT NULL,gross_sales_amount DECIMAL(16,2),commission_amount DECIMAL(16,2),other_fees DECIMAL(16,2),tax_deductions DECIMAL(16,2),refund_adjustment DECIMAL(16,2),expected_payable DECIMAL(16,2),line_status VARCHAR(30),created_at DATETIME2,FOREIGN KEY(settlement_id) REFERENCES dbo.seller_settlement_batches(settlement_id));
IF OBJECT_ID(N'dbo.seller_payout_transactions', N'U') IS NULL CREATE TABLE dbo.seller_payout_transactions(payout_id BIGINT PRIMARY KEY,settlement_id BIGINT,seller_id BIGINT,payout_reference VARCHAR(100),payout_amount DECIMAL(18,2),payout_status VARCHAR(30),payout_date DATETIME2,FOREIGN KEY(settlement_id) REFERENCES dbo.seller_settlement_batches(settlement_id));
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name=N'IX_payment_order' AND object_id=OBJECT_ID(N'dbo.payment_transactions')) CREATE INDEX IX_payment_order ON dbo.payment_transactions(order_id);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name=N'IX_settlement_seller' AND object_id=OBJECT_ID(N'dbo.seller_settlement_batches')) CREATE INDEX IX_settlement_seller ON dbo.seller_settlement_batches(seller_id,settlement_period_end);

IF COL_LENGTH('dbo.payment_transactions','utr_no') IS NULL ALTER TABLE dbo.payment_transactions ADD utr_no VARCHAR(40) NULL;
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name='UX_payment_utr_no' AND object_id=OBJECT_ID('dbo.payment_transactions')) CREATE UNIQUE INDEX UX_payment_utr_no ON dbo.payment_transactions(utr_no) WHERE utr_no IS NOT NULL;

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
