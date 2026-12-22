"""Populate the business tables not covered by the original four generators.
All inserts use the project's Parquet -> SQL Server loader and existing schemas.
"""
import random
from datetime import date, timedelta
from generators.common import *


def _rows(db, sql, *params):
    c = connect(db); q = c.cursor(); q.execute(sql, *params)
    data = q.fetchall(); c.close(); return data


def _low_watermark(db, table, current_start):
    # Backfill the table once if it is empty; otherwise process only the current batch.
    return 0 if existing_count(db, table) == 0 else int(current_start)


def run():
    start_id = int(cfg.RUN_ORDER_ID_START)
    end_id = max_id("ecommerce_oms_db", "orders", "order_id")
    if end_id <= start_id:
        return

    # PAYMENT: refunds from real return requests and payment records.
    pdb = "ecommerce_payment_db"
    refund_start = _low_watermark(pdb, "refunds", start_id)
    returns = _rows("ecommerce_oms_db", """
      SELECT r.request_id,r.order_id,ISNULL(o.total_amount,0),r.reason,r.requested_at,
             p.payment_id
      FROM ecommerce_oms_db.dbo.replacement_return_requests r
      JOIN ecommerce_oms_db.dbo.orders o ON o.order_id=r.order_id
      LEFT JOIN ecommerce_payment_db.dbo.payment_transactions p ON p.order_id=o.order_id
      WHERE r.order_id>? AND r.order_id<=? ORDER BY r.request_id
    """, refund_start, end_id)
    refund0 = max_id(pdb, "refunds", "refund_id") + 1
    insert_parquet(pdb, "refunds",
      ["refund_id","payment_id","order_id","refund_amount","refund_reason","refund_status","initiated_at"],
      ((refund0+i, r[5], r[1], round(float(r[2]) * random.uniform(.5,1),2), str(r[3])[:150],
        random.choice(["INITIATED","APPROVED","PROCESSED","REJECTED"]), r[4]) for i,r in enumerate(returns)), "refunds")

    # One statement header per fund account per generation batch; statement lines
    # reconcile to payment/fund-ledger events for this batch.
    f_accounts = _rows(pdb, "SELECT fund_account_id FROM dbo.fund_accounts ORDER BY fund_account_id")
    bank_start = _low_watermark(pdb, "bank_statement_lines", start_id)
    statement0 = max_id(pdb, "bank_statement_headers", "statement_id") + 1
    headers = [(statement0+i, a[0], f"BANK_STMT_{end_id}_{a[0]}.csv", cfg.START_DATE, cfg.END_DATE, date_time())
               for i,a in enumerate(f_accounts)]
    if headers:
        insert_parquet(pdb,"bank_statement_headers",["statement_id","fund_account_id","source_file_name","statement_from","statement_to","received_at"],headers,"bank_headers")
    lines0 = max_id(pdb,"bank_statement_lines","statement_line_id") + 1
    ledger = _rows(pdb,"""SELECT fund_transaction_id,reference_number,transaction_amount,credit_debit,transaction_date
                           FROM dbo.fund_account_transactions WHERE order_id>? AND order_id<=? ORDER BY fund_transaction_id""",bank_start,end_id)
    stmt_by_account = {a[0]: statement0+i for i,a in enumerate(f_accounts)}
    lines = ((lines0+i, stmt_by_account.get(1,statement0), str(x[1])[:100], str(x[1])[:100],
              float(x[2]) if x[3]=='C' else 0.0, float(x[2]) if x[3]=='D' else 0.0, x[4],
              "Synthetic bank statement line") for i,x in enumerate(ledger))
    insert_parquet(pdb,"bank_statement_lines",["statement_line_id","statement_id","bank_reference_number","transaction_reference","credit_amount","debit_amount","transaction_date","description"],lines,"bank_lines")

    # Seller settlement batches and lines: grouped from actual order items by seller.
    settlement_start = _low_watermark(pdb, "seller_settlement_lines", start_id)
    items = _rows("ecommerce_oms_db", """SELECT oi.order_item_id,oi.order_id,oi.seller_id,o.marketplace_id,
                 oi.line_total,oi.seller_cost_total,oi.created_at
                 FROM ecommerce_oms_db.dbo.order_items oi
                 JOIN ecommerce_oms_db.dbo.orders o ON o.order_id=oi.order_id
                 WHERE oi.order_id>? AND oi.order_id<=? ORDER BY oi.order_item_id""", settlement_start,end_id)
    grouped = {}
    for x in items: grouped.setdefault((int(x[2]),int(x[3])),[]).append(x)
    batch0=max_id(pdb,"seller_settlement_batches","settlement_id")+1
    line0=max_id(pdb,"seller_settlement_lines","settlement_line_id")+1
    payout0=max_id(pdb,"seller_payout_transactions","payout_id")+1
    batch_rows=[]; line_rows=[]; payout_rows=[]
    for j,((seller,market),group) in enumerate(sorted(grouped.items())):
        gross=sum(float(x[4]) for x in group); cost=sum(float(x[5]) for x in group)
        commission=round(gross*.10,2); fees=round(gross*.02,2); tax=round(gross*.01,2)
        refund_adj=0.0; net=round(gross-commission-fees-tax-refund_adj,2)
        sid=batch0+j
        batch_rows.append((sid,seller,market,cfg.START_DATE,cfg.END_DATE,gross,commission,fees,tax,refund_adj,net,
                           random.choice(["CREATED","APPROVED","READY_FOR_PAYOUT"]),date_time()))
        for x in group:
            g=float(x[4]); comm=round(g*.10,2); fee=round(g*.02,2); t=round(g*.01,2)
            line_rows.append((line0+len(line_rows),sid,seller,market,x[1],x[0],g,comm,fee,t,0.0,round(g-comm-fee-t,2),
                              random.choice(["PENDING","RECONCILED","ADJUSTED"]),x[6]))
        payout_rows.append((payout0+j,sid,seller,f"PAY{sid:014d}",net,random.choice(["PENDING","PROCESSED","FAILED"]),date_time()))
    insert_parquet(pdb,"seller_settlement_batches",["settlement_id","seller_id","marketplace_id","settlement_period_start","settlement_period_end","gross_amount","commission_amount","fee_amount","tax_deduction_amount","refund_adjustment","net_payable","settlement_status","created_at"],batch_rows,"settlement_batches")
    insert_parquet(pdb,"seller_settlement_lines",["settlement_line_id","settlement_id","seller_id","marketplace_id","order_id","order_item_id","gross_sales_amount","commission_amount","other_fees","tax_deductions","refund_adjustment","expected_payable","line_status","created_at"],line_rows,"settlement_lines")
    insert_parquet(pdb,"seller_payout_transactions",["payout_id","settlement_id","seller_id","payout_reference","payout_amount","payout_status","payout_date"],payout_rows,"seller_payouts")

    # WAREHOUSE: seed inventory once, then movement and pick/pack events per order item.
    wdb="ecommerce_warehouse_db"
    if existing_count(wdb,"inventory")==0:
        products=_rows("ecommerce_oms_db","SELECT product_id FROM dbo.products ORDER BY product_id")
        warehouses=_rows(wdb,"SELECT warehouse_id FROM dbo.warehouses ORDER BY warehouse_id")
        inv0=1
        def inventory_rows():
            nonlocal inv0
            for wh in warehouses:
                for p in products:
                    qty=random.randint(50,500); damaged=random.randint(0,5)
                    yield (inv0,wh[0],p[0],qty,0,damaged,date_time()); inv0+=1
        insert_parquet(wdb,"inventory",["inventory_id","warehouse_id","product_id","available_quantity","reserved_quantity","damaged_quantity","last_updated"],inventory_rows(),"inventory")
    movement_start = _low_watermark(wdb, "inventory_movements", start_id)
    pick_start = _low_watermark(wdb, "picking_packing", start_id)
    wh_orders=_rows(wdb,"""SELECT warehouse_order_id,order_id,warehouse_id FROM dbo.warehouse_orders
                             WHERE order_id>? AND order_id<=? ORDER BY order_id""",min(movement_start,pick_start),end_id)
    item_rows=_rows("ecommerce_oms_db","""SELECT order_item_id,order_id,product_id,quantity FROM dbo.order_items
                                WHERE order_id>? AND order_id<=? ORDER BY order_item_id""",min(movement_start,pick_start),end_id)
    wh_by_order={int(x[1]):x for x in wh_orders}
    movement0=max_id(wdb,"inventory_movements","movement_id")+1
    movement_rows=[]
    for i,x in enumerate(item_rows):
        wo=wh_by_order.get(int(x[1]));
        if wo:
            movement_rows.append((movement0+len(movement_rows),wo[2],x[2],x[1],"RESERVED",int(x[3]),f"ORD{x[1]}",date_time(),"Synthetic order reservation movement"))
    insert_parquet(wdb,"inventory_movements",["movement_id","warehouse_id","product_id","order_id","movement_type","quantity","reference_number","movement_timestamp","event_payload"],movement_rows,"inventory_movements")
    pick0=max_id(wdb,"picking_packing","operation_id")+1
    pick_rows=[]
    for i,x in enumerate(item_rows):
        if int(x[1]) in wh_by_order:
            wo=wh_by_order[int(x[1])]
            picked=int(x[3]); packed=picked if random.random()<.96 else max(0,picked-1)
            pick_rows.append((pick0+len(pick_rows),wo[0],x[0],x[2],picked,packed,random.randint(1,5000),
                              "PACKED" if packed==picked else "SHORT_PICK",date_time(),"Synthetic pick-pack operation"))
    insert_parquet(wdb,"picking_packing",["operation_id","warehouse_order_id","order_item_id","product_id","picked_quantity","packed_quantity","picker_id","packing_status","operation_timestamp","operation_payload"],pick_rows,"picking_packing")

    # LOGISTICS: service coverage reference data and reverse-logistics records
    ldb="ecommerce_logistics_db"
    if existing_count(ldb,"partner_service_areas")==0:
        partners=_rows(ldb,"SELECT partner_id FROM dbo.logistics_partners ORDER BY partner_id")
        cities=[("Bengaluru","Karnataka"),("Mumbai","Maharashtra"),("Delhi","Delhi"),("Hyderabad","Telangana"),("Chennai","Tamil Nadu"),("Pune","Maharashtra"),("Kolkata","West Bengal"),("Jaipur","Rajasthan"),("Ahmedabad","Gujarat"),("Kochi","Kerala")]
        area0=1
        areas=[]
        for p in partners:
            for city,state in cities:
                areas.append((area0,p[0],city,state,f"{random.randint(100000,999999)}")); area0+=1
        insert_parquet(ldb,"partner_service_areas",["service_area_id","partner_id","city","state","postal_code"],areas,"partner_service_areas")
    reverse_start = _low_watermark(ldb, "reverse_logistics", start_id)
    revs=_rows("ecommerce_oms_db","""SELECT r.request_id,r.order_id,r.request_type,r.requested_at,s.shipment_id
                        FROM ecommerce_oms_db.dbo.replacement_return_requests r
                        LEFT JOIN ecommerce_warehouse_db.dbo.shipments s ON s.order_id=r.order_id
                        WHERE r.order_id>? AND r.order_id<=? ORDER BY r.request_id""",reverse_start,end_id)
    rev0=max_id(ldb,"reverse_logistics","reverse_id")+1
    partners=_rows(ldb,"SELECT partner_id FROM dbo.logistics_partners ORDER BY partner_id")
    partner_ids=[x[0] for x in partners] or [1]
    insert_parquet(ldb,"reverse_logistics",["reverse_id","order_id","shipment_id","partner_id","return_type","pickup_status","pickup_date","received_date"],
      ((rev0+i,x[1],x[4],random.choice(partner_ids),str(x[2])[:30],random.choice(["PICKUP_CREATED","PICKED_UP","FAILED","RECEIVED"]),x[3],date_time()) for i,x in enumerate(revs)),"reverse_logistics")
