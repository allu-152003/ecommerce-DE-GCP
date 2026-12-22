import random
from generators.common import *
def run(target_gb=13):
    db="ecommerce_logistics_db"; wh=connect("ecommerce_warehouse_db"); q=wh.cursor()
    q.execute("SELECT s.shipment_id,s.order_id,s.tracking_number,s.shipment_status FROM ecommerce_warehouse_db.dbo.shipments s JOIN ecommerce_oms_db.dbo.orders o ON o.order_id=s.order_id WHERE o.order_id > ? ORDER BY s.shipment_id", cfg.RUN_ORDER_ID_START)
    shipments=q.fetchall(); wh.close()
    if not shipments: raise RuntimeError("Run warehouse generator first.")
    if not existing_count(db,"logistics_partners"):
        insert_parquet(db,"logistics_partners",["partner_id","partner_name","partner_type","partner_status"],
          [(i,n,"COURIER","ACTIVE") for i,n in enumerate(["Ekart","Delhivery","Ecom Express","Blue Dart","DTDC"],1)],"logistics_partners")
    s0=max_id(db,"logistics_shipments","logistics_shipment_id")+1
    insert_parquet(db,"logistics_shipments",["logistics_shipment_id","shipment_id","partner_id","tracking_number","shipment_status","booked_at"],
      ((s0+i,s[0],random.randint(1,5),s[2],s[3],date_time()) for i,s in enumerate(shipments)),"logistics_shipments")
    d0=max_id(db,"delivery_attempts","attempt_id")+1
    insert_parquet(db,"delivery_attempts",["attempt_id","logistics_shipment_id","attempt_status","attempt_date","failure_reason","recipient_relation"],
      ((d0+i,s0+i,random.choice(["DELIVERED","FAILED","RESCHEDULED"]),date_time(),None,random.choice(["SELF","FAMILY","SECURITY"])) for i in range(len(shipments))),"delivery_attempts")
    cod=[(idx,s) for idx,s in enumerate(shipments) if random.random()<.35]; c0=max_id(db,"cod_collections","collection_id")+1
    insert_parquet(db,"cod_collections",["collection_id","logistics_shipment_id","order_id","expected_amount","collected_amount","collection_status","collected_at","data_quality_flag"],
      ((c0+i,s0+idx,s[1],round(random.uniform(300,15000),2),round(random.uniform(300,15000),2),"COLLECTED",date_time(),None) for i,(idx,s) in enumerate(cod)),"cod_collections")
    r0=max_id(db,"cod_remittances","remittance_id")+1
    insert_parquet(db,"cod_remittances",["remittance_id","partner_id","collection_id","remitted_amount","remittance_date","bank_reference","remittance_status"],
      ((r0+i,random.randint(1,5),c0+i,round(random.uniform(300,15000),2),date_time(),f"REMIT{i:012d}",random.choice(["REMITTED","PENDING","SHORT"])) for i in range(len(cod))),"cod_remittances")
    inv0=max_id(db,"logistics_invoices","invoice_id")+1
    insert_parquet(db,"logistics_invoices",["invoice_id","partner_id","shipment_id","freight_amount","cod_fee","invoice_status","invoice_date"],
      ((inv0+i,random.randint(1,5),s[0],round(random.uniform(30,180),2),round(random.uniform(0,25),2),"RECEIVED",date_time().date()) for i,s in enumerate(shipments)),"logistics_invoices")
