import random
from datetime import timedelta
from generators.common import *
def run(target_gb=20):
    master_oms(); db="ecommerce_oms_db"
    # Approximate pilot scale. Scale up gradually; database size is monitored after each run.
    count=int(cfg.OMS_ORDER_COUNT) if cfg.OMS_ORDER_COUNT is not None else max(1000,int(target_gb*25000))
    start=max_id(db,"orders","order_id")+1
    def orders():
        for i in range(count):
            oid=start+i; d=date_time(); status=random.choices(["PLACED","CONFIRMED","CANCELLED","SHIPPED","DELIVERED","RETURNED"],[5,8,8,10,62,7])[0]
            delivered=d+timedelta(days=random.randint(1,8)) if status in ("DELIVERED","RETURNED") else None
            expiry=delivered+timedelta(days=7) if delivered else None
            yield (oid,random.randint(1,MASTER_CUSTOMERS),random.randint(1,5),random.randint(1,MASTER_CUSTOMERS),d,status,
                   random.choice(["PREPAID","COD"]),random.choice(["PAID","PENDING","FAILED"]),round(random.uniform(199,180000),2),
                   delivered,expiry,d,None)
    insert_parquet(db,"orders",["order_id","customer_id","marketplace_id","address_id","order_date","order_status","payment_mode","payment_status","total_amount","actual_delivery_date","replacement_window_expiry_date","created_at","data_quality_flag"],orders(),"orders")
    # Listing lookup once; avoid one database query per generated row.
    c=connect(db); q=c.cursor(); q.execute("SELECT listing_id,seller_id,product_id,selling_price,seller_cost_price FROM dbo.seller_listings")
    listings=q.fetchall(); c.close()
    item_start=max_id(db,"order_items","order_item_id")+1
    def items():
        for i in range(count*2):
            l=random.choice(listings); qty=random.randint(1,3); price=float(l[3]); cost=float(l[4])
            yield (item_start+i,start+i//2,l[0],l[1],l[2],qty,price,round(price*qty,2),round(cost*qty,2),date_time())
    insert_parquet(db,"order_items",["order_item_id","order_id","listing_id","seller_id","product_id","quantity","unit_price","line_total","seller_cost_total","created_at"],items(),"order_items")
    hstart=max_id(db,"order_status_history","history_id")+1
    insert_parquet(db,"order_status_history",["history_id","order_id","new_status","changed_at","remarks"],
       ((hstart+i,start+i,"PLACED",date_time(),"Order created") for i in range(count)),"order_history")
    rcount=max(1,int(count*.01)); rstart=max_id(db,"replacement_return_requests","request_id")+1
    def returns():
        for i in range(rcount):
            oi=item_start+random.randrange(count*2)
            yield (rstart+i,start+(oi-item_start)//2,oi,random.choice(["RETURN","REPLACEMENT"]),random.choice(["DAMAGED","WRONG_ITEM","SIZE_ISSUE"]),random.choice(["REQUESTED","APPROVED","REJECTED"]),date_time())
    insert_parquet(db,"replacement_return_requests",["request_id","order_id","order_item_id","request_type","reason","request_status","requested_at"],returns(),"returns")
