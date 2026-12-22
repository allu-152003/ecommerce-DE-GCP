"""
Monitoring DAG: checks the four ETL metadata databases for failed table/pipeline runs
and emails the configured recipients. Configure Airflow SMTP settings and
ECOMMERCE_ALERT_EMAILS (comma-separated addresses).
"""
import os
import pendulum
from datetime import timedelta
from airflow.sdk import dag, task
from airflow.providers.microsoft.mssql.hooks.mssql import MsSqlHook
from airflow.utils.email import send_email

DATABASE_CONNECTIONS = [
    ("ecommerce_oms_db", os.getenv("ECOMMERCE_OMS_MSSQL_CONN_ID", "ecommerce_oms_sql")),
    ("ecommerce_payment_db", os.getenv("ECOMMERCE_PAYMENT_MSSQL_CONN_ID", "ecommerce_payment_sql")),
    ("ecommerce_warehouse_db", os.getenv("ECOMMERCE_WAREHOUSE_MSSQL_CONN_ID", "ecommerce_warehouse_sql")),
    ("ecommerce_logistics_db", os.getenv("ECOMMERCE_LOGISTICS_MSSQL_CONN_ID", "ecommerce_logistics_sql")),
]
ALERT_EMAILS = [x.strip() for x in os.getenv("ECOMMERCE_ALERT_EMAILS", "").split(",") if x.strip()]

@dag(
    dag_id="ecommerce_etl_monitoring",
    description="Monitor ecommerce incremental pipelines and email failures",
    schedule="*/15 * * * *",
    start_date=pendulum.datetime(2026, 12, 1, tz="Asia/Kolkata"),
    catchup=False,
    max_active_runs=1,
    default_args={"owner": "data-engineering", "retries": 1, "retry_delay": timedelta(minutes=2)},
    tags=["ecommerce", "monitoring", "alerting"],
)
def ecommerce_etl_monitoring():
    @task
    def check_failures():
        failures = []
        for database, conn_id in DATABASE_CONNECTIONS:
            hook = MsSqlHook(mssql_conn_id=conn_id)
            conn = hook.get_conn()
            try:
                cursor = conn.cursor()
                cursor.execute("""
                    SELECT TOP (100) table_name, status, error_message,
                           started_at_utc, airflow_run_id, gcs_prefix
                    FROM dbo.etl_table_audit
                    WHERE status IN ('FAILED', 'SCHEMA_CHANGED')
                      AND started_at_utc >= DATEADD(HOUR, -24, SYSUTCDATETIME())
                    ORDER BY started_at_utc DESC
                """)
                for row in cursor.fetchall():
                    failures.append({
                        "database": database,
                        "table": row[0],
                        "status": row[1],
                        "error": row[2] or "",
                        "started": str(row[3]),
                        "run_id": row[4],
                        "gcs_prefix": row[5] or "",
                    })
                cursor.execute("""
                    SELECT TOP (20) dag_id, airflow_run_id, status, error_message,
                           started_at_utc
                    FROM dbo.etl_pipeline_runs
                    WHERE status = 'FAILED'
                      AND started_at_utc >= DATEADD(HOUR, -24, SYSUTCDATETIME())
                    ORDER BY started_at_utc DESC
                """)
                for row in cursor.fetchall():
                    failures.append({
                        "database": database,
                        "table": "(pipeline)",
                        "status": row[2],
                        "error": row[3] or "",
                        "started": str(row[4]),
                        "run_id": row[1],
                        "gcs_prefix": row[0],
                    })
            finally:
                conn.close()

        if failures:
            lines = [
                f"{x['database']} | {x['table']} | {x['status']} | "
                f"run={x['run_id']} | {x['started']}\n"
                f"Error: {x['error']}\nLocation/DAG: {x['gcs_prefix']}"
                for x in failures
            ]
            body = "E-commerce ETL failures detected in the last 24 hours:\n\n" + "\n\n".join(lines)
            if ALERT_EMAILS:
                send_email(
                    to=ALERT_EMAILS,
                    subject=f"[ACTION REQUIRED] E-commerce ETL failures: {len(failures)}",
                    html_content="<pre>" + body.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;") + "</pre>",
                )
            else:
                # Keep the alert visible in Airflow task logs when recipients are not configured.
                print(body)
        else:
            print("No failed table or pipeline records found in the last 24 hours.")

    check_failures()

ecommerce_etl_monitoring()
