# Apache Airflow — Beginner's Guide for Data Engineers

This guide explains Apache Airflow concepts from the beginning and connects them to the e-commerce SQL Server → GCS Bronze project in this folder.

---

## 1. What is Apache Airflow?

Apache Airflow is an open-source platform for **authoring, scheduling, monitoring and operating workflows**. A workflow is a set of tasks that must run in a defined order or according to dependencies.

For this project, Airflow coordinates the extraction work:
- Connect to SQL Server.
- Extract the changed rows from one business database.
- Convert rows to Parquet.
- Upload Parquet files to GCS Bronze.
- Record audit and watermark results.
- Show task status and logs in the Airflow UI.

Airflow is not a database, not a distributed Spark engine, and not a replacement for SQL Server or BigQuery. It orchestrates tasks and tracks their execution.

## 2. Why use Airflow in data engineering?

A data pipeline usually has repeated activities:
- Run at a certain time or on demand.
- Wait for an upstream task.
- Retry after temporary failures.
- Pass run context and parameters.
- Track which task failed.
- Record execution history.
- Notify an operator.

Airflow provides these workflow capabilities rather than requiring a custom scheduler and monitoring application for every pipeline.

## 3. Core Airflow concepts

### 3.1 DAG — Directed Acyclic Graph

A DAG is the workflow definition. It is:
- **Directed:** dependencies have a direction.
- **Acyclic:** a task cannot depend on itself through a loop.
- **Graph:** tasks and their dependencies form a graph.

A DAG defines what should happen, not the actual execution history.

In this project:
- `ecommerce_oms_pipeline` is a DAG.
- `ecommerce_payment_pipeline` is a DAG.
- `ecommerce_warehouse_pipeline` is a DAG.
- `ecommerce_logistics_pipeline` is a DAG.
- `ecommerce_etl_monitoring` is a DAG.

### 3.2 Task

A task is one unit of work in a DAG. In TaskFlow-style Airflow, a Python function decorated with `@task` becomes a task.

Example from the project pattern:

```python
from airflow.sdk import dag, task

@dag(
    dag_id="example_pipeline",
    schedule=None,
    start_date=None,
    catchup=False,
)
def example_pipeline():

    @task
    def extract():
        print("Extract data")

    extract()

example_pipeline()
```

The `extract` function is a task. Airflow schedules and tracks its execution.

### 3.3 TaskFlow API

The TaskFlow API uses Python decorators such as:
- `@dag` to define a DAG.
- `@task` to define a task.

It lets developers write workflow code as Python functions. Calling a decorated task inside the DAG function creates the task in the DAG definition.

### 3.4 Dependencies

Dependencies define execution order. For example:

```python
extract_task >> validate_task >> load_task
```

This means validation waits for extraction, and loading waits for validation.

The current four domain DAGs each have a single extraction task that calls the shared extraction module. They do not yet define a multi-task Bronze-to-Silver-to-Gold workflow.

### 3.5 Operators and hooks

- **Operator:** a reusable task implementation for an action, such as running SQL, Bash or a Python function.
- **Hook:** a reusable connection/client wrapper for an external system, such as SQL Server or Google Cloud Storage.
- **Provider:** an installable Airflow package that adds integrations, hooks, operators and connection types.

This project uses:
- Microsoft SQL Server provider and `MsSqlHook` for source connections.
- Google provider and `GCSHook` for GCS object uploads.
- Airflow TaskFlow `@dag` and `@task` for workflow definitions.

### 3.6 Connections

An Airflow Connection stores the details required to connect to an external service. It has a connection ID, connection type, host, login, password, port, schema/database and optional extra settings.

The project uses five connection IDs:
- `ecommerce_oms_sql`
- `ecommerce_payment_sql`
- `ecommerce_warehouse_sql`
- `ecommerce_logistics_sql`
- `google_cloud_default`

A DAG refers to the connection ID rather than embedding credentials in Python source code.

### 3.7 Variables

Airflow Variables are key/value configuration values stored by Airflow. They are useful for non-secret runtime configuration. Do not use Variables as a substitute for a secrets manager for sensitive passwords or private keys.

This project currently uses environment variables from `.env` for its bucket, project, connection IDs and extraction settings.

### 3.8 XCom

XCom (cross-communication) allows tasks in the same DAG run to exchange small serializable values, such as a file path, record count or status summary.

Do not pass large datasets through XCom. Store data in GCS or another data store and pass only a reference or small metadata.

### 3.9 Scheduler

The scheduler decides which DAG runs and task instances are eligible to run based on schedules, dependencies, pools, concurrency and other constraints. It sends eligible tasks to the configured executor.

### 3.10 Executor

The executor determines how Airflow runs tasks:
- **SequentialExecutor:** one task at a time; simple testing.
- **LocalExecutor:** runs tasks as local processes.
- **CeleryExecutor:** distributes tasks to Celery workers through a message broker.
- **KubernetesExecutor:** creates task pods in Kubernetes.

This Docker Compose project configures **CeleryExecutor**, with Redis as broker and PostgreSQL as the Airflow metadata database.

### 3.11 Worker

A worker executes tasks assigned by the executor. In this project, the `airflow-worker` container runs the extraction task code.

### 3.12 Triggerer

The triggerer handles deferred/async tasks that wait for external events without occupying a worker slot for the entire wait. The current extraction task does not explicitly use deferrable operators, but the service is part of this Airflow deployment.

### 3.13 DAG processor

The DAG processor parses Python files in the `dags/` folder and turns the DAG definitions into metadata that the scheduler and UI can use. Import errors can prevent a DAG from appearing.

### 3.14 API server and UI

The API server provides the Airflow web interface and API endpoints. Use the UI to:
- View DAGs.
- Trigger runs.
- Inspect Grid and Graph views.
- Open task logs.
- Manage connections and users (depending on permissions).

### 3.15 Metadata database

Airflow's metadata database stores Airflow operational information, such as:
- DAG definitions and serialized metadata.
- DAG runs and task instances.
- Users and roles.
- Connections and variables (depending on configuration).
- Scheduling and execution state.

The Compose file uses PostgreSQL for this metadata. It is separate from the four SQL Server business databases.

### 3.16 Message broker

CeleryExecutor needs a broker to deliver task messages to workers. This project uses Redis. Redis is not the Airflow metadata database and is not the business data store.

## 4. DAG runs, task instances and schedules

### DAG run

A DAG run is one execution of a DAG. Every manual trigger or scheduled occurrence creates a new DAG run with its own run ID and state.

### Task instance

A task instance is one task's execution for one DAG run. The same task can have many task instances across different DAG runs.

### Schedule

A schedule determines when Airflow creates DAG runs:
- Cron expression, e.g. `0 2 * * *`.
- Timetable or data-interval schedule.
- `None` for manual-only triggering.

The four e-commerce domain DAGs use `schedule=None`, so the operator triggers them manually from the UI. The monitoring DAG uses `*/15 * * * *`, which requests a run every 15 minutes.

### Start date and catchup

- `start_date` is the earliest logical date from which a DAG can be scheduled.
- `catchup=False` prevents Airflow from creating all missed historical scheduled intervals when a DAG is enabled.
- The current domain DAGs use manual triggering, so they do not backfill a schedule.

### Manual trigger

A manual trigger creates a DAG run immediately. In the UI, open the DAG and select **Trigger**. The task then waits for dependencies and worker capacity before executing.

## 5. Retries, timeouts and failure handling

### Retries

A task can be retried after failure. The project domain DAGs set one retry with a five-minute retry delay and exponential backoff. A retry is useful for temporary network or service errors, but it does not fix wrong credentials or missing columns.

### Timeout

A task execution timeout limits how long a task is allowed to run. Set realistic timeouts for production tasks so hung jobs do not run forever. The current DAG definitions should be reviewed and given explicit task/DAG timeouts before production.

### Failure callbacks and alerts

Airflow can invoke callbacks on success, failure or retry. The project also includes a monitoring DAG that reads the SQL Server audit metadata and can send email if SMTP and alert recipients are configured.

### Clearing and rerunning

Clearing a task instance asks Airflow to execute it again. Before clearing:
1. Read the task logs.
2. Correct the root cause.
3. Check whether the task has external side effects.
4. Confirm whether the operation is idempotent.
5. Check the SQL Server watermark and audit rows.

Do not clear every task or manually change watermarks as a first response.

## 6. Data intervals, logical dates and run IDs

- **Run ID:** unique identifier for a DAG run.
- **Logical date:** identifies the DAG run's logical scheduling time; it is not necessarily the wall-clock start time.
- **Data interval:** the period of data a scheduled run is intended to process.

The current e-commerce extraction code calculates its own SQL watermark window and stores the Airflow run ID in SQL Server audit tables. It does not derive its extraction window directly from a daily Airflow data interval.

## 7. Idempotency and incremental extraction

A task is idempotent when repeating the same operation does not create an unintended additional effect.

The e-commerce pipeline uses:
- A watermark table to remember each table's last successful timestamp.
- An overlap interval to reduce the chance of missing records near timestamp boundaries.
- A fixed upper watermark for a run.
- Deterministic GCS object names for a given window and part number.
- Audit records to capture the result.
- Watermark advancement only after successful upload verification.

Overlap can re-read rows. Bronze may therefore contain duplicate logical records across windows. Downstream processing should deduplicate by business primary key and latest `updated_at`.

A timestamp watermark cannot detect a hard delete from SQL Server. CDC or a soft-delete column is needed if delete propagation is a requirement.

## 8. Pools, concurrency and parallelism

- **Pool:** limits concurrent tasks that use a constrained resource, such as a source database.
- **DAG concurrency / max active tasks:** limits how many tasks from a DAG can run at once.
- **Max active runs:** limits concurrent DAG runs.
- **Parallelism:** limits overall task execution concurrency across the Airflow deployment.
- **Worker concurrency:** limits how many tasks a Celery worker can execute simultaneously.

The domain DAGs set `max_active_runs=1` to avoid overlapping runs of the same domain DAG. Before increasing concurrency, consider SQL Server load, worker memory, GCS throughput and duplicate/retry behavior.

## 9. Sensors and deferrable operators

A sensor waits for a condition, such as a file appearing in GCS or a database partition becoming available. A deferrable sensor can hand the waiting work to the triggerer, freeing a worker slot. The current e-commerce DAGs do not use sensors.

## 10. Task groups, dynamic task mapping and branching

- **TaskGroup:** visually groups related tasks in a DAG; it does not create a separate DAG.
- **Dynamic task mapping:** creates task instances at runtime based on a list or collection, useful when the number of tables or files is determined dynamically.
- **Branching:** chooses which downstream task path should run based on a condition.

The current shared extraction function loops through the table list inside one task. A future improvement could map each table to an individual task for better table-level visibility and parallelism, but this would be a code redesign and should be done only after testing the current implementation.

## 11. Providers, hooks and secrets

Providers extend Airflow with integrations. Install provider versions compatible with the exact Airflow and Python versions.

Hooks centralize external connection logic. Use Airflow Connections or a secrets backend to manage credentials; do not hardcode passwords in DAG code.

For production:
- Use a secrets backend or managed secret service.
- Prefer workload identity/attached service accounts over downloaded service-account keys.
- Restrict each identity to the minimum required access.
- Rotate credentials and audit access.

## 12. Airflow UI: where to look

| UI view | Use |
|---|---|
| DAGs | List, pause/unpause and trigger workflows |
| Grid | Inspect run history and task states |
| Graph | Visualize task dependencies |
| Task logs | Diagnose code, SQL, network and provider errors |
| Admin → Connections | Configure external service connections |
| Browse / Runs (label varies) | Inspect execution history |
| Security / Users / Roles | Manage access, depending on Airflow configuration |

## 13. How this project's Airflow services work together

```text
DAG Python files
      |
      v
DAG processor parses definitions
      |
      v
Scheduler decides which tasks are ready
      |
      v
Celery executor sends work through Redis
      |
      v
Airflow worker executes Python task
      |
      +---- MsSqlHook -> SQL Server source database
      |
      +---- pandas + PyArrow -> Snappy Parquet
      |
      +---- GCSHook -> Google Cloud Storage Bronze
      |
      v
SQL Server audit and watermark metadata updated
      |
      v
Airflow metadata DB stores DAG/task execution state
      |
      v
Airflow UI displays status and logs
```

## 14. What Airflow does not do in this folder

This Airflow folder is responsible for **SQL Server → GCS Bronze**. It does not:
- Generate the source e-commerce business data.
- Replace the four SQL Server databases.
- Perform the Dataproc Bronze-to-Silver transformations.
- Build BigQuery Gold fact/dimension tables.
- Create Metabase dashboards.
- Guarantee that a task is production-safe simply because it is visible in the UI.

## 15. Recommended learning order

1. Understand DAGs and tasks.
2. Read the four domain DAG files.
3. Read the shared `ecommerce_pipeline_common.py` module.
4. Understand Airflow Connections and provider packages.
5. Start Docker Compose and inspect each Airflow service.
6. Configure the four SQL Server connections and one Google Cloud connection.
7. Trigger the OMS DAG manually.
8. Inspect Grid, Graph and task logs.
9. Verify Parquet objects in GCS Bronze.
10. Verify audit and watermark rows in SQL Server.
11. Trigger the other three domain DAGs.
12. Inspect the monitoring DAG and understand retries and recovery.

## 16. Useful official learning references

- Airflow concepts: https://airflow.apache.org/docs/apache-airflow/stable/core-concepts/
- DAG authoring: https://airflow.apache.org/docs/apache-airflow/stable/core-concepts/dags.html
- TaskFlow API: https://airflow.apache.org/docs/apache-airflow/stable/core-concepts/taskflow.html
- Tasks: https://airflow.apache.org/docs/apache-airflow/stable/core-concepts/tasks.html
- Connections: https://airflow.apache.org/docs/apache-airflow/stable/howto/connection/
- Executors: https://airflow.apache.org/docs/apache-airflow/stable/core-concepts/executor/
- Docker Compose: https://airflow.apache.org/docs/apache-airflow/stable/howto/docker-compose/

**Practical advice:** Learn one concept, find where it appears in this project, then run a small OMS extraction and inspect the result in both Airflow and GCS. This is more useful than learning Airflow concepts without connecting them to an actual pipeline.
