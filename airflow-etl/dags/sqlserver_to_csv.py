
from datetime import datetime
from pathlib import Path
import csv

from airflow.sdk import dag, task
from airflow.providers.microsoft.mssql.hooks.mssql import MsSqlHook


@dag(
    dag_id="sqlserver_to_csv_pipeline",
    start_date=datetime(2026, 1, 1),
    schedule=None,
    catchup=False,
    tags=["sqlserver", "csv", "elt"],
)
def sqlserver_to_csv_pipeline():

    @task
    def extract_from_sqlserver():

        # Connect to SQL Server using Airflow Connection
        hook = MsSqlHook(
            mssql_conn_id="sqlserver_ecommerce"
        )

        connection = hook.get_conn()
        cursor = connection.cursor()

        try:
            # Replace this with your actual table name
            query = """
                SELECT TOP (1000) *
                FROM customers;
            """

            cursor.execute(query)

            # Extract column names
            columns = [col[0] for col in cursor.description]

            # Extract records
            rows = cursor.fetchall()

            print(f"Total records extracted: {len(rows)}")

            # Create output directory
            output_dir = Path("/opt/airflow/dags/output")
            output_dir.mkdir(parents=True, exist_ok=True)

            # CSV file path
            file_path = output_dir / "ecommerce_data.csv"

            # Write records into CSV
            with open(
                file_path,
                mode="w",
                newline="",
                encoding="utf-8-sig"
            ) as csv_file:

                writer = csv.writer(csv_file)

                writer.writerow(columns)
                writer.writerows(rows)

            print(f"CSV file created: {file_path}")

            return str(file_path)

        finally:
            cursor.close()
            connection.close()

    extract_from_sqlserver()


sqlserver_to_csv_pipeline()
