"""Generate payment, gateway clearing, bank-ledger and COD-side records."""
import random
from datetime import timedelta
from generators.common import *


def _fetch(db, sql, *params):
    conn = connect(db)
    cur = conn.cursor()
    cur.execute(sql, *params)
    rows = cur.fetchall()
    conn.close()
    return rows


def run(target_gb=22):
    db = "ecommerce_payment_db"
    orders = _fetch("ecommerce_oms_db", """
        SELECT order_id, customer_id, total_amount, payment_mode, payment_status,
               order_date, order_status
        FROM dbo.orders
        WHERE order_id > ? ORDER BY order_id
    """, cfg.RUN_ORDER_ID_START)
    if not orders:
        raise RuntimeError("Run OMS generator first.")

    if existing_count(db, "fund_accounts") == 0:
        insert_parquet(db, "fund_accounts",
            ["fund_account_id","account_name","account_type","bank_name","account_mask"],
            [(1,"Marketplace Nodal Account","NODAL","HDFC Bank","XXXX1234"),
             (2,"Marketplace Current Account","CURRENT","ICICI Bank","XXXX5678")],
            "fund_accounts")
    if existing_count(db, "payment_methods") == 0:
        insert_parquet(db, "payment_methods",
            ["payment_method_id","method_type","provider","is_active"],
            [(1,"UPI","UPI",1),(2,"CARD","VISA",1),(3,"NETBANKING","BANK",1),
             (4,"WALLET","WALLET",1),(5,"COD","CASH",1)], "payment_methods")
    if existing_count(db, "commission_rules") == 0:
        rules = []
        rid = 1
        rates = [.06, .08, .10, .12, .15]
        for marketplace_id in range(1, 6):
            for category_id in range(1, 11):
                rules.append((rid, marketplace_id, category_id, rates[(category_id-1) % len(rates)],
                              "2026-01-01", None))
                rid += 1
        insert_parquet(db, "commission_rules",
            ["rule_id","marketplace_id","category_id","commission_rate","effective_from","effective_to"],
            rules, "commission_rules")

    prepaid = [o for o in orders if o[3] == "PREPAID"]
    p0 = max_id(db, "payment_transactions", "payment_id") + 1
    attempt0 = max_id(db, "payment_attempts", "attempt_id") + 1
    rcn0 = max_id(db, "rcn_records", "rcn_id") + 1
    fund0 = max_id(db, "fund_account_transactions", "fund_transaction_id") + 1
    payment_rows, attempt_rows, rcn_rows, fund_rows = [], [], [], []
    next_duplicate_payment_id = p0 + len(prepaid)

    for idx, order in enumerate(prepaid):
        order_id, customer_id, amount, _, final_payment_status, order_date, order_status = order
        payment_id = p0 + idx
        gateway = random.choice(["PayU", "Razorpay", "Cashfree"])
        gateway_status = {"PAID": "SUCCESS", "FAILED": "FAILED", "PENDING": "PENDING"}.get(
            str(final_payment_status), "PENDING"
        )
        # Controlled gateway/OMS callback mismatch for reconciliation testing.
        quality_flag = None
        if random.random() < cfg.SCENARIO_RATES["payment_status_mismatch"]:
            gateway_status = "SUCCESS" if gateway_status != "SUCCESS" else "FAILED"
            quality_flag = "OMS_GATEWAY_STATUS_MISMATCH"
        transaction_amount = float(amount)
        if random.random() < DIRTY_RATES.get("payment_order_mismatch", .01):
            transaction_amount = round(transaction_amount * random.choice([.97, 1.03]), 2)
            quality_flag = "AMOUNT_MISMATCH"
        utr = (f"UTR{payment_id:014d}" if gateway_status == "SUCCESS" else None)
        if gateway_status == "SUCCESS" and random.random() < cfg.SCENARIO_RATES["successful_payment_missing_utr"]:
            utr = None
            quality_flag = "MISSING_UTR"
        payment_rows.append((
            payment_id, order_id, customer_id, gateway, f"GW{payment_id:014d}", utr,
            transaction_amount, gateway_status, "PREPAID", order_date, quality_flag
        ))

        # Attempt history includes failed retries and ends at the transaction outcome.
        attempts = random.randint(1, 3)
        for attempt_no in range(1, attempts + 1):
            if gateway_status == "SUCCESS":
                attempt_status = "SUCCESS" if attempt_no == attempts else "FAILED"
            else:
                attempt_status = gateway_status if attempt_no == attempts else "FAILED"
            attempt_rows.append((
                attempt0 + len(attempt_rows), payment_id, order_id, attempt_no,
                gateway, transaction_amount, attempt_status,
                order_date + timedelta(minutes=attempt_no * 3)
            ))

        if gateway_status == "SUCCESS":
            rcn_rows.append((
                rcn0 + len(rcn_rows), f"RCN{payment_id:014d}", order_id, payment_id,
                "PAYMENT_GATEWAY", float(amount), transaction_amount, "CREATED", order_date
            ))
            fund_rows.append((
                fund0 + len(fund_rows), random.choice([1, 2]), order_id,
                "CUSTOMER_RECEIPT", transaction_amount, "C", order_date,
                f"FUND{payment_id:014d}"
            ))

            # Duplicate successful charge: a second gateway transaction for one order.
            if random.random() < cfg.SCENARIO_RATES["duplicate_payment"]:
                duplicate_id = next_duplicate_payment_id
                next_duplicate_payment_id += 1
                duplicate_gateway = gateway
                duplicate_amount = transaction_amount
                payment_rows.append((
                    duplicate_id, order_id, customer_id, duplicate_gateway,
                    f"GW{duplicate_id:014d}", f"UTR{duplicate_id:014d}",
                    duplicate_amount, "SUCCESS", "PREPAID", order_date,
                    "POSSIBLE_DUPLICATE_CHARGE"
                ))
                attempt_rows.append((
                    attempt0 + len(attempt_rows), duplicate_id, order_id, attempts + 1,
                    duplicate_gateway, duplicate_amount, "SUCCESS",
                    order_date + timedelta(minutes=(attempts + 1) * 3)
                ))
                rcn_rows.append((
                    rcn0 + len(rcn_rows), f"RCN{duplicate_id:014d}", order_id, duplicate_id,
                    "PAYMENT_GATEWAY", float(amount), duplicate_amount, "CREATED", order_date
                ))
                fund_rows.append((
                    fund0 + len(fund_rows), random.choice([1, 2]), order_id,
                    "CUSTOMER_RECEIPT", duplicate_amount, "C", order_date,
                    f"FUND{duplicate_id:014d}"
                ))

    insert_parquet(db, "payment_transactions",
        ["payment_id","order_id","customer_id","gateway_name","gateway_transaction_id","utr_no",
         "transaction_amount","transaction_status","payment_mode","transaction_date","data_quality_flag"],
        payment_rows, "payments")
    insert_parquet(db, "payment_attempts",
        ["attempt_id","payment_id","order_id","attempt_number","gateway_name","attempt_amount",
         "attempt_status","attempted_at"], attempt_rows, "payment_attempts")
    insert_parquet(db, "rcn_records",
        ["rcn_id","rcn_reference_number","order_id","payment_id","rcn_source","expected_amount",
         "rcn_amount","rcn_status","created_at"], rcn_rows, "rcn")
    insert_parquet(db, "fund_account_transactions",
        ["fund_transaction_id","fund_account_id","order_id","transaction_type","transaction_amount",
         "credit_debit","transaction_date","reference_number"], fund_rows, "fund_ledger")

    # COD-side rows are initially linked by order_id; shipment_id and final collection
    # values are reconciled with the logistics collection records in generator 05.
    cod_orders = [o for o in orders if o[3] == "COD"]
    c0 = max_id(db, "cod_collection_records", "cod_id") + 1
    insert_parquet(db, "cod_collection_records",
        ["cod_id","order_id","shipment_id","expected_amount","collected_amount","collection_status","collected_at"],
        ((c0+i, o[0], None, float(o[2]), 0.0,
          "NOT_REQUIRED" if o[6] == "CANCELLED" else "AWAITING_LOGISTICS", None)
         for i, o in enumerate(cod_orders)), "cod_payment")

    print(f"Payment generated {len(payment_rows):,} prepaid transactions, "
          f"{len(attempt_rows):,} attempts, {len(fund_rows):,} fund-ledger receipts "
          f"and {len(cod_orders):,} COD expectations.")
