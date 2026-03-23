#!/usr/bin/env bash
set -euo pipefail

ACTION="${1:-}"

STACK_NAME="zbx70"
NETWORK_NAME="${STACK_NAME}-net"

DB_CONTAINER="${STACK_NAME}-postgres"
SERVER_CONTAINER="${STACK_NAME}-server"
WEB_CONTAINER="${STACK_NAME}-web"

DB_VOLUME="${STACK_NAME}-pgdata"

POSTGRES_DB="zabbix"
POSTGRES_USER="zabbix"
POSTGRES_PASSWORD="ZabbixDbPass_123!"

ZBX_TAG="alpine-7.0-latest"
PG_TAG="16-alpine"
TZ_VALUE="UTC"

usage() {
  cat <<EOF
Usage:
  $0 install
  $0 status
  $0 testapi
  $0 remove
  $0 remove --with-data

Commands:
  install           Start Zabbix 7.0 stack
  status            Show stack status
  testapi           Run a local API version test
  remove            Remove containers and network, keep DB data
  remove --with-data
                    Remove containers, network, and DB data volume
EOF
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "ERROR: required command not found: $1"
    exit 1
  }
}

check_docker() {
  docker version >/dev/null 2>&1 || {
    echo "ERROR: Docker is not available for this user."
    exit 1
  }
}

get_host_ip() {
  hostname -I | awk '{print $1}'
}

container_exists() {
  local name="$1"
  docker ps -a --format '{{.Names}}' | grep -qx "$name"
}

wait_for_postgres() {
  local i
  for i in $(seq 1 90); do
    if docker exec "${DB_CONTAINER}" pg_isready -U "${POSTGRES_USER}" -d "${POSTGRES_DB}" >/dev/null 2>&1; then
      echo "PostgreSQL is ready."
      return 0
    fi
    sleep 2
  done
  echo "ERROR: PostgreSQL did not become ready in time."
  docker logs "${DB_CONTAINER}" || true
  exit 1
}

wait_for_web() {
  local i
  for i in $(seq 1 120); do
    if curl -fsS "http://127.0.0.1:8080/" >/dev/null 2>&1; then
      echo "Zabbix web UI is reachable."
      return 0
    fi
    sleep 5
  done
  echo "ERROR: Zabbix web UI did not become ready in time."
  echo
  echo "--- PostgreSQL logs ---"
  docker logs "${DB_CONTAINER}" || true
  echo
  echo "--- Zabbix server logs ---"
  docker logs "${SERVER_CONTAINER}" || true
  echo
  echo "--- Zabbix web logs ---"
  docker logs "${WEB_CONTAINER}" || true
  exit 1
}

check_port_free() {
  local port="$1"
  if ss -ltn "( sport = :${port} )" | grep -q ":${port}"; then
    echo "ERROR: TCP port ${port} is already in use on this host."
    exit 1
  fi
}

install_stack() {
  require_cmd docker
  require_cmd curl
  require_cmd ss
  check_docker

  echo "[1/10] Pre-checking ports..."
  check_port_free 8080
  check_port_free 10051

  echo "[2/10] Pulling images..."
  docker pull "postgres:${PG_TAG}" >/dev/null
  docker pull "zabbix/zabbix-server-pgsql:${ZBX_TAG}" >/dev/null
  docker pull "zabbix/zabbix-web-nginx-pgsql:${ZBX_TAG}" >/dev/null

  echo "[3/10] Creating dedicated Docker network if needed..."
  docker network inspect "${NETWORK_NAME}" >/dev/null 2>&1 || docker network create "${NETWORK_NAME}" >/dev/null

  echo "[4/10] Creating Docker volume if needed..."
  docker volume inspect "${DB_VOLUME}" >/dev/null 2>&1 || docker volume create "${DB_VOLUME}" >/dev/null

  echo "[5/10] Removing old stack containers if they exist..."
  for c in "${WEB_CONTAINER}" "${SERVER_CONTAINER}" "${DB_CONTAINER}"; do
    if container_exists "${c}"; then
      docker rm -f "${c}" >/dev/null
    fi
  done

  echo "[6/10] Starting PostgreSQL..."
  docker run -d \
    --name "${DB_CONTAINER}" \
    --network "${NETWORK_NAME}" \
    --restart unless-stopped \
    -e POSTGRES_DB="${POSTGRES_DB}" \
    -e POSTGRES_USER="${POSTGRES_USER}" \
    -e POSTGRES_PASSWORD="${POSTGRES_PASSWORD}" \
    -v "${DB_VOLUME}:/var/lib/postgresql/data" \
    "postgres:${PG_TAG}" >/dev/null

  echo "[7/10] Waiting for PostgreSQL..."
  wait_for_postgres

  echo "[8/10] Starting Zabbix server..."
  docker run -d \
    --name "${SERVER_CONTAINER}" \
    --network "${NETWORK_NAME}" \
    --restart unless-stopped \
    -e DB_SERVER_HOST="${DB_CONTAINER}" \
    -e POSTGRES_DB="${POSTGRES_DB}" \
    -e POSTGRES_USER="${POSTGRES_USER}" \
    -e POSTGRES_PASSWORD="${POSTGRES_PASSWORD}" \
    -p 10051:10051 \
    "zabbix/zabbix-server-pgsql:${ZBX_TAG}" >/dev/null

  echo "[9/10] Starting Zabbix web frontend..."
  docker run -d \
    --name "${WEB_CONTAINER}" \
    --network "${NETWORK_NAME}" \
    --restart unless-stopped \
    -e ZBX_SERVER_HOST="${SERVER_CONTAINER}" \
    -e DB_SERVER_HOST="${DB_CONTAINER}" \
    -e POSTGRES_DB="${POSTGRES_DB}" \
    -e POSTGRES_USER="${POSTGRES_USER}" \
    -e POSTGRES_PASSWORD="${POSTGRES_PASSWORD}" \
    -e PHP_TZ="${TZ_VALUE}" \
    -p 8080:8080 \
    "zabbix/zabbix-web-nginx-pgsql:${ZBX_TAG}" >/dev/null

  echo "[10/10] Waiting for web UI..."
  wait_for_web

  HOST_IP="$(get_host_ip)"

  echo
  echo "========================================"
  echo "Zabbix 7.0 is running"
  echo "========================================"
  echo "UI URL:  http://${HOST_IP}:8080/"
  echo "API URL: http://${HOST_IP}:8080/api_jsonrpc.php"
  echo
  echo "Zabbix login:"
  echo "  Username: Admin"
  echo "  Password: zabbix"
  echo
  echo "Database:"
  echo "  Name:     ${POSTGRES_DB}"
  echo "  User:     ${POSTGRES_USER}"
  echo "  Password: ${POSTGRES_PASSWORD}"
  echo
  echo "If UFW is enabled, allow remote access with:"
  echo "  sudo ufw allow 8080/tcp"
  echo
  echo "Local API test:"
  echo "  $0 testapi"
  echo "========================================"
}

status_stack() {
  echo "=== Containers ==="
  docker ps -a --filter "name=^/${DB_CONTAINER}$" \
                 --filter "name=^/${SERVER_CONTAINER}$" \
                 --filter "name=^/${WEB_CONTAINER}$"
  echo
  echo "=== Network ==="
  docker network ls --filter "name=^${NETWORK_NAME}$"
  echo
  echo "=== Volume ==="
  docker volume ls --filter "name=^${DB_VOLUME}$"
  echo
  echo "=== Published ports ==="
  ss -ltnp | grep -E ':8080|:10051' || true
  echo
  HOST_IP="$(get_host_ip)"
  echo "UI:  http://${HOST_IP}:8080/"
  echo "API: http://${HOST_IP}:8080/api_jsonrpc.php"
}

test_api() {
  curl -s \
    -H 'Content-Type: application/json-rpc' \
    -d '{"jsonrpc":"2.0","method":"apiinfo.version","params":{},"id":1}' \
    http://127.0.0.1:8080/api_jsonrpc.php
  echo
}

remove_stack() {
  local remove_data="${1:-false}"

  echo "[1/3] Removing containers..."
  for c in "${WEB_CONTAINER}" "${SERVER_CONTAINER}" "${DB_CONTAINER}"; do
    if container_exists "${c}"; then
      docker rm -f "${c}" >/dev/null
      echo "Removed container: ${c}"
    fi
  done

  echo "[2/3] Removing network..."
  if docker network inspect "${NETWORK_NAME}" >/dev/null 2>&1; then
    docker network rm "${NETWORK_NAME}" >/dev/null || true
    echo "Removed network: ${NETWORK_NAME}"
  fi

  echo "[3/3] Removing volume..."
  if [ "${remove_data}" = "true" ]; then
    if docker volume inspect "${DB_VOLUME}" >/dev/null 2>&1; then
      docker volume rm "${DB_VOLUME}" >/dev/null || true
      echo "Removed volume: ${DB_VOLUME}"
    fi
  else
    echo "Kept volume: ${DB_VOLUME}"
  fi

  echo "Done."
}

case "${ACTION}" in
  install)
    install_stack
    ;;
  status)
    status_stack
    ;;
  testapi)
    test_api
    ;;
  remove)
    if [ "${2:-}" = "--with-data" ]; then
      remove_stack true
    else
      remove_stack false
    fi
    ;;
  *)
    usage
    exit 1
    ;;
esac