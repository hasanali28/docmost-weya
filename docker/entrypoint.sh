#!/bin/sh

set -euo pipefail

log() {
  printf '%s %s\n' "[docmost]" "$*"
}

if [ "${DOCMOST_STORAGE_SETUP:-1}" = "1" ]; then
  STORAGE_DIR="/app/data/storage"
  if [ ! -d "$STORAGE_DIR" ]; then
    log "creating storage directory at $STORAGE_DIR"
    mkdir -p "$STORAGE_DIR"
  fi
fi

if [ "${DOCMOST_RUN_MIGRATIONS:-1}" = "1" ]; then
  log "running database migrations"
  pnpm --filter ./apps/server run migration:latest
else
  log "skipping database migrations"
fi

log "starting Docmost application"
exec pnpm start

