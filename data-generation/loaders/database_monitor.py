from loaders.bulk_loader import connect
DBS=["ecommerce_oms_db","ecommerce_payment_db","ecommerce_warehouse_db","ecommerce_logistics_db"]
def report():
    total=0
    for db in DBS:
        c=connect(db); q=c.cursor()
        q.execute("SELECT SUM(size)*8.0/1024/1024 FROM sys.database_files")
        gb=float(q.fetchone()[0] or 0); total+=gb
        q.execute("SELECT SUM(row_count) FROM sys.dm_db_partition_stats WHERE index_id IN (0,1)")
        n=int(q.fetchone()[0] or 0)
        print(f"{db}: allocated={gb:.2f} GB, rows={n:,}")
        c.close()
    print(f"TOTAL allocated: {total:.2f} GB")
