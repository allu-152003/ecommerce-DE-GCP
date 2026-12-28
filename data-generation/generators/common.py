import random, shutil, uuid
from datetime import datetime,timedelta
from faker import Faker
import numpy as np
from config.config import *
import config.config as cfg
from loaders.bulk_loader import connect, write_parquet_batch, parquet_to_sql
fake=Faker("en_IN"); fake.seed_instance(RANDOM_SEED)
random.seed(RANDOM_SEED); np.random.seed(RANDOM_SEED)

def run_sql_file(path):
    """Execute SQL Server batches in autocommit mode (CREATE DATABASE requires it)."""
    import re
    conn=connect("master", autocommit=True)
    try:
        cur=conn.cursor()
        script=open(path, encoding="utf-8-sig").read()
        batches=re.split(r"^\s*GO\s*(?:--.*)?$", script, flags=re.I|re.M)
        for batch in batches:
            if batch.strip():
                cur.execute(batch)
    finally:
        conn.close()

def insert_parquet(db,table,columns,rows,tag):
    """Write bounded Parquet batch; delete only after SQL commit succeeds."""
    from pathlib import Path
    batch=[]; n=0
    temp=ROOT/"data"/"temporary_batches"; temp.mkdir(parents=True,exist_ok=True)
    for row in rows:
        batch.append(tuple(row))
        if len(batch)>=BATCH_SIZE:
            p=temp/f"{tag}_{uuid.uuid4().hex[:8]}_{n:08d}.parquet"
            write_parquet_batch(batch,columns,p)
            parquet_to_sql(db,table,p,columns,delete_after_success=True)
            n+=1; batch.clear()
    if batch:
        p=temp/f"{tag}_{uuid.uuid4().hex[:8]}_{n:08d}.parquet"
        write_parquet_batch(batch,columns,p)
        parquet_to_sql(db,table,p,columns,delete_after_success=True)
        n+=1
    print(f"{db}.{table}: Parquet batches loaded and deleted: {n}")
    return n

def max_id(db,table,col):
    c=connect(db); q=c.cursor()
    q.execute(f"SELECT ISNULL(MAX([{col}]),0) FROM dbo.[{table}]")
    v=q.fetchone()[0]; c.close(); return int(v)

def date_time():
    a=datetime.fromisoformat(cfg.START_DATE); b=datetime.fromisoformat(cfg.END_DATE)
    return a+timedelta(seconds=random.randint(0,max(0,int((b-a).total_seconds()))))

def existing_count(db,table):
    c=connect(db); q=c.cursor(); q.execute(f"SELECT COUNT_BIG(*) FROM dbo.[{table}]")
    n=q.fetchone()[0]; c.close(); return int(n)

def master_oms():
    db="ecommerce_oms_db"
    if not existing_count(db,"marketplaces"):
        insert_parquet(db,"marketplaces",["marketplace_id","marketplace_name","country"],
          [(i,n,"India") for i,n in enumerate(["Flipkart","Amazon","Meesho","Myntra","Walmart"],1)],"marketplaces")
    if not existing_count(db,"categories"):
        insert_parquet(db,"categories",["category_id","category_name","parent_category_id"],
          [(i,n,None) for i,n in enumerate(["Mobiles","Laptops","TV","Audio","Fashion","Footwear","Appliances","Grocery","Furniture","Cameras"],1)],"categories")
    if not existing_count(db,"sellers"):
        def sellers():
            for i in range(1,MASTER_SELLERS+1):
                yield (i,fake.company(),fake.company_email(),f"GST{fake.random_number(digits=10,fix_len=True)}","ACTIVE",date_time())
        insert_parquet(db,"sellers",["seller_id","seller_name","business_email","gst_number","seller_status","registration_date"],sellers(),"sellers")
    if not existing_count(db,"customers"):
        def customers():
            for i in range(1,MASTER_CUSTOMERS+1):
                missing_email = random.random() < DIRTY_RATES["null"]
                missing_phone = random.random() < DIRTY_RATES["null"]
                quality_flags = []
                if missing_email: quality_flags.append("MISSING_EMAIL")
                if missing_phone: quality_flags.append("MISSING_PHONE")
                yield (i,fake.first_name(),fake.last_name(),
                       None if missing_email else fake.email(),
                       None if missing_phone else fake.phone_number()[:25],
                       date_time(),"ACTIVE","|".join(quality_flags) or None)
        insert_parquet(db,"customers",["customer_id","first_name","last_name","email","phone","registration_date","customer_status","data_quality_flag"],customers(),"customers")
    if not existing_count(db,"customer_addresses"):
        def addresses():
            for i in range(1,MASTER_CUSTOMERS+1):
                yield (i,i,fake.street_address()[:250],fake.city()[:80],fake.state()[:80],fake.postcode()[:15],1,date_time())
        insert_parquet(db,"customer_addresses",["address_id","customer_id","address_line","city","state","postal_code","is_default","created_at"],addresses(),"addresses")
    if not existing_count(db,"products"):
        brands=["Samsung","Apple","LG","OnePlus","Xiaomi","Sony","Nike","Adidas","HP","Dell"]
        def products():
            for i in range(1,MASTER_PRODUCTS+1):
                yield (i,random.randint(1,10),f"{random.choice(brands)} Product {i}",random.choice(brands),fake.text(max_nb_chars=350))
        insert_parquet(db,"products",["product_id","category_id","product_name","brand","product_description"],products(),"products")
    if not existing_count(db,"seller_listings"):
        def listings():
            for i in range(1,MASTER_LISTINGS+1):
                cost=round(random.uniform(300,80000),2)
                yield (i,random.randint(1,MASTER_SELLERS),random.randint(1,MASTER_PRODUCTS),random.randint(1,5),
                       round(cost*random.uniform(1.05,1.35),2),cost,"ACTIVE",date_time())
        insert_parquet(db,"seller_listings",["listing_id","seller_id","product_id","marketplace_id","selling_price","seller_cost_price","listing_status","created_at"],listings(),"listings")
