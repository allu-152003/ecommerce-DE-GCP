/*
Run the matching block in the matching source database after metadata_setup_template.sql.
The generator schema scripts add created_at/updated_at to business tables where applicable.
Verify each table has dbo.updated_at before seeding; the Airflow code fails and audits
tables that do not expose the configured watermark column.
*/
-- ecommerce_oms_db
IF DB_NAME() = 'ecommerce_oms_db'
BEGIN
    INSERT dbo.etl_table_watermarks (source_schema, table_name, watermark_column)
    SELECT 'dbo', v.table_name, 'updated_at'
    FROM (VALUES
      ('marketplaces'),('sellers'),('customers'),('customer_addresses'),('categories'),
      ('products'),('seller_listings'),('orders'),('order_items'),
      ('order_status_history'),('replacement_return_requests')
    ) v(table_name)
    WHERE NOT EXISTS (
      SELECT 1 FROM dbo.etl_table_watermarks w
      WHERE w.source_schema='dbo' AND w.table_name=v.table_name
    );
END;
GO

-- ecommerce_payment_db
IF DB_NAME() = 'ecommerce_payment_db'
BEGIN
    INSERT dbo.etl_table_watermarks (source_schema, table_name, watermark_column)
    SELECT 'dbo', v.table_name, 'updated_at'
    FROM (VALUES
      ('payment_methods'),('payment_transactions'),('payment_attempts'),('cod_collection_records'),
      ('fund_accounts'),('fund_account_transactions'),('rcn_records'),('bank_statement_headers'),
      ('bank_statement_lines'),('refunds'),('commission_rules'),('seller_settlement_batches'),
      ('seller_settlement_lines'),('seller_payout_transactions')
    ) v(table_name)
    WHERE NOT EXISTS (
      SELECT 1 FROM dbo.etl_table_watermarks w
      WHERE w.source_schema='dbo' AND w.table_name=v.table_name
    );
END;
GO

-- ecommerce_warehouse_db
IF DB_NAME() = 'ecommerce_warehouse_db'
BEGIN
    INSERT dbo.etl_table_watermarks (source_schema, table_name, watermark_column)
    SELECT 'dbo', v.table_name, 'updated_at'
    FROM (VALUES
      ('warehouses'),('inventory'),('inventory_movements'),('warehouse_orders'),
      ('picking_packing'),('shipments'),('shipment_tracking_events')
    ) v(table_name)
    WHERE NOT EXISTS (
      SELECT 1 FROM dbo.etl_table_watermarks w
      WHERE w.source_schema='dbo' AND w.table_name=v.table_name
    );
END;
GO

-- ecommerce_logistics_db
IF DB_NAME() = 'ecommerce_logistics_db'
BEGIN
    INSERT dbo.etl_table_watermarks (source_schema, table_name, watermark_column)
    SELECT 'dbo', v.table_name, 'updated_at'
    FROM (VALUES
      ('logistics_partners'),('partner_service_areas'),('logistics_shipments'),
      ('delivery_attempts'),('cod_collections'),('cod_remittances'),
      ('reverse_logistics'),('logistics_invoices')
    ) v(table_name)
    WHERE NOT EXISTS (
      SELECT 1 FROM dbo.etl_table_watermarks w
      WHERE w.source_schema='dbo' AND w.table_name=v.table_name
    );
END;
GO
