
# 📊 Zabbix 7.0 Docker Lab Setup

This project provides a **simple, reproducible way** to run a Zabbix 7.0 server using Docker for:

* API testing
* UI exploration
* Event generation (disk monitoring, etc.)

It is designed for **lab / testing environments**, not production.

---

# 🚀 What This Setup Includes

This script deploys:

* 🗄 PostgreSQL (database)
* 🖥 Zabbix Server
* 🌐 Zabbix Web UI (Nginx)

All components run in Docker and communicate over a dedicated Docker network.

---

# 📦 Prerequisites

* Ubuntu 20.04 (or similar)
* Docker installed and working
* Internet access (to pull images)
* Port **8080** available

---

# ⚙️ Setup Instructions

## 1. Clone or copy the script

```bash
chmod +x zabbix-7-docker.sh
```

---

## 2. Install Zabbix stack

```bash
./zabbix-7-docker.sh install
```

---

## 3. Access Zabbix UI

From your browser (same machine or another machine in the same network):

```
http://<zabbix-host-ip>:8080/
```

---

## 🔐 Default Credentials

| Component | Value    |
| --------- | -------- |
| Username  | `Admin`  |
| Password  | `zabbix` |

---

## 🔗 API Endpoint

```
http://<zabbix-host-ip>:8080/api_jsonrpc.php
```

---

## 🧪 Test API (from another machine)

```bash
curl -s \
  -H 'Content-Type: application/json-rpc' \
  -d '{"jsonrpc":"2.0","method":"apiinfo.version","params":{},"id":1}' \
  http://<zabbix-host-ip>:8080/api_jsonrpc.php
```

Expected output:

```json
{"jsonrpc":"2.0","result":"7.0.x","id":1}
```

---

# 🔍 Verify Installation

Run:

```bash
./zabbix-7-docker.sh status
```

Or manually:

```bash
docker ps
curl http://127.0.0.1:8080
```

---

# 🌐 Remote Access Checklist

If accessing from another machine:

* Ensure port 8080 is open:

```bash
sudo ufw allow 8080/tcp
```

* Verify connectivity:

```bash
curl http://<zabbix-host-ip>:8080
```

---

# 🧹 Cleanup / Removal

## Remove containers only (keep DB data)

```bash
./zabbix-7-docker.sh remove
```

## Remove everything (including DB)

```bash
./zabbix-7-docker.sh remove --with-data
```

---

# 📡 Adding a Host (Agent Setup)

## On monitored machine (Ubuntu)

Install Zabbix agent:

```bash
sudo apt install zabbix-agent2 -y
```

Edit config:

```bash
sudo nano /etc/zabbix/zabbix_agent2.conf
```

Update:

```
Server=<zabbix-server-ip>
ServerActive=<zabbix-server-ip>
Hostname=my-test-host
```

Restart:

```bash
sudo systemctl restart zabbix-agent2
```

---

## In Zabbix UI

1. Go to **Data collection → Hosts**
2. Click **Create host**
3. Configure:

   * Hostname: `my-test-host`
   * IP: `<agent-ip>`
   * Port: `10050`
4. Link template:

   * `Linux by Zabbix agent`

---

# 💽 Monitor Disk Mount Point

## Create Item

* Name: `Disk Free % /`
* Type: `Zabbix agent`
* Key:

```
vfs.fs.size[/,pfree]
```

---

## Create Trigger

* Name: `Low disk space on /`
* Expression:

```
last(/my-test-host/vfs.fs.size[/,pfree])<20
```

---

# ⚠️ Generate Test Event

Fill disk temporarily:

```bash
fallocate -l 2G /tmp/testfile.img
```

Wait for Zabbix to detect.

Then clean up:

```bash
rm -f /tmp/testfile.img
```

---

# 🧠 Notes (Important)

* First startup may take **1–2 minutes**
* Zabbix initializes DB schema on first run
* Uses a **dedicated Docker network** for clean service communication
* Uses port `8080` for UI + API

---

# ⚡ Troubleshooting

## Check logs

```bash
docker logs zbx70-server
docker logs zbx70-web
docker logs zbx70-postgres
```

---

## Port already in use

```bash
ss -ltnp | grep 8080
```

---

## Cannot access from another machine

* Check firewall (`ufw`)
* Check host IP
* Check network connectivity

---

# 📌 Summary

This setup gives you:

* A fully working **Zabbix 7.0 environment**
* API access for testing
* UI for configuration
* Ability to generate real monitoring events
