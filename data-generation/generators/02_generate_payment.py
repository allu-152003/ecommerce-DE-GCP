import random
from generators.common import *
def run(target_gb=22):
    db="ecommerce_payment_db"; oms=connect("ecommerce_oms_db"); q=oms.cursor()
    q.execute("SELECT order_id,customer_id,total_amount,payment_mode FROM ecommerce_oms_db.dbo.orders WHERE order_id > ? ORDER BY order_id", cfg.RUN_ORDER_ID_START)
    orders=q.fetchall(); oms.close()
    if not orders: raise RuntimeError("Run OMS generator first.")
    if not existing_count(db,"fund_accounts"):
        insert_parquet(db,"fund_accounts",["fund_account_id","account_name","account_type","bank_name","account_mask"],
          [(1,"Marketplace Nodal Account","NODAL","HDFC Bank","XXXX1234"),(2,"Marketplace Current Account","CURRENT","ICICI Bank","XXXX5678")],"fund_accounts")
    if not existing_count(db,"payment_methods"):
        insert_parquet(db,"payment_methods",["payment_method_id","method_type","provider","is_active"],
          [(1,"UPI","UPI",1),(2,"CARD","VISA",1),(3,"NETBANKING","BANK",1),(4,"WALLET","WALLET",1),(5,"COD","CASH",1)],"payment_methods")
    if not existing_count(db,"commission_rules"):
        insert_parquet(db,"commission_rules",["rule_id","marketplace_id","category_id","commission_rate","effective_from","effective_to"],
          [(i,m,c,round(random.uniform(.04,.18),4),"2026-01-01",None) for i,(m,c) in enumerate([(m,c) for m in range(1,6) for c in range(1,11)],1)],"commission_rules")
    prepaid=[o for o in orders if o[3]=="PREPAID"]
    p0=max_id(db,"payment_transactions","payment_id")+1
    def payments():
        for i,o in enumerate(prepaid):
            oid,cid,amt,_=o
            mismatch=random.random()<DIRTY_RATES["payment_order_mismatch"]
            gateway=random.choice(["PayU","Razorpay","Cashfree"])
            status=random.choices(["SUCCESS","FAILED","PENDING"],[.91,.06,.03])[0]
            utr=f"eUTR{p0+i:014d}" if status=="SUCCESS" else None
            yield (p0+i,oid,cid,gateway,f"GW{p0+i:014d}",utr,
                   float(amt),status,"PREPAID",date_time(),None)
    insert_parquet(db,"payment_transactions",["payment_id","order_id","customer_id","gateway_name","gateway_transaction_id","utr_no","transaction_amount","transaction_status","payment_mode","transaction_date","data_quality_flag"],payments(),"payments")
    a0=max_id(db,"payment_attempts","attempt_id")+1
    insert_parquet(db,"payment_attempts",["attempt_id","payment_id","order_id","attempt_number","gateway_name","attempt_amount","attempt_status","attempted_at"],
      ((a0+i,p0+i,o[0],1,"PayU",float(o[2]),"SUCCESS",date_time()) for i,o in enumerate(prepaid)),"payment_attempts")
    r0=max_id(db,"rcn_records","rcn_id")+1
    insert_parquet(db,"rcn_records",["rcn_id","rcn_reference_number","order_id","payment_id","rcn_source","expected_amount","rcn_amount","rcn_status","created_at"],
      ((r0+i,f"RCN{r0+i:014d}",o[0],p0+i,"PAYMENT_GATEWAY",float(o[2]),float(o[2]),"CREATED",date_time()) for i,o in enumerate(prepaid)),"rcn")
    # COD collection records are payment-side financial records; operational collection lives in logistics DB.
    cod=[o for o in orders if o[3]=="COD"]; c0=max_id(db,"cod_collection_records","cod_id")+1
    insert_parquet(db,"cod_collection_records",["cod_id","order_id","shipment_id","expected_amount","collected_amount","collection_status","collected_at"],
      ((c0+i,o[0],None,float(o[2]),float(o[2]) if random.random()<.82 else 0, "COLLECTED" if random.random()<.82 else "NOT_COLLECTED",date_time()) for i,o in enumerate(cod)),"cod_payment")
    f0=max_id(db,"fund_account_transactions","fund_transaction_id")+1
    insert_parquet(db,"fund_account_transactions",["fund_transaction_id","fund_account_id","order_id","transaction_type","transaction_amount","credit_debit","transaction_date","reference_number"],
      ((f0+i,1,o[0],"CUSTOMER_RECEIPT",float(o[2]),"C",date_time(),f"FUND{i:012d}") for i,o in enumerate(prepaid)),"fund_ledger")
