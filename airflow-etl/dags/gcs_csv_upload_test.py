
from airflow.sdk import dag, task
from airflow.providers.google.cloud.hooks.gcs import GCSHook

from datetime import datetime
import csv
import os
import tempfile


# Replace this with your actual GCS bucket name.
GCS_BUCKET = os.getenv("ECOMMERCE_GCS_BUCKET", "")

GCP_CONN_ID = "google_cloud_default"


@dag(
    dag_id="gcs_csv_upload_test",
    description="Generate sample e-commerce CSV and upload it to GCS",
    start_date=datetime(2026, 12, 1),
    schedule=None,
    catchup=False,
    tags=["gcs", "csv", "ecommerce"],
)
def gcs_csv_upload_test():

    @task
    def generate_and_upload_csv():
        if not GCS_BUCKET:
            raise ValueError("Set ECOMMERCE_GCS_BUCKET before running this test DAG.")

        # Sample e-commerce records
        records = [
            [1001, "ORD1001", "Samsung Mobile", 25000, "Delivered"],
            [1002, "ORD1002", "Apple iPhone", 75000, "Shipped"],
            [1003, "ORD1003", "LG Television", 45000, "Pending"],
            [1004, "ORD1004", "Samsung TV", 55000, "Delivered"],
            [1005, "ORD1005", "Apple iPad", 40000, "Cancelled"],
        ]

        # Create a temporary CSV file inside the worker
        with tempfile.TemporaryDirectory() as temp_dir:

            local_file = os.path.join(
                temp_dir, "ecommerce_orders.csv"
            )

            with open(local_file, "w", newline="", encoding="utf-8") as file:
                writer = csv.writer(file)

                writer.writerow([
                    "order_id",
                    "order_number",
                    "product_name",
                    "amount",
                    "order_status",
                ])

                writer.writerows(records)

            print(f"CSV generated: {local_file}")

            # Connect to GCS through Airflow connection
            gcs_hook = GCSHook(
                gcp_conn_id=GCP_CONN_ID
            )

            # Destination object path in GCS
            object_name = (
                "bronze/oms/orders/ecommerce_orders.csv"
            )

            # Upload CSV file
            gcs_hook.upload(
                bucket_name=GCS_BUCKET,
                object_name=object_name,
                filename=local_file,
                mime_type="text/csv",
            )

            print(
                f"Uploaded successfully: "
                f"gs://{GCS_BUCKET}/{object_name}"
            )

            # Verify that the object exists
            exists = gcs_hook.exists(
                bucket_name=GCS_BUCKET,
                object_name=object_name,
            )

            if not exists:
                raise Exception("GCS upload verification failed!")

            print("GCS upload verification successful!")

    generate_and_upload_csv()


gcs_csv_upload_test()
