import os
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
SQLSERVER_SERVER=os.getenv("SQLSERVER_SERVER",r"localhost\SQLEXPRESS")
ODBC_DRIVER=os.getenv("SQLSERVER_ODBC_DRIVER","ODBC Driver 18 for SQL Server")
TRUSTED_CONNECTION=True
SQL_USERNAME=os.getenv("SQLSERVER_USER","")
SQL_PASSWORD=os.getenv("SQLSERVER_PASSWORD","")
TRUST_SERVER_CERTIFICATE=True
START_DATE="2026-11-16"
END_DATE="2026-11-30"
TARGET_TOTAL_GB=40
DATABASE_TARGETS_GB={"ecommerce_oms_db":20,"ecommerce_payment_db":22,"ecommerce_warehouse_db":10,"ecommerce_logistics_db":13}
BATCH_SIZE=10000
PARQUET_COMPRESSION="snappy"
MIN_FREE_GB=18
RANDOM_SEED=42
MASTER_CUSTOMERS=50000
MASTER_SELLERS=1000
MASTER_PRODUCTS=10000
MASTER_LISTINGS=25000
DIRTY_RATES={"null":0.02,"payment_order_mismatch":0.01,"amount_mismatch":0.01}

# Runtime controls set by main.py
RUN_ORDER_ID_START = 0
OMS_ORDER_COUNT = None
