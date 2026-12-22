from datetime import timedelta
import pendulum

from airflow.sdk import dag, task
from ecommerce_pipeline_common import process_database_tables

DATABASE = "ecommerce_warehouse_db"
DAG_ID = "ecommerce_warehouse_pipeline"

@dag(
    dag_id=DAG_ID,
    description="Incremental SQL Server to GCS Bronze pipeline for ecommerce_warehouse_db",
    schedule=None,
    start_date=None,
    catchup=False,
    max_active_runs=1,
    default_args={
        "owner": "data-engineering",
        "retries": 1,
        "retry_delay": timedelta(minutes=5),
        "retry_exponential_backoff": True,
    },
    tags=["ecommerce", "incremental", "bronze", "warehouse"],
)
def pipeline():
    @task
    def extract_and_upload(**context):
        return process_database_tables(
            database=DATABASE,
            airflow_run_id=context["run_id"],
            dag_id=DAG_ID,
        )

    extract_and_upload()

pipeline()
