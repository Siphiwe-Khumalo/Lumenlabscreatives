#!/usr/bin/env bash
# Deploy a new server version / web build without losing data (DB, media and secrets are in
# volumes + .env.production; migrations are additive and run automatically on start).
set -euo pipefail
cd "$(dirname "$0")"
docker compose --env-file .env.production run --rm backup sh -c 'pg_dump -h postgres -U pingo -d pingo -Fc -f /backups/pre-update-$(date +%Y%m%d-%H%M).dump'
docker compose --env-file .env.production --profile calls up -d --build
docker image prune -f >/dev/null
