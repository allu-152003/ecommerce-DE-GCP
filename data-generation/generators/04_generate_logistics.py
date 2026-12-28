"""Generate delivery, COD collection/remittance and freight invoice events."""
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


def run(target_gb=13):
    db = "ecommerce_logistics_db"
    shipments = _fetch("ecommerce_warehouse_db", """
        SELECT s.shipment_id,s.order_id,s.tracking_number,s.shipment_status,
               s.courier_partner,s.shipping_cost,s.dispatch_date,s.actual_delivery_date,
               o.payment_mode,o.total_amount
        FROM ecommerce_warehouse_db.dbo.shipments s
        JOIN ecommerce_oms_db.dbo.orders o ON o.order_id=s.order_id
        WHERE o.order_id > ? ORDER BY s.shipment_id
    """, cfg.RUN_ORDER_ID_START)
    if not shipments:
        print("No shipments to process; logistics generation skipped.")
        return

    if existing_count(db, "logistics_partners") == 0:
        names = ["Ekart","Delhivery","Ecom Express","Blue Dart","DTDC"]
        insert_parquet(db, "logistics_partners",
            ["partner_id","partner_name","partner_type","partner_status"],
            [(i+1,n,"COURIER","ACTIVE") for i,n in enumerate(names)], "logistics_partners")
    partners = _fetch(db, "SELECT partner_id,partner_name FROM dbo.logistics_partners ORDER BY partner_id")
    partner_by_name = {str(name).lower(): int(pid) for pid,name in partners}
    default_partner = int(partners[0][0])

    if existing_count(db, "partner_service_areas") == 0:
        cities = [("Bengaluru","Karnataka"),("Mumbai","Maharashtra"),("Delhi","Delhi"),
                  ("Hyderabad","Telangana"),("Chennai","Tamil Nadu"),("Pune","Maharashtra"),
                  ("Kolkata","West Bengal"),("Jaipur","Rajasthan"),("Ahmedabad","Gujarat"),
                  ("Kochi","Kerala")]
        area_rows = []
        for partner_id, _ in partners:
            for city,state in cities:
                area_rows.append((len(area_rows)+1,partner_id,city,state,
                                  f"{random.randint(100000,999999)}"))
        insert_parquet(db, "partner_service_areas",
            ["service_area_id","partner_id","city","state","postal_code"],
            area_rows, "partner_service_areas")

    ls0 = max_id(db, "logistics_shipments", "logistics_shipment_id") + 1
    da0 = max_id(db, "delivery_attempts", "attempt_id") + 1
    cc0 = max_id(db, "cod_collections", "collection_id") + 1
    cr0 = max_id(db, "cod_remittances", "remittance_id") + 1
    inv0 = max_id(db, "logistics_invoices", "invoice_id") + 1
    logistics_rows, attempt_rows, cod_rows, remittance_rows, invoice_rows = [], [], [], [], []

    for s in shipments:
        shipment_id, order_id, tracking, status, courier, freight, dispatch_at, actual_delivery_at, payment_mode, order_amount = s
        partner_id = partner_by_name.get(str(courier).lower(), default_partner)
        logistics_id = ls0 + len(logistics_rows)
        logistics_rows.append((logistics_id,shipment_id,partner_id,tracking,status,dispatch_at))

        if status == "DELIVERED":
            attempt_statuses = ["FAILED","DELIVERED"] if random.random() < .12 else ["DELIVERED"]
        elif status == "RTO":
            attempt_statuses = ["FAILED","FAILED"]
        else:
            attempt_statuses = ["FAILED"] if random.random() < .25 else ["RESCHEDULED"]
        for attempt_no, attempt_status in enumerate(attempt_statuses, start=1):
            attempt_rows.append((
                da0 + len(attempt_rows), logistics_id, attempt_status,
                (actual_delivery_at if attempt_status == "DELIVERED" and actual_delivery_at
                 else dispatch_at + timedelta(hours=attempt_no * 12)),
                None if attempt_status == "DELIVERED" else random.choice(
                    ["CUSTOMER_UNAVAILABLE","ADDRESS_ISSUE","CUSTOMER_REFUSED"]),
                random.choice(["SELF","FAMILY","SECURITY"])
            ))

        # COD is generated only for COD orders. Collection and remittance amounts
        # share the same order-level source amount, with deliberate exception cases.
        if payment_mode == "COD":
            expected = round(float(order_amount), 2)
            if status == "RTO":
                collection_status = "NOT_COLLECTED"
                collected = 0.0
            elif status != "DELIVERED":
                collection_status = "AWAITING_DELIVERY"
                collected = 0.0
            else:
                collection_status = random.choices(
                    ["COLLECTED","SHORT_COLLECTED","NOT_COLLECTED"],
                    [1-cfg.SCENARIO_RATES["cod_short_collection"]-cfg.SCENARIO_RATES["cod_not_collected"],
                     cfg.SCENARIO_RATES["cod_short_collection"],
                     cfg.SCENARIO_RATES["cod_not_collected"]], k=1
                )[0]
                if collection_status == "COLLECTED":
                    collected = expected
                elif collection_status == "SHORT_COLLECTED":
                    collected = round(expected * random.uniform(.90,.99), 2)
                else:
                    collected = 0.0
            collected_at = actual_delivery_at if collected > 0 and actual_delivery_at else None
            collection_id = cc0 + len(cod_rows)
            cod_rows.append((collection_id,logistics_id,order_id,expected,collected,
                             collection_status,collected_at,None))

            if collected > 0:
                remittance_status = random.choices(
                    ["REMITTED","PENDING","SHORT"],
                    [1-cfg.SCENARIO_RATES["cod_pending_remittance"]-cfg.SCENARIO_RATES["cod_short_remittance"],
                     cfg.SCENARIO_RATES["cod_pending_remittance"],
                     cfg.SCENARIO_RATES["cod_short_remittance"]], k=1
                )[0]
                if remittance_status == "REMITTED":
                    remitted = collected
                elif remittance_status == "SHORT":
                    remitted = round(collected * random.uniform(.90,.99), 2)
                else:
                    remitted = 0.0
                remittance_rows.append((
                    cr0 + len(remittance_rows),partner_id,collection_id,remitted,
                    collected_at + timedelta(days=random.randint(1,4)) if remitted else None,
                    f"CODREMIT{collection_id:012d}",remittance_status
                ))

        freight_amount = round(float(freight), 2)
        if random.random() < cfg.SCENARIO_RATES["logistics_invoice_mismatch"]:
            freight_amount = round(freight_amount * 1.15, 2)  # invoice variance for audit
        invoice_rows.append((
            inv0 + len(invoice_rows),partner_id,shipment_id,freight_amount,
            round(random.uniform(0,25),2),"RECEIVED",dispatch_at.date()
        ))

    insert_parquet(db, "logistics_shipments",
        ["logistics_shipment_id","shipment_id","partner_id","tracking_number","shipment_status","booked_at"],
        logistics_rows, "logistics_shipments")
    insert_parquet(db, "delivery_attempts",
        ["attempt_id","logistics_shipment_id","attempt_status","attempt_date","failure_reason","recipient_relation"],
        attempt_rows, "delivery_attempts")
    insert_parquet(db, "cod_collections",
        ["collection_id","logistics_shipment_id","order_id","expected_amount","collected_amount",
         "collection_status","collected_at","data_quality_flag"], cod_rows, "cod_collections")
    insert_parquet(db, "cod_remittances",
        ["remittance_id","partner_id","collection_id","remitted_amount","remittance_date",
         "bank_reference","remittance_status"], remittance_rows, "cod_remittances")
    insert_parquet(db, "logistics_invoices",
        ["invoice_id","partner_id","shipment_id","freight_amount","cod_fee","invoice_status","invoice_date"],
        invoice_rows, "logistics_invoices")

    print(f"Logistics generated {len(logistics_rows):,} logistics shipments, "
          f"{len(attempt_rows):,} delivery attempts, {len(cod_rows):,} COD collections "
          f"and {len(remittance_rows):,} COD remittances.")
