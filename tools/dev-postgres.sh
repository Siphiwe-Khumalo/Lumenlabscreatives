#!/usr/bin/env bash
# Starts a local PostgreSQL 16 for development WITHOUT Docker (use infra/compose.yaml if Docker is available).
# Data lives in .devdata/postgres (git-ignored). Usage: tools/dev-postgres.sh [start|stop|status]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PGBIN="${PGBIN:-/usr/lib/postgresql/16/bin}"
DATA="$ROOT/.devdata/postgres"
PORT="${PINGO_DEV_PG_PORT:-5432}"
as_pg() { if [ "$(id -u)" = 0 ]; then su postgres -s /bin/bash -c "$*"; else bash -c "$*"; fi; }
case "${1:-start}" in
  start)
    mkdir -p "$ROOT/.devdata"
    if [ ! -d "$DATA" ]; then
      mkdir -p "$DATA"; [ "$(id -u)" = 0 ] && chown postgres "$DATA" "$ROOT/.devdata"
      as_pg "$PGBIN/initdb -D $DATA -A scram-sha-256 -U postgres --pwfile=<(echo postgres)" >/dev/null
    fi
    as_pg "$PGBIN/pg_ctl -D $DATA -o '-p $PORT -k /tmp' -l $DATA/server.log -w start" >/dev/null || true
    export PGPASSWORD=postgres
    psql -h 127.0.0.1 -p "$PORT" -U postgres -tAc "SELECT 1 FROM pg_roles WHERE rolname='pingo'" | grep -q 1 || \
      psql -h 127.0.0.1 -p "$PORT" -U postgres -qc "CREATE ROLE pingo LOGIN CREATEDB PASSWORD 'pingo_dev_password'"
    psql -h 127.0.0.1 -p "$PORT" -U postgres -tAc "SELECT 1 FROM pg_database WHERE datname='pingo'" | grep -q 1 || \
      psql -h 127.0.0.1 -p "$PORT" -U postgres -qc "CREATE DATABASE pingo OWNER pingo"
    echo "PostgreSQL running: postgres://pingo:pingo_dev_password@127.0.0.1:$PORT/pingo?sslmode=disable" ;;
  stop) as_pg "$PGBIN/pg_ctl -D $DATA -m fast stop" ;;
  status) as_pg "$PGBIN/pg_ctl -D $DATA status" ;;
esac
