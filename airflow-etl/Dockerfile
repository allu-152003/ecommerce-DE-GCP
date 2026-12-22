# Keep Airflow core fixed and install providers with the matching constraints.
FROM apache/airflow:3.4.0

USER airflow

ARG AIRFLOW_VERSION=3.4.0
ARG PYTHON_VERSION=3.12

RUN pip install --no-cache-dir \
    "apache-airflow==${AIRFLOW_VERSION}" \
    "apache-airflow-providers-microsoft-mssql" \
    "apache-airflow-providers-mysql" \
    "apache-airflow-providers-google" \
    "pandas" \
    "pyarrow" \
    --constraint "https://raw.githubusercontent.com/apache/airflow/constraints-${AIRFLOW_VERSION}/constraints-${PYTHON_VERSION}.txt"
