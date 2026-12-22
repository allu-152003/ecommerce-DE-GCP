# Troubleshooting notes

This guide records issues encountered while connecting SQL Server on Windows to Airflow running in Docker. It separates observed symptoms from actions to verify; it does not claim an unresolved issue was fixed.

## 1. `localhost` inside Docker

Inside an Airflow container, `localhost` refers to that container. To reach SQL Server on the Windows host, use `host.docker.internal` as the host name.

Example Airflow connection:
- Host: `host.docker.internal`
- Port: `1433` only if SQL Server is configured to listen there.
- Database: the target e-commerce database.

## 2. Connection refused

Observed checks included:
- `Test-NetConnection localhost -Port 1433` failed for IPv4 and IPv6.
- `netstat -ano | findstr :1433` returned no listener.
- `MSSQL$SQLEXPRESS` was stopped.
- SQL Server error logs reported failure to initialize the network library and invalid TCP/IP `IPAll` registry data.

These symptoms point to SQL Server service/TCP listener configuration before Docker DNS should be investigated.

### Windows checks

```powershell
Get-Service -Name 'MSSQL$SQLEXPRESS'
Get-Service -Name 'SQLBrowser'
Test-NetConnection localhost -Port 1433
netstat -ano | findstr :1433
```

### SQL Server Configuration Manager checks

1. Open SQL Server Network Configuration → Protocols for SQLEXPRESS.
2. Enable TCP/IP.
3. Open TCP/IP Properties → IP Addresses → IPAll.
4. Set a valid TCP Dynamic Ports / TCP Port configuration. For a fixed port, clear the dynamic port field and set the selected TCP port (for example 1433).
5. Apply and restart SQL Server (SQLEXPRESS).
6. Verify a listener from Windows.
7. Only then test `host.docker.internal` from the Airflow container.

Do not edit SQL Server registry values manually unless following a documented repair procedure and after taking a backup.

## 3. Test from inside the container

After SQL Server is confirmed listening on Windows:

```powershell
docker compose exec airflow-worker python -c "import socket; s=socket.create_connection(('host.docker.internal',1433),timeout=5); print('TCP reachable'); s.close()"
```

Use the actual configured SQL Server port in place of 1433.

## 4. Authentication and ODBC

- Confirm the SQL Server login is enabled and has access to the target database.
- Confirm SQL Server is in a mode compatible with the chosen login.
- Confirm ODBC Driver 18 and the MSSQL Airflow provider are installed in the custom image.
- Driver 18 commonly requires encrypted connections; configure certificate trust/CA settings deliberately rather than disabling encryption globally.
- Do not assume Windows Integrated Authentication from the host works automatically inside a Linux container.

## 5. Google ADC not found inside Docker

- Run `gcloud auth application-default login` on Windows.
- Confirm `%APPDATA%\\gcloud\\application_default_credentials.json` exists.
- Confirm the path is mounted into the Airflow containers read-only.
- Confirm `GOOGLE_APPLICATION_CREDENTIALS` points to the container path.
- Check file read permissions for the Airflow container user.
- Do not copy the ADC JSON into the repository.

## 6. Airflow provider / DAG import errors

Rebuild the custom image after changing provider requirements:

```powershell
docker compose build --no-cache
docker compose up -d --force-recreate
docker compose logs -f airflow-dag-processor
```

Check import errors in the DAG processor logs and verify provider versions are compatible with Airflow 3.4.0 and the Python version in the image.
