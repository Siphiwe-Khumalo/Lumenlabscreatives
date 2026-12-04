#!/usr/bin/env bash
# Runs pingod locally. Reads .env (copy from .env.example); generates a throwaway pepper if unset.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
set -a; [ -f "$ROOT/.env" ] && . "$ROOT/.env"; set +a
if [ -z "${PINGO_PASSWORD_PEPPER:-}" ]; then
  PEPPER_FILE="$ROOT/.devdata/pepper"; mkdir -p "$ROOT/.devdata"
  [ -f "$PEPPER_FILE" ] || head -c 32 /dev/urandom | base64 > "$PEPPER_FILE"
  export PINGO_PASSWORD_PEPPER="$(cat "$PEPPER_FILE")"
fi
export PINGO_DATABASE_URL="${PINGO_DATABASE_URL:-postgres://pingo:pingo_dev_password@127.0.0.1:5432/pingo?sslmode=disable}"
export PINGO_AUTO_MIGRATE="${PINGO_AUTO_MIGRATE:-true}"
export PINGO_ALLOWED_ORIGINS="${PINGO_ALLOWED_ORIGINS:-http://localhost:5000}"
cd "$ROOT/server" && exec go run ./cmd/pingod "$@"
