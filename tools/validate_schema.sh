#!/usr/bin/env bash
# Extracts the SQL DDL from docs/DATABASE_DESIGN.md and loads it into a throwaway
# PostgreSQL cluster, then runs constraint smoke tests. Requires PostgreSQL 16 binaries.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PGBIN="${PGBIN:-/usr/lib/postgresql/16/bin}"
WORK="$(mktemp -d)"; chmod 777 "$WORK"
trap 'su postgres -c "$PGBIN/pg_ctl -D $WORK/data stop -m immediate" >/dev/null 2>&1 || true; rm -rf "$WORK"' EXIT
awk '/^```sql/{f=1;next}/^```/{f=0}f' "$ROOT/docs/DATABASE_DESIGN.md" > "$WORK/schema.sql"
cp "$ROOT/tools/schema_smoke_test.sql" "$WORK/"
chmod 644 "$WORK"/*.sql
run() { if [ "$(id -u)" = 0 ]; then su postgres -c "$*"; else bash -c "$*"; fi; }
run "$PGBIN/initdb -D $WORK/data -A trust -U postgres" >/dev/null
run "$PGBIN/pg_ctl -D $WORK/data -o '-k $WORK -p 54329 -c listen_addresses=' -w start" >/dev/null
run "psql -h $WORK -p 54329 -U postgres -v ON_ERROR_STOP=1 -q -f $WORK/schema.sql"
echo "schema: OK ($(grep -c 'CREATE TABLE' "$WORK/schema.sql") tables)"
run "psql -h $WORK -p 54329 -U postgres -v ON_ERROR_STOP=1 -qAt -f $WORK/schema_smoke_test.sql"
echo "constraint smoke tests: OK"
