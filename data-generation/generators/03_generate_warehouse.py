"""Generate warehouse fulfilment and forward-shipment events from OMS lifecycle."""
import random
from datetime import timedelta
from generators.common import *


def _fetch(sql, *params):
    conn = connect("ecommerce_oms_db")
    cur = conn.cursor()
    cur.execute(sql, *params)
    rows = cur.fetchall()
    conn.close()
    return rows


def run(target_gb=10):
    db = "ecommerce_warehouse_db"
    orders = _fetch("""
        SELECT order_id, order_status, order_date, actual_delivery_date,
               payment_mode, payment_status
        FROM dbo.orders
        WHERE order_id > ? ORDER BY order_id
    """, cfg.RUN_ORDER_ID_START)
    if not orders:
        raise RuntimeError("Run OMS generator first.")

    if existing_count(db, "warehouses") == 0:
        cities = [("Bengaluru","Karnataka"),("Mumbai","Maharashtra"),("Delhi","Delhi"),
                  ("Hyderabad","Telangana"),("Chennai","Tamil Nadu"),("Pune","Maharashtra")]
        insert_parquet(db, "warehouses",
            ["warehouse_id","warehouse_name","city","state","warehouse_type","warehouse_status"],
            [(i+1, f"FC-{i+1:03d}", c, s, "FULFILMENT", "ACTIVE")
             for i,(c,s) in enumerate(cities)], "warehouses")

    warehouse_rows = []
    shipment_rows = []
    tracking_rows = []
    warehouse_start = max_id(db, "warehouse_orders", "warehouse_order_id") + 1
    shipment_start = max_id(db, "shipments", "shipment_id") + 1
    event_start = max_id(db, "shipment_tracking_events", "tracking_event_id") + 1
    eligible = [
        o for o in orders
        if o[1] in ("SHIPPED", "DELIVERED", "RETURNED", "RTO")
        or (o[1] == "CONFIRMED" and (o[4] == "COD" or o[5] == "PAID"))
    ]

    for order in eligible:
        order_id, order_status, ordered_at, delivered_at = order[:4]
        wh_id = warehouse_start + len(warehouse_rows)
        warehouse_status = {
            "CONFIRMED": "ALLOCATED", "SHIPPED": "DISPATCHED",
            "DELIVERED": "CLOSED", "RETURNED": "CLOSED", "RTO": "CLOSED"
        }[order_status]
        assigned_at = ordered_at + timedelta(hours=random.randint(1, 5))
        if order_status == "RTO":
            completed_at = assigned_at + timedelta(days=random.randint(3, 5))
        else:
            completed_at = (delivered_at or assigned_at + timedelta(days=1)) if warehouse_status in ("DISPATCHED","CLOSED") else None
        warehouse_rows.append((wh_id, order_id, random.randint(1, 6), warehouse_status, assigned_at, completed_at))

        if order_status in ("SHIPPED", "DELIVERED", "RETURNED", "RTO"):
            shipment_id = shipment_start + len(shipment_rows)
            courier = random.choice(["Delhivery", "Ecom Express", "Ekart", "Blue Dart", "DTDC"])
            tracking_number = f"TRK{shipment_id:013d}"
            # A RETURNED order was delivered first; reverse movement is recorded
            # separately in reverse_logistics rather than mislabelled as forward RTO.
            shipment_status = ("IN_TRANSIT" if order_status == "SHIPPED" else
                               "RTO" if order_status == "RTO" else "DELIVERED")
            dispatch_at = assigned_at + timedelta(hours=random.randint(2, 12))
            expected_at = dispatch_at + timedelta(days=random.randint(2, 6))
            actual_at = delivered_at if order_status in ("DELIVERED","RETURNED") else None
            if actual_at and actual_at < dispatch_at:
                actual_at = dispatch_at + timedelta(days=1)
            shipping_cost = round(random.uniform(35, 180), 2)
            shipment_rows.append((shipment_id, order_id, wh_id, courier, tracking_number,
                                  shipment_status, dispatch_at, expected_at, actual_at, shipping_cost))

            events = [("PICKED_UP", dispatch_at),
                      ("IN_TRANSIT", dispatch_at + timedelta(hours=8))]
            if shipment_status == "DELIVERED":
                events += [("OUT_FOR_DELIVERY", actual_at - timedelta(hours=2)),
                           ("DELIVERED", actual_at)]
            elif shipment_status == "RTO":
                events += [("DELIVERY_FAILED", dispatch_at + timedelta(days=2)),
                           ("RTO_INITIATED", dispatch_at + timedelta(days=3))]
            else:
                events += [("IN_TRANSIT", dispatch_at + timedelta(days=1))]
            for event_status, event_at in events:
                tracking_rows.append((
                    event_start + len(tracking_rows), shipment_id, tracking_number,
                    fake.city(), event_status, f"Shipment event: {event_status}",
                    event_at, f'{{"order_id":{order_id},"status":"{event_status}"}}'
                ))

    insert_parquet(db, "warehouse_orders",
        ["warehouse_order_id","order_id","warehouse_id","fulfillment_status","assigned_at","completed_at"],
        warehouse_rows, "warehouse_orders")
    insert_parquet(db, "shipments",
        ["shipment_id","order_id","warehouse_order_id","courier_partner","tracking_number",
         "shipment_status","dispatch_date","expected_delivery_date","actual_delivery_date","shipping_cost"],
        shipment_rows, "shipments")
    insert_parquet(db, "shipment_tracking_events",
        ["tracking_event_id","shipment_id","tracking_number","event_location","event_status",
         "event_description","event_timestamp","event_payload"], tracking_rows, "tracking_events")

    print(f"Warehouse generated {len(warehouse_rows):,} fulfilment orders, "
          f"{len(shipment_rows):,} shipments and {len(tracking_rows):,} tracking events.")
