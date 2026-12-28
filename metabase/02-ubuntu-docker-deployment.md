# 02 — Ubuntu Server and Docker deployment

Deploy Metabase and its internal PostgreSQL application database on Ubuntu Server with Docker Compose.

## 1. Create the Ubuntu VM

In Google Cloud Console, open **Compute Engine → VM instances → Create instance**. Select Ubuntu Server 22.04 LTS or 24.04 LTS (64-bit), choose a modest machine size for initial learning, use a persistent boot disk, enable automatic restart, reserve a static external IP if needed, and configure SSH access. Do not expose TCP 3000 to `0.0.0.0/0`; initially allow only your public IP or use an SSH tunnel. For public production use, configure HTTPS through a reverse proxy/load balancer.

Connect by SSH, then run:

```bash
sudo apt update
sudo apt upgrade -y
sudo apt install -y ca-certificates curl gnupg
lsb_release -a
uname -m
```

## 2. Install Docker Engine and Compose plugin

Add Docker's official APT repository:

```bash
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc

sudo tee /etc/apt/sources.list.d/docker.sources <<EOF
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc

Install and start Docker:

```bash
sudo apt update
sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
sudo systemctl enable --now docker
sudo docker --version
sudo docker compose version
sudo systemctl status docker --no-pager
```

Optional: add your Linux user to the Docker group:

```bash
sudo usermod -aG docker "$USER"
```

Log out and back in. Docker group membership is effectively root-level access, so only trusted administrators should receive it.

## 3. Copy the Metabase folder to the VM

From Windows PowerShell, from the parent folder containing `metabase`:

```powershell
scp -r .\metabase <LINUX_USER>@<VM_EXTERNAL_IP>:/home/<LINUX_USER>/
```

Alternatively clone the repository and enter its `metabase` directory. Do not copy the service-account JSON key into Git.

## 4. Configure environment variables

Inside the `metabase` folder:

```bash
cp .env.example .env
openssl rand -base64 36
openssl rand -base64 32
nano .env
```

Set the generated values:

```dotenv
MB_DB_DBNAME=metabaseappdb
MB_DB_USER=metabase
MB_DB_PASS=PASTE_A_UNIQUE_LONG_RANDOM_PASSWORD
MB_ENCRYPTION_SECRET_KEY=PASTE_THE_GENERATED_ENCRYPTION_KEY
```

Save and restrict access:

```bash
chmod 600 .env
```

Keep the encryption key stable and backed up securely. Losing or changing it can prevent Metabase from decrypting stored encrypted settings. Never commit `.env`.

## 5. Validate and start the containers

The supplied Compose file runs Metabase and PostgreSQL. PostgreSQL stores Metabase users, dashboards, questions and settings; it is not the e-commerce warehouse. PostgreSQL is not published on a host port. Its data persists in the named volume `metabase_postgres_data`.

```bash
docker compose config
docker compose pull
docker compose up -d
docker compose ps
docker compose logs -f metabase
```

Wait for startup. Open `http://<VM_EXTERNAL_IP>:3000` only if the cloud firewall restricts access to trusted IPs.

For safer initial access, bind the port to `127.0.0.1:3000:3000` in Compose, recreate the service, then create an SSH tunnel:

```bash
ssh -L 3000:127.0.0.1:3000 <LINUX_USER>@<VM_EXTERNAL_IP>
```

Open `http://localhost:3000` locally.

## 6. Useful commands

```bash
docker compose ps
docker compose logs --tail=200 metabase
docker compose logs --tail=100 postgres
docker compose up -d
docker compose down
docker compose config
sudo ss -lntp | grep 3000
df -h
```

`docker compose down` keeps named volumes. Do not use `docker compose down -v` unless you intentionally want to delete the PostgreSQL data volume.

## 7. Security checklist

- [ ] SSH restricted to administrators.
- [ ] TCP 3000 not open to the whole internet.
- [ ] HTTPS configured before public production use.
- [ ] `.env` contains strong unique secrets and has mode `600`.
- [ ] JSON key is outside the repository.
- [ ] Ubuntu and Docker receive security updates.
- [ ] PostgreSQL volume is backed up.

## Official references

- [Docker Engine installation on Ubuntu](https://docs.docker.com/engine/install/ubuntu/)
- [Docker Compose plugin installation](https://docs.docker.com/compose/install/linux/)
- [Docker Compose CLI reference](https://docs.docker.com/reference/cli/docker/compose/)
