
from urllib import response

from airflow.sdk import dag, task
from airflow.providers.common.sql.operators.sql import SQLExecuteQueryOperator
from airflow.sdk.bases.sensor import PokeReturnValue
from airflow.providers.postgres.hooks.postgres import PostgresHook





@dag(
    dag_id="user_processing",
    schedule=None,
    catchup=False
)
def user_processing():

    # Task 1: Create users table
    create_table = SQLExecuteQueryOperator(
        task_id="create_table",
        conn_id="postgres",
        sql="""
            CREATE TABLE IF NOT EXISTS users (
                id INT PRIMARY KEY,
                first_name VARCHAR(255),
                last_name VARCHAR(255),
                email VARCHAR(255),
                create_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            );
        """
    )

    # Task 2: Check API availability
    @task.sensor(poke_interval=30, timeout=300)
    def is_api_available() -> PokeReturnValue:

        import requests

        response = requests.get(
            "https://raw.githubusercontent.com/marclamberti/datasets/refs/heads/main/fakeuser.json"
        )

        print(response.status_code)

        if response.status_code == 200:
            condition = True
            fake_user = response.json()
        else:
            condition = False
            fake_user = None

        return PokeReturnValue(
            is_done=condition,
            xcom_value=fake_user
        )
    @task 
    def extract_user(fake_user):
    # fake_user=ti.xcom_pull(task_ids="is_api_available")
        
        return {
            "id":fake_user["id"],
            "first_name":fake_user["personalInfo"]["first_name"],
            "last_name":fake_user["personalInfo"]["last_name"],
            "email":fake_user["personalInfo"]["email"],
        }
    @task 
    def process_user(user_info):
        import csv
        user_info= {
                    "id":"1223",
                    "first_name":"",
                    "last_name":fake_user["personalInfo"]["last_name"],
                    "email":fake_user["personalInfo"]["email"],
                }
        with open("/tmp/user_info.csv","w", newline="") as f:
            writer=csv.DictWriter(f,fieldnames=user_info.keys())
            writer.writeheader()
            writer.writerow(user_info)
        @task 
        def store_user():
            hook=PostgresHook(postgres_conn_id="postgres")
            
    
    fake_user=is_api_available()
    ex=extract_user(fake_user)
    pr=process_user(ex)
    fake_user >> ex >> pr
   


user_processing()
