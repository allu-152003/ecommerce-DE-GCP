import argparse
import importlib
import shutil
import uuid

from config.config import *
import config.config as cfg
from generators.common import run_sql_file
from loaders.bulk_loader import connect
from loaders.database_monitor import report

DB_TABLES = {
    "ecommerce_oms_db": ["marketplaces", "sellers", "customers", "customer_addresses", "categories", "products", "seller_listings", "orders", "order_items", "order_status_history", "replacement_return_requests"],
    "ecommerce_payment_db": ["payment_methods", "payment_transactions", "payment_attempts", "cod_collection_records", "fund_accounts", "fund_account_transactions", "rcn_records", "bank_statement_headers", "bank_statement_lines", "refunds", "commission_rules", "seller_settlement_batches", "seller_settlement_lines", "seller_payout_transactions"],
    "ecommerce_warehouse_db": ["warehouses", "inventory", "inventory_movements", "warehouse_orders", "picking_packing", "shipments", "shipment_tracking_events"],
    "ecommerce_logistics_db": ["logistics_partners", "partner_service_areas", "logistics_shipments", "delivery_attempts", "cod_collections", "cod_remittances", "reverse_logistics", "logistics_invoices"],
}
DBS = list(DB_TABLES)


def table_counts():
    out = {}
    for db, tables in DB_TABLES.items():
        conn = connect(db)
        cur = conn.cursor()
        for table in tables:
            cur.execute(f"SELECT COUNT_BIG(*) FROM dbo.[{table}]")
            out[(db, table)] = int(cur.fetchone()[0])
        conn.close()
    return out


def allocated_size_gb():
    total = 0.0
    for db in DBS:
        conn = connect(db)
        cur = conn.cursor()
        cur.execute("SELECT SUM(size) * 8.0 / 1024 / 1024 FROM sys.database_files")
        total += float(cur.fetchone()[0] or 0.0)
        conn.close()
    return total


def write_audit(run_id, before, after):
    conn = connect("ecommerce_oms_db")
    cur = conn.cursor()
    for (db, table), count_after in after.items():
        count_before = before.get((db, table), 0)
        cur.execute(
            "INSERT dbo.generator_table_audit(run_id,database_name,table_name,rows_before,rows_after,rows_inserted) VALUES(?,?,?,?,?,?)",
            str(run_id), db, table, count_before, count_after, count_after - count_before,
        )
    conn.commit()
    conn.close()


def set_run_status(run_id, status, last_order_id=None, error=None):
    conn = connect("ecommerce_oms_db")
    cur = conn.cursor()
    cur.execute(
        "UPDATE dbo.generator_runs SET completed_at=SYSUTCDATETIME(), status=?, last_order_id=?, error_message=? WHERE run_id=?",
        status, last_order_id, error[:2000] if error else None, str(run_id),
    )
    conn.commit()
    conn.close()


def main():
    parser = argparse.ArgumentParser(description="Batch-based linked synthetic e-commerce data generator")
    parser.add_argument("--mode", choices=["initial", "incremental"], default="initial")
    parser.add_argument("--target-gb", type=float, default=50.0,
                        help="Target TOTAL allocated SQL Server database size across all four databases")
    parser.add_argument("--incremental-orders", type=int, default=10000,
                        help="Number of new orders for incremental mode")
    parser.add_argument("--batch-orders", type=int, default=10000,
                        help="Orders per generation batch in initial mode (default: 10000)")
    parser.add_argument("--max-batch-orders", type=int, default=25000,
                        help="Maximum automatically scaled batch size (default: 25000)")
    parser.add_argument("--start", default=START_DATE)
    parser.add_argument("--end", default=END_DATE)
    parser.add_argument("--create-schemas", action="store_true")
    args = parser.parse_args()

    if args.end < args.start:
        parser.error("--end must be >= --start")
    if args.target_gb <= 0:
        parser.error("--target-gb must be positive")
    if args.batch_orders < 1 or args.max_batch_orders < args.batch_orders:
        parser.error("Require 1 <= --batch-orders <= --max-batch-orders")
    if args.mode == "incremental" and args.incremental_orders < 1:
        parser.error("--incremental-orders must be positive")

    cfg.START_DATE = args.start
    cfg.END_DATE = args.end

    free_gb = shutil.disk_usage(ROOT).free / (1024 ** 3)
    print(f"Free disk space: {free_gb:.2f} GB; safety reserve: {MIN_FREE_GB} GB")

    if args.create_schemas:
        for filename in ["oms_schema.sql", "payment_schema.sql", "warehouse_schema.sql", "logistics_schema.sql"]:
            run_sql_file(ROOT / "schemas" / filename)
        print("Schema creation checked/completed; existing databases and tables are preserved.")

    conn = connect("ecommerce_oms_db")
    cur = conn.cursor()
    cur.execute("SELECT OBJECT_ID('dbo.generator_runs','U')")
    if cur.fetchone()[0] is None:
        conn.close()
        raise SystemExit("Generator metadata table missing. Run with --create-schemas.")
    cur.execute("SELECT ISNULL(MAX(order_id),0) FROM dbo.orders")
    previous_order_id = int(cur.fetchone()[0])
    cur.execute("""
        SELECT TOP (1) run_id,status,first_order_id,last_order_id,error_message
        FROM dbo.generator_runs
        ORDER BY started_at DESC
    """)
    latest_run = cur.fetchone()
    conn.close()

    # The Python workflow spans four databases and cannot roll back all four
    # with one local transaction. Refuse to append data after an interrupted run.
    if latest_run and str(latest_run[1]).upper() in ("RUNNING", "FAILED"):
        raise SystemExit(
            f"Latest generator run {latest_run[0]} is {latest_run[1]} "
            f"(orders {latest_run[2]}–{latest_run[3]}). The previous batch may be "
            "partially committed across databases. Inspect/repair it or restore the "
            "pre-run backup before starting another generation run."
        )

    before = table_counts()
    baseline_gb = allocated_size_gb()
    print(f"Current allocated size across four databases: {baseline_gb:.2f} GB")

    if args.mode == "initial":
        if baseline_gb >= args.target_gb:
            print(f"Target already reached: {baseline_gb:.2f} GB >= {args.target_gb:.2f} GB. Nothing generated.")
            report()
            return
        remaining_gb = args.target_gb - baseline_gb
        required_free = remaining_gb + MIN_FREE_GB
        if free_gb < required_free:
            raise SystemExit(
                f"Stopped before generation: target needs about {remaining_gb:.2f} GB additional space "
                f"plus {MIN_FREE_GB} GB reserve; only {free_gb:.2f} GB is free."
            )
    else:
        if free_gb < MIN_FREE_GB + 2:
            raise SystemExit(f"Stopped: keep at least {MIN_FREE_GB} GB free plus 2 GB working headroom.")

    oms_module = importlib.import_module("generators.01_generate_oms")
    payment_module = importlib.import_module("generators.02_generate_payment")
    warehouse_module = importlib.import_module("generators.03_generate_warehouse")
    logistics_module = importlib.import_module("generators.04_generate_logistics")
    remaining_tables_module = importlib.import_module("generators.05_generate_remaining_tables")

    run_id = uuid.uuid4()
    requested_orders = args.incremental_orders if args.mode == "incremental" else None
    conn = connect("ecommerce_oms_db")
    cur = conn.cursor()
    cur.execute(
        "INSERT dbo.generator_runs(run_id,run_mode,status,requested_target_gb,new_orders_requested,first_order_id) VALUES(?,?,?,?,?,?)",
        str(run_id), args.mode, "RUNNING", args.target_gb if args.mode == "initial" else None,
        requested_orders, previous_order_id + 1,
    )
    conn.commit()
    conn.close()

    last_order_id = previous_order_id
    total_new_orders = 0
    batch_no = 0
    observed_gb_per_order = None

    try:
        if args.mode == "incremental":
            batches = [args.incremental_orders]
        else:
            batches = None  # determine each next batch from measured SQL Server growth

        while True:
            current_gb = allocated_size_gb()
            if args.mode == "initial" and current_gb >= args.target_gb:
                break

            if args.mode == "incremental":
                if not batches:
                    break
                batch_count = batches.pop(0)
            elif batch_no == 0:
                batch_count = args.batch_orders
            else:
                remaining_gb = max(0.0, args.target_gb - current_gb)
                if observed_gb_per_order is None or observed_gb_per_order <= 0:
                    batch_count = args.batch_orders
                else:
                    # Aim for about 80% of the remaining space to reduce target overshoot.
                    estimated = int((remaining_gb * 0.80) / observed_gb_per_order)
                    batch_count = max(1, min(args.max_batch_orders, estimated))

            free_gb = shutil.disk_usage(ROOT).free / (1024 ** 3)
            if free_gb <= MIN_FREE_GB:
                raise RuntimeError(f"Safety reserve reached: {free_gb:.2f} GB free; stopping before next batch.")

            batch_no += 1
            batch_start_gb = current_gb
            batch_start_order = last_order_id
            print(
                f"\nBatch {batch_no}: generating {batch_count:,} orders "
                f"(current size {current_gb:.2f} GB; target {args.target_gb:.2f} GB)"
            )

            cfg.RUN_ORDER_ID_START = last_order_id
            cfg.OMS_ORDER_COUNT = batch_count
            oms_module.run(target_gb=0)

            conn = connect("ecommerce_oms_db")
            cur = conn.cursor()
            cur.execute("SELECT ISNULL(MAX(order_id),0) FROM dbo.orders")
            last_order_id = int(cur.fetchone()[0])
            conn.close()
            if last_order_id <= batch_start_order:
                raise RuntimeError("OMS did not create new orders; dependent generators were not run.")

            # These modules select only OMS orders greater than RUN_ORDER_ID_START.
            print("Running Payment generator")
            payment_module.run(target_gb=0)
            print("Running Warehouse generator")
            warehouse_module.run(target_gb=0)
            print("Running Logistics generator")
            logistics_module.run(target_gb=0)
            print("Running remaining business-table generators")
            remaining_tables_module.run()

            total_new_orders += last_order_id - batch_start_order
            after_batch_gb = allocated_size_gb()
            growth_gb = max(0.0, after_batch_gb - batch_start_gb)
            orders_this_batch = last_order_id - batch_start_order
            if growth_gb > 0 and orders_this_batch > 0:
                observed_gb_per_order = growth_gb / orders_this_batch

            free_gb = shutil.disk_usage(ROOT).free / (1024 ** 3)
            print(
                f"Batch {batch_no} complete: orders {batch_start_order + 1:,}–{last_order_id:,}; "
                f"allocated size {after_batch_gb:.2f} GB; batch growth {growth_gb:.2f} GB; "
                f"free disk {free_gb:.2f} GB"
            )

            if args.mode == "initial" and after_batch_gb >= args.target_gb:
                break
            if free_gb <= MIN_FREE_GB:
                raise RuntimeError(f"Safety reserve reached after batch: {free_gb:.2f} GB free.")

        after = table_counts()
        write_audit(run_id, before, after)
        set_run_status(run_id, "COMPLETED", last_order_id)
        final_gb = allocated_size_gb()
        print(f"\nRun completed. New orders generated: {total_new_orders:,}")
        print(f"New order_id range: {previous_order_id + 1} to {last_order_id}")
        print(f"Final allocated size across four databases: {final_gb:.2f} GB")
        if args.mode == "initial" and final_gb < args.target_gb:
            print("Target was not reached; inspect the stop condition and available disk space before resuming.")
        print("Per-table inserted row counts are recorded in ecommerce_oms_db.dbo.generator_table_audit.")
        report()
    except Exception as exc:
        set_run_status(run_id, "FAILED", last_order_id, str(exc))
        raise


if __name__ == "__main__":
    main()
