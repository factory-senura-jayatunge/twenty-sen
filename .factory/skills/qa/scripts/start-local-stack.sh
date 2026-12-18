#!/usr/bin/env bash
# Builds and serves the Twenty stack from the current checkout for QA, mirroring
# ci-e2e-main.yaml: the server serves the built front on http://localhost:3000.
#   prepare  env files, builds, seeded database reset (blocking, ~10-20 min cold)
#   serve    starts server + worker, waits for /healthz, then stays in the foreground
# Needs Postgres (postgres/postgres) on 5432 and Redis on 6379.
set -euo pipefail

ROOT="$(git rev-parse --show-toplevel)"
LOG_DIR="${QA_LOG_DIR:-/tmp/qa-stack}"
HEALTH_URL="http://localhost:3000/healthz"
SERVER_ENV="packages/twenty-server/.env"
E2E_ENV="packages/twenty-server/.env.e2e-testing-server"
cd "$ROOT"
mkdir -p "$LOG_DIR"

ensure_services() {
  if ! PGPASSWORD=postgres psql -h localhost -U postgres -d postgres -c 'SELECT 1' >/dev/null 2>&1; then
    echo "Postgres is not reachable on localhost:5432." >&2
    echo "Start Postgres and Redis, e.g. docker compose -f packages/twenty-docker/docker-compose.dev.yml up -d db redis" >&2
    exit 1
  fi
  for db in default test; do
    PGPASSWORD=postgres psql -h localhost -U postgres -d postgres -tc "SELECT 1 FROM pg_database WHERE datname='$db'" | grep -q 1 \
      || PGPASSWORD=postgres psql -h localhost -U postgres -d postgres -c "CREATE DATABASE \"$db\";"
  done
}

ensure_env() {
  [ -f packages/twenty-front/.env ] || cp packages/twenty-front/.env.example packages/twenty-front/.env
  if [ -f "$SERVER_ENV" ] && ! cmp -s "$SERVER_ENV" "$E2E_ENV"; then
    # A developer's own server .env usually points FRONTEND_URL at :3001, which breaks the single-origin cookie setup.
    if [ -z "${CI:-}" ] && [ -z "${QA_ALLOW_ENV_RESET:-}" ]; then
      echo "$SERVER_ENV differs from $E2E_ENV. Re-run with QA_ALLOW_ENV_RESET=1 to back it up to $SERVER_ENV.qa-backup and replace it." >&2
      exit 1
    fi
    cp "$SERVER_ENV" "$SERVER_ENV.qa-backup"
    echo "Backed up $SERVER_ENV to $SERVER_ENV.qa-backup; restore it with: mv $SERVER_ENV.qa-backup $SERVER_ENV"
  fi
  cp "$E2E_ENV" "$SERVER_ENV"
}

prepare() {
  ensure_env
  ensure_services
  npx nx build twenty-shared
  NODE_ENV=production npx nx build twenty-front
  npx nx build twenty-server
  if [ -z "${QA_SKIP_DB_RESET:-}" ]; then
    npx nx run twenty-server:database:reset
  fi
  rm -rf packages/twenty-server/dist/front
  cp -r packages/twenty-front/build packages/twenty-server/dist/front
}

serve() {
  if curl -sf "$HEALTH_URL" >/dev/null 2>&1; then
    echo "A server is already answering on :3000; reusing it. Stop it first if it was built from different code." >&2
    exit 0
  fi
  # Job control puts each background job in its own process group, so cleanup reaches nx's child node processes.
  set -m
  npx nx run twenty-server:start:ci >"$LOG_DIR/server.log" 2>&1 &
  SERVER_PID=$!
  trap 'kill -- "-$SERVER_PID" ${WORKER_PID:+"-$WORKER_PID"} 2>/dev/null || true' EXIT INT TERM
  timeout 300 bash -c "until curl -sf $HEALTH_URL >/dev/null; do sleep 2; done" || {
    echo "Server did not become healthy; last log lines:" >&2
    tail -n 50 "$LOG_DIR/server.log" >&2
    exit 1
  }
  npx nx run twenty-server:worker >"$LOG_DIR/worker.log" 2>&1 &
  WORKER_PID=$!
  echo "READY http://localhost:3000 (logs in $LOG_DIR)"
  wait "$SERVER_PID"
}

case "${1:-}" in
  prepare) prepare ;;
  serve) serve ;;
  *) echo "usage: $0 prepare|serve" >&2; exit 2 ;;
esac
