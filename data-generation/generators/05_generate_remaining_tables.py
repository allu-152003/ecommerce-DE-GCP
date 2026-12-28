"""Populate the remaining existing tables using the generated business events.

No new operational tables are created. All records are derived from the current
OMS/payment/warehouse/logistics batch so the four databases remain joinable.
"""
import random
from collections import defaultdict
from datetime import timedelta
from generators.common import *


def _rows(db, sql, *params):
    conn = connect(db)
    cur = conn.cursor()
    cur.execute(sql, *params)
    rows = cur.fetchall()
    conn.close()
    return rows


def _execute(db, sql, *params):
    conn = connect(db)
    cur = conn.cursor()
    cur.execute(sql, *params)
    conn.commit()
    conn.close()


def run():
    start_id = int(cfg.RUN_ORDER_ID_START)
    end_id = max_id("ecommerce_oms_db", "orders", "order_id")
    if end_id <= start_id:
        return

    pdb = "ecommerce_payment_db"
    wdb = "ecommerce_warehouse_db"
    ldb = "ecommerce_logistics_db"

    # ------------------------------------------------------------------
    # 1. Refunds: only create a refund against an actual return request.
    #    Amount is bounded by the selected order item's line value.
    # ------------------------------------------------------------------
    returns = _rows("ecommerce_oms_db", """
        SELECT r.request_id,r.order_id,r.order_item_id,r.reason,r.request_status,
               r.requested_at,oi.line_total,o.payment_mode
        FROM ecommerce_oms_db.dbo.replacement_return_requests r
        JOIN ecommerce_oms_db.dbo.order_items oi ON oi.order_item_id=r.order_item_id
        JOIN ecommerce_oms_db.dbo.orders o ON o.order_id=r.order_id
        WHERE r.order_id>? AND r.order_id<=?
          AND r.request_type='RETURN'
          AND r.request_status IN ('APPROVED','REQUESTED')
        ORDER BY r.request_id
    """, start_id, end_id)
    payment_by_order = {
        int(r[0]): int(r[1]) for r in _rows(pdb, """
            SELECT order_id, payment_id FROM dbo.payment_transactions
            WHERE order_id>? AND order_id<=? AND transaction_status='SUCCESS'
        """, start_id, end_id)
    }
    refund0 = max_id(pdb, "refunds", "refund_id") + 1
    refund_rows = []
    for r in returns:
        _, order_id, _, reason, req_status, requested_at, line_total, _ = r
        if req_status == "REQUESTED" and random.random() > .35:
            continue
        amount = round(float(line_total) * random.choice([.5, .75, 1.0]), 2)
        if req_status == "REQUESTED":
            refund_status = "INITIATED"
        else:
            refund_status = random.choices(
                ["APPROVED","PROCESSED","REJECTED"], [.25,.65,.10], k=1
            )[0]
        refund_rows.append((
            refund0 + len(refund_rows), payment_by_order.get(int(order_id)),
            order_id, amount, str(reason)[:150], refund_status,
            requested_at + timedelta(hours=random.randint(1, 48))
        ))
        # A small number of exact duplicate refund requests are included as a
        # deliberate duplicate-processing exception. Use partial refunds so the
        # duplicate does not automatically exceed the order value.
        if amount <= float(line_total) * .5 and random.random() < cfg.SCENARIO_RATES["duplicate_refund"]:
            refund_rows.append((
                refund0 + len(refund_rows), payment_by_order.get(int(order_id)),
                order_id, amount, f"DUPLICATE_{str(reason)[:135]}",
                refund_status, requested_at + timedelta(hours=random.randint(1, 48))
            ))

    # Cancellation after a successful prepaid charge may also create a refund,
    # even though there is no return-request row in the OMS schema.
    cancelled_paid = _rows("ecommerce_oms_db", """
        SELECT o.order_id,o.total_amount,o.order_date
        FROM ecommerce_oms_db.dbo.orders o
        WHERE o.order_id>? AND o.order_id<=?
          AND o.order_status IN ('CANCELLED','RTO') AND o.payment_mode='PREPAID'
          AND EXISTS (SELECT 1 FROM ecommerce_payment_db.dbo.payment_transactions p
                      WHERE p.order_id=o.order_id AND p.transaction_status='SUCCESS')
    """, start_id, end_id)
    for order_id, amount, order_date in cancelled_paid:
        if random.random() < .35:
            refund_rows.append((
                refund0 + len(refund_rows), payment_by_order.get(int(order_id)),
                order_id, round(float(amount),2), "ORDER_CANCELLED_AFTER_PAYMENT",
                random.choice(["INITIATED","APPROVED","PROCESSED"]),
                order_date + timedelta(hours=random.randint(1,24))
            ))
    insert_parquet(pdb, "refunds",
        ["refund_id","payment_id","order_id","refund_amount","refund_reason","refund_status","initiated_at"],
        refund_rows, "refunds")

    # Processed customer refunds are cash outflows in the marketplace fund ledger.
    processed_refunds = _rows(pdb, """
        SELECT refund_id,order_id,refund_amount,initiated_at
        FROM dbo.refunds
        WHERE order_id>? AND order_id<=? AND refund_status='PROCESSED'
        ORDER BY refund_id
    """, start_id, end_id)
    if processed_refunds:
        refund_fund0 = max_id(pdb,"fund_account_transactions","fund_transaction_id") + 1
        insert_parquet(pdb,"fund_account_transactions",
            ["fund_transaction_id","fund_account_id","order_id","transaction_type",
             "transaction_amount","credit_debit","transaction_date","reference_number"],
            ((refund_fund0+i,1,x[1],"CUSTOMER_REFUND",float(x[2]),"D",
              x[3],f"REFUND{x[0]:014d}") for i,x in enumerate(processed_refunds)),
            "refund_fund_ledger")
        refund_rcn0 = max_id(pdb,"rcn_records","rcn_id") + 1
        insert_parquet(pdb,"rcn_records",
            ["rcn_id","rcn_reference_number","order_id","payment_id","rcn_source",
             "expected_amount","rcn_amount","rcn_status","created_at"],
            ((refund_rcn0+i,f"REFUNDRCN{x[0]:014d}",x[1],None,"CUSTOMER_REFUND",
              float(x[2]),float(x[2]),"CREATED",x[3]) for i,x in enumerate(processed_refunds)),
            "refund_rcn")

    # ------------------------------------------------------------------
    # 2. Bank statement: mirror actual fund-ledger entries, then inject
    #    controlled missing/mismatched/duplicate/unidentified lines.
    # ------------------------------------------------------------------
    # COD remittances that actually reached the marketplace bank account become
    # fund-ledger credits, so the bank statement reconciles both prepaid receipts
    # and COD remittance deposits.
    cod_remittances = _rows(ldb, """
        SELECT r.remittance_id,c.order_id,c.collected_amount,r.remitted_amount,
               r.remittance_date,r.bank_reference,r.remittance_status
        FROM dbo.cod_remittances r
        JOIN dbo.cod_collections c ON c.collection_id=r.collection_id
        WHERE c.order_id>? AND c.order_id<=?
          AND r.remittance_status IN ('REMITTED','SHORT')
          AND r.remitted_amount>0
        ORDER BY r.remittance_id
    """, start_id, end_id)
    if cod_remittances:
        fund_cod0 = max_id(pdb,"fund_account_transactions","fund_transaction_id") + 1
        insert_parquet(pdb,"fund_account_transactions",
            ["fund_transaction_id","fund_account_id","order_id","transaction_type",
             "transaction_amount","credit_debit","transaction_date","reference_number"],
            ((fund_cod0+i,1,x[1],"COD_REMITTANCE",float(x[3]),"C",
              x[4] or date_time(),str(x[5])[:100]) for i,x in enumerate(cod_remittances)),
            "cod_fund_ledger")
        rcn_cod0 = max_id(pdb,"rcn_records","rcn_id") + 1
        insert_parquet(pdb,"rcn_records",
            ["rcn_id","rcn_reference_number","order_id","payment_id","rcn_source",
             "expected_amount","rcn_amount","rcn_status","created_at"],
            ((rcn_cod0+i,f"CODRCN{x[0]:014d}",x[1],None,"COD_REMITTANCE",
              float(x[2]),float(x[3]),
              "MATCHED" if abs(float(x[2])-float(x[3])) < .01 else "SHORT",
              x[4] or date_time()) for i,x in enumerate(cod_remittances)),
            "cod_rcn")

    accounts = _rows(pdb, "SELECT fund_account_id FROM dbo.fund_accounts ORDER BY fund_account_id")
    headers = []
    header0 = max_id(pdb, "bank_statement_headers", "statement_id") + 1
    header_by_account = {}
    for idx, account in enumerate(accounts):
        account_id = int(account[0])
        statement_id = header0 + idx
        header_by_account[account_id] = statement_id
        headers.append((statement_id,account_id,f"BANK_STMT_{end_id}_{account_id}.csv",
                        cfg.START_DATE,cfg.END_DATE,date_time()))
    insert_parquet(pdb, "bank_statement_headers",
        ["statement_id","fund_account_id","source_file_name","statement_from","statement_to","received_at"],
        headers, "bank_headers")

    ledger = _rows(pdb, """
        SELECT fund_transaction_id,fund_account_id,order_id,transaction_amount,
               credit_debit,transaction_date,reference_number
        FROM dbo.fund_account_transactions
        WHERE order_id>? AND order_id<=? ORDER BY fund_transaction_id
    """, start_id, end_id)
    line0 = max_id(pdb, "bank_statement_lines", "statement_line_id") + 1
    bank_lines = []
    for entry in ledger:
        _, account_id, order_id, amount, direction, txn_date, reference = entry
        if random.random() < cfg.SCENARIO_RATES["bank_missing_line"]:  # Missing statement line.
            continue
        credit = float(amount) if direction == "C" else 0.0
        debit = float(amount) if direction == "D" else 0.0
        if random.random() < cfg.SCENARIO_RATES["bank_amount_mismatch"]:  # Statement amount mismatch.
            if direction == "C":
                credit = round(credit * .99, 2)
            else:
                debit = round(debit * .99, 2)
        bank_lines.append((
            line0 + len(bank_lines), header_by_account[int(account_id)],
            str(reference)[:100], str(reference)[:100], credit, debit,
            txn_date, f"Bank entry for order {order_id}"
        ))
        if random.random() < cfg.SCENARIO_RATES["bank_duplicate_line"]:  # Duplicate bank line.
            bank_lines.append((
                line0 + len(bank_lines), header_by_account[int(account_id)],
                str(reference)[:100], str(reference)[:100], credit, debit,
                txn_date, f"Duplicate bank entry for order {order_id}"
            ))
    if random.random() < cfg.SCENARIO_RATES["bank_unidentified_credit"] and accounts:
        account_id = int(accounts[0][0])
        bank_lines.append((
            line0 + len(bank_lines), header_by_account[account_id],
            f"UNIDENTIFIED{end_id}", f"UNIDENTIFIED{end_id}",
            round(random.uniform(500,5000),2), 0.0, date_time(),
            "Unidentified bank credit - reconciliation exception"
        ))
    insert_parquet(pdb, "bank_statement_lines",
        ["statement_line_id","statement_id","bank_reference_number","transaction_reference",
         "credit_amount","debit_amount","transaction_date","description"],
        bank_lines, "bank_lines")

    # ------------------------------------------------------------------
    # 3. Seller settlements: use category-specific commission rules and
    #    deduct processed/approved refunds before calculating net payable.
    # ------------------------------------------------------------------
    item_data = _rows("ecommerce_oms_db", """
        SELECT oi.order_item_id,oi.order_id,oi.seller_id,oi.product_id,oi.line_total,
               oi.seller_cost_total,oi.created_at,o.marketplace_id,o.order_status,
               p.category_id
        FROM ecommerce_oms_db.dbo.order_items oi
        JOIN ecommerce_oms_db.dbo.orders o ON o.order_id=oi.order_id
        JOIN ecommerce_oms_db.dbo.products p ON p.product_id=oi.product_id
        WHERE oi.order_id>? AND oi.order_id<=?
          AND o.order_status IN ('DELIVERED','RETURNED')
        ORDER BY oi.order_item_id
    """, start_id, end_id)
    rules = _rows(pdb, """
        SELECT marketplace_id,category_id,commission_rate
        FROM dbo.commission_rules
        WHERE effective_to IS NULL OR effective_to >= ?
    """, cfg.END_DATE)
    rate_map = {(int(m),int(c)): float(rate) for m,c,rate in rules}
    refunds_by_order = defaultdict(float)
    for order_id, amount in _rows(pdb, """
        SELECT order_id,SUM(refund_amount) FROM dbo.refunds
        WHERE order_id>? AND order_id<=? AND refund_status IN ('APPROVED','PROCESSED')
        GROUP BY order_id
    """, start_id, end_id):
        refunds_by_order[int(order_id)] = float(amount)

    groups = defaultdict(list)
    order_gross_all_sellers = defaultdict(float)
    for item in item_data:
        order_gross_all_sellers[int(item[1])] += float(item[4])
        groups[(int(item[2]),int(item[7]))].append(item)

    batch0 = max_id(pdb, "seller_settlement_batches", "settlement_id") + 1
    line0 = max_id(pdb, "seller_settlement_lines", "settlement_line_id") + 1
    payout0 = max_id(pdb, "seller_payout_transactions", "payout_id") + 1
    batch_rows, line_rows, payout_rows = [], [], []

    for group_key, group in sorted(groups.items()):
        seller_id, marketplace_id = group_key
        batch_id = batch0 + len(batch_rows)
        gross = sum(float(x[4]) for x in group)
        commission_total = 0.0
        fee_total = 0.0
        tax_total = 0.0
        refund_total = 0.0
        # Allocate each order's refund across all sellers' order items in proportion to line value.
        line_temp = []
        for x in group:
            item_id, order_id, seller, product_id, line_gross, cost, created_at, market, state, category = x
            rate = rate_map.get((int(market),int(category)), .10)
            commission = round(float(line_gross) * rate, 2)
            fee = round(float(line_gross) * .02, 2)
            tax = round(float(line_gross) * .01, 2)  # Illustrative configurable deduction.
            order_refund = refunds_by_order.get(int(order_id),0.0)
            denominator = order_gross_all_sellers[int(order_id)] or 1.0
            refund_adj = round(order_refund * float(line_gross) / denominator, 2)
            refund_total += refund_adj
            payable = round(float(line_gross) - commission - fee - tax - refund_adj, 2)
            line_temp.append((item_id,order_id,seller,market,line_gross,commission,fee,tax,
                              refund_adj,payable,created_at))
            commission_total += commission
            fee_total += fee
            tax_total += tax

        net = round(gross - commission_total - fee_total - tax_total - refund_total, 2)
        settlement_status = random.choices(
            ["CREATED","APPROVED","READY_FOR_PAYOUT"], [.10,.20,.70], k=1
        )[0]
        batch_rows.append((
            batch_id,seller_id,marketplace_id,cfg.START_DATE,cfg.END_DATE,gross,
            commission_total,fee_total,tax_total,refund_total,net,settlement_status,date_time()
        ))
        for row in line_temp:
            item_id,order_id,seller,market,g,comm,fee,tax,refund_adj,payable,created_at = row
            line_rows.append((
                line0 + len(line_rows),batch_id,seller,market,order_id,item_id,
                g,comm,fee,tax,refund_adj,payable,
                random.choice(["PENDING","RECONCILED","ADJUSTED"]),created_at
            ))
        payout_status = random.choices(
            ["PROCESSED","PENDING","FAILED","PARTIAL"], [.78,.12,.06,.04], k=1
        )[0]
        if payout_status == "PROCESSED":
            payout_amount = max(0.0, net)
        elif payout_status == "PARTIAL":
            payout_amount = round(max(0.0, net) * .5, 2)
        else:
            payout_amount = 0.0
        payout_rows.append((
            payout0 + len(payout_rows),batch_id,seller_id,f"PAY{batch_id:014d}",
            payout_amount,payout_status,date_time()
        ))

    insert_parquet(pdb, "seller_settlement_batches",
        ["settlement_id","seller_id","marketplace_id","settlement_period_start","settlement_period_end",
         "gross_amount","commission_amount","fee_amount","tax_deduction_amount","refund_adjustment",
         "net_payable","settlement_status","created_at"], batch_rows, "settlement_batches")
    insert_parquet(pdb, "seller_settlement_lines",
        ["settlement_line_id","settlement_id","seller_id","marketplace_id","order_id","order_item_id",
         "gross_sales_amount","commission_amount","other_fees","tax_deductions","refund_adjustment",
         "expected_payable","line_status","created_at"], line_rows, "settlement_lines")
    insert_parquet(pdb, "seller_payout_transactions",
        ["payout_id","settlement_id","seller_id","payout_reference","payout_amount","payout_status","payout_date"],
        payout_rows, "seller_payouts")

    # ------------------------------------------------------------------
    # 4. Inventory, reservation/dispatch movements and pick-pack events.
    # ------------------------------------------------------------------
    if existing_count(wdb, "inventory") == 0:
        products = _rows("ecommerce_oms_db","SELECT product_id FROM dbo.products ORDER BY product_id")
        warehouses = _rows(wdb,"SELECT warehouse_id FROM dbo.warehouses ORDER BY warehouse_id")
        inventory_rows = []
        inv_id = 1
        for warehouse in warehouses:
            for product in products:
                initial_qty = random.randint(5000,15000)
                damaged = random.randint(0,30)
                inventory_rows.append((inv_id,warehouse[0],product[0],initial_qty,0,damaged,date_time()))
                inv_id += 1
        insert_parquet(wdb,"inventory",
            ["inventory_id","warehouse_id","product_id","available_quantity","reserved_quantity","damaged_quantity","last_updated"],
            inventory_rows,"inventory")

    wh_orders = _rows(wdb, """
        SELECT warehouse_order_id,order_id,warehouse_id,fulfillment_status
        FROM dbo.warehouse_orders WHERE order_id>? AND order_id<=?
    """, start_id, end_id)
    wh_by_order = {int(x[1]):x for x in wh_orders}
    order_items = _rows("ecommerce_oms_db", """
        SELECT order_item_id,order_id,product_id,quantity,created_at
        FROM dbo.order_items WHERE order_id>? AND order_id<=?
        ORDER BY order_item_id
    """, start_id, end_id)
    movement0 = max_id(wdb,"inventory_movements","movement_id") + 1
    picking0 = max_id(wdb,"picking_packing","operation_id") + 1
    movement_rows, picking_rows = [], []
    for item in order_items:
        item_id, order_id, product_id, quantity, item_created_at = item
        movement_at = item_created_at + timedelta(hours=random.randint(1, 12))
        warehouse_order = wh_by_order.get(int(order_id))
        if not warehouse_order:
            continue
        wh_order_id, _, warehouse_id, fulfillment_status = warehouse_order
        # Reservation is recorded before dispatch. Confirmed-only orders remain reserved.
        movement_rows.append((
            movement0 + len(movement_rows),warehouse_id,product_id,order_id,
            "RESERVED",int(quantity),f"ORD{order_id}",movement_at,"Inventory reserved for order"
        ))
        if fulfillment_status in ("DISPATCHED","CLOSED"):
            movement_rows.append((
                movement0 + len(movement_rows),warehouse_id,product_id,order_id,
                "DISPATCHED",int(quantity),f"ORD{order_id}",movement_at + timedelta(hours=2),"Inventory dispatched"
            ))
        picked = int(quantity)
        packed = picked if random.random() >= cfg.SCENARIO_RATES["pick_pack_mismatch"] else max(0,picked-1)
        picking_rows.append((
            picking0 + len(picking_rows),wh_order_id,item_id,product_id,picked,packed,
            random.randint(1,5000),"PACKED" if packed == picked else "SHORT_PICK",
            movement_at + timedelta(hours=1),"Synthetic pick/pack record"
        ))
    insert_parquet(wdb,"inventory_movements",
        ["movement_id","warehouse_id","product_id","order_id","movement_type","quantity",
         "reference_number","movement_timestamp","event_payload"], movement_rows,"inventory_movements")
    insert_parquet(wdb,"picking_packing",
        ["operation_id","warehouse_order_id","order_item_id","product_id","picked_quantity",
         "packed_quantity","picker_id","packing_status","operation_timestamp","operation_payload"],
        picking_rows,"picking_packing")

    # Recompute current stock from opening inventory and movements.
    _execute(wdb, """
        ;WITH movement_totals AS (
            SELECT warehouse_id,product_id,
                   SUM(CASE WHEN movement_type='RESERVED' THEN quantity ELSE 0 END) AS reserved_qty,
                   SUM(CASE WHEN movement_type='DISPATCHED' THEN quantity ELSE 0 END) AS dispatched_qty
            FROM dbo.inventory_movements
            WHERE order_id>? AND order_id<=?
            GROUP BY warehouse_id,product_id
        )
        UPDATE i
           SET i.available_quantity = CASE WHEN i.available_quantity - ISNULL(m.dispatched_qty,0) < 0
                                           THEN 0 ELSE i.available_quantity - ISNULL(m.dispatched_qty,0) END,
               i.reserved_quantity = CASE WHEN i.reserved_quantity + ISNULL(m.reserved_qty,0) - ISNULL(m.dispatched_qty,0) < 0
                                          THEN 0 ELSE i.reserved_quantity + ISNULL(m.reserved_qty,0) - ISNULL(m.dispatched_qty,0) END,
               i.last_updated = SYSUTCDATETIME()
        FROM dbo.inventory i
        LEFT JOIN movement_totals m
          ON m.warehouse_id=i.warehouse_id AND m.product_id=i.product_id
    """, start_id, end_id)

    # ------------------------------------------------------------------
    # 5. Reverse logistics and COD reconciliation back to the payment DB.
    # ------------------------------------------------------------------
    if existing_count(ldb, "partner_service_areas") == 0:
        partners = _rows(ldb,"SELECT partner_id FROM dbo.logistics_partners ORDER BY partner_id")
        cities = [("Bengaluru","Karnataka"),("Mumbai","Maharashtra"),("Delhi","Delhi"),
                  ("Hyderabad","Telangana"),("Chennai","Tamil Nadu"),("Pune","Maharashtra"),
                  ("Kolkata","West Bengal"),("Jaipur","Rajasthan"),("Ahmedabad","Gujarat"),
                  ("Kochi","Kerala")]
        areas = []
        for partner in partners:
            for city,state in cities:
                areas.append((len(areas)+1,partner[0],city,state,f"{random.randint(100000,999999)}"))
        insert_parquet(ldb,"partner_service_areas",
            ["service_area_id","partner_id","city","state","postal_code"],areas,"partner_service_areas")

    reverse_requests = _rows("ecommerce_oms_db", """
        SELECT r.request_id,r.order_id,r.request_type,r.requested_at,s.shipment_id
        FROM ecommerce_oms_db.dbo.replacement_return_requests r
        LEFT JOIN ecommerce_warehouse_db.dbo.shipments s ON s.order_id=r.order_id
        WHERE r.order_id>? AND r.order_id<=?
        UNION ALL
        SELECT NULL,o.order_id,'RTO',o.order_date,s.shipment_id
        FROM ecommerce_oms_db.dbo.orders o
        JOIN ecommerce_warehouse_db.dbo.shipments s ON s.order_id=o.order_id
        WHERE o.order_id>? AND o.order_id<=? AND o.order_status='RTO'
        ORDER BY order_id
    """, start_id, end_id, start_id, end_id)
    partner_ids = [int(x[0]) for x in _rows(ldb,"SELECT partner_id FROM dbo.logistics_partners")]
    reverse0 = max_id(ldb,"reverse_logistics","reverse_id") + 1
    reverse_rows = []
    for request in reverse_requests:
        _, order_id, request_type, requested_at, shipment_id = request
        pickup_status = random.choices(
            ["PICKUP_CREATED","PICKED_UP","FAILED","RECEIVED"], [.15,.55,.10,.20], k=1
        )[0]
        pickup_date = requested_at + timedelta(days=random.randint(1,3)) if pickup_status != "PICKUP_CREATED" else None
        received_date = pickup_date + timedelta(days=random.randint(1,5)) if pickup_status == "RECEIVED" else None
        reverse_rows.append((
            reverse0 + len(reverse_rows),order_id,shipment_id,
            random.choice(partner_ids) if partner_ids else 1,str(request_type)[:30],
            pickup_status,pickup_date,received_date
        ))
    insert_parquet(ldb,"reverse_logistics",
        ["reverse_id","order_id","shipment_id","partner_id","return_type","pickup_status","pickup_date","received_date"],
        reverse_rows,"reverse_logistics")

    # Bring COD collection facts back to the payment-side reconciliation table.
    _execute(pdb, """
        UPDATE p
           SET p.shipment_id = ls.shipment_id,
               p.collected_amount = l.collected_amount,
               p.collection_status = l.collection_status,
               p.collected_at = l.collected_at
        FROM dbo.cod_collection_records p
        INNER JOIN ecommerce_logistics_db.dbo.cod_collections l
          ON l.order_id=p.order_id
        INNER JOIN ecommerce_logistics_db.dbo.logistics_shipments ls
          ON ls.logistics_shipment_id=l.logistics_shipment_id
        WHERE p.order_id>? AND p.order_id<=?
    """, start_id, end_id)
    _execute(pdb, """
        UPDATE p
           SET p.collection_status = CASE WHEN o.order_status='CANCELLED'
                                           THEN 'NOT_REQUIRED' ELSE 'NOT_SHIPPED' END
        FROM dbo.cod_collection_records p
        INNER JOIN ecommerce_oms_db.dbo.orders o ON o.order_id=p.order_id
        WHERE p.order_id>? AND p.order_id<=? AND p.shipment_id IS NULL
    """, start_id, end_id)

    print(f"Remaining tables generated: {len(refund_rows):,} refunds, "
          f"{len(bank_lines):,} bank statement lines, {len(batch_rows):,} seller settlements, "
          f"{len(movement_rows):,} stock movements, {len(picking_rows):,} pick/pack records "
          f"and {len(reverse_rows):,} reverse-logistics records.")
