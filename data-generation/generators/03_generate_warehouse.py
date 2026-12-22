import random
from datetime import timedelta
from generators.common import *
def run(target_gb=10):
    db="ecommerce_warehouse_db"; oms=connect("ecommerce_oms_db"); q=oms.cursor()
    q.execute("SELECT order_id,actual_delivery_date,total_amount FROM ecommerce_oms_db.dbo.orders WHERE order_id > ? ORDER BY order_id", cfg.RUN_ORDER_ID_START)
    orders=q.fetchall(); oms.close()
    if not orders: raise RuntimeError("Run OMS generator first.")
    if not existing_count(db,"warehouses"):
        insert_parquet(db,"warehouses",["warehouse_id","warehouse_name","city","state","warehouse_type","warehouse_status"],
          [(i,f"FC-{i:03d}",fake.city(),fake.state(),"FULFILMENT","ACTIVE") for i in range(1,31)],"warehouses")
    start=max_id(db,"warehouse_orders","warehouse_order_id")+1
    def wh_orders():
        for i,o in enumerate(orders):
            yield (start+i,o[0],random.randint(1,30),random.choice(["ALLOCATED","PICKING","PACKED","DISPATCHED","CLOSED"]),date_time(),date_time())
    insert_parquet(db,"warehouse_orders",["warehouse_order_id","order_id","warehouse_id","fulfillment_status","assigned_at","completed_at"],wh_orders(),"warehouse_orders")
    ship0=max_id(db,"shipments","shipment_id")+1
    def shipments():
        for i,o in enumerate(orders):
            yield (ship0+i,o[0],start+i,random.choice(["Delhivery","Ecom Express","Ekart","Blue Dart"]),f"TRK{ship0+i:013d}",
                   random.choice(["IN_TRANSIT","DELIVERED","RTO","CANCELLED"]),date_time(),date_time(),o[1],round(random.uniform(30,180),2))
    insert_parquet(db,"shipments",["shipment_id","order_id","warehouse_order_id","courier_partner","tracking_number","shipment_status","dispatch_date","expected_delivery_date","actual_delivery_date","shipping_cost"],shipments(),"shipments")
    e0=max_id(db,"shipment_tracking_events","tracking_event_id")+1
    def events():
        for i in range(len(orders)*3):
            j=i//3; yield (e0+i,ship0+j,f"TRK{ship0+j:013d}",fake.city(),random.choice(["PICKED_UP","IN_TRANSIT","OUT_FOR_DELIVERY","DELIVERED"]),fake.sentence()[:290],date_time(),fake.text(max_nb_chars=200))
    insert_parquet(db,"shipment_tracking_events",["tracking_event_id","shipment_id","tracking_number","event_location","event_status","event_description","event_timestamp","event_payload"],events(),"tracking_events")
