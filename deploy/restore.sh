#!/usr/bin/env bash
# Restore from a backup:  sudo bash deploy/restore.sh backups/pingo-YYYYMMDD-HHMM.dump [backups/media-YYYYMMDD-HHMM.tgz]
set -euo pipefail
cd "$(dirname "$0")"
DUMP=$1; MEDIA=${2:-}
docker compose --env-file .env.production stop pingod
docker compose --env-file .env.production run --rm -v "$PWD/$(dirname "$DUMP"):/in:ro" backup \
  sh -c "pg_restore -h postgres -U pingo -d pingo --clean --if-exists /in/$(basename "$DUMP")"
if [ -n "$MEDIA" ]; then
  docker compose --env-file .env.production run --rm -v "$PWD/$(dirname "$MEDIA"):/in:ro" --entrypoint sh pingod \
    -c "cd /data/media && tar -xzf /in/$(basename "$MEDIA")"
fi
docker compose --env-file .env.production start pingod
