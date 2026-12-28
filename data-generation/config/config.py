import os
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
SQLSERVER_SERVER=os.getenv("SQLSERVER_SERVER",r"replace hostname ")
ODBC_DRIVER=os.getenv("SQLSERVER_ODBC_DRIVER","ODBC Driver 18 for SQL Server")
TRUSTED_CONNECTION=True
SQL_USERNAME=os.getenv("SQLSERVER_USER","replace your user name ")
SQL_PASSWORD=os.getenv("SQLSERVER_PASSWORD","replace your password")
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

# Controlled exception rates. Most generated transactions remain valid.
# These rates are synthetic test scenarios, not real-world industry benchmarks.
SCENARIO_RATES = {
    "order_item_total_mismatch": 0.005,
    "payment_status_mismatch": 0.005,
    "successful_payment_missing_utr": 0.005,
    "duplicate_payment": 0.003,
    "duplicate_refund": 0.002,
    "bank_missing_line": 0.01,
    "bank_amount_mismatch": 0.01,
    "bank_duplicate_line": 0.005,
    "bank_unidentified_credit": 0.005,
    "cod_short_collection": 0.07,
    "cod_not_collected": 0.05,
    "cod_pending_remittance": 0.12,
    "cod_short_remittance": 0.06,
    "logistics_invoice_mismatch": 0.02,
    "pick_pack_mismatch": 0.02,
}

# Runtime controls set by main.py
RUN_ORDER_ID_START = 0
OMS_ORDER_COUNT = None
