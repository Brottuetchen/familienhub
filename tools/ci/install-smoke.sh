#!/usr/bin/env bash
# Installs Familienhub the way the README says, with the real docker-compose.yml, and uses it once.
#   install-smoke.sh <image tag>              fresh installation
#   install-smoke.sh <image tag> <old tag>    installs the old version, adds data, then updates
set -euo pipefail
NEW=$1 OLD=${2:-}
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
DIR=$(mktemp -d)
cp "$ROOT/docker-compose.yml" "$DIR/" && cd "$DIR"
export COMPOSE_PROJECT_NAME=fh-smoke PORT=${PORT:-18000}
URL=http://localhost:$PORT
PW="smoke-$RANDOM-$RANDOM"

cleanup() {
  rc=$?
  [ $rc -eq 0 ] || docker compose logs --tail 80 familienhub || true
  docker compose down -v >/dev/null 2>&1 || true
  rm -rf "$DIR"
  exit $rc
}
trap cleanup EXIT

start() {
  export FAMILIENHUB_VERSION=$1
  docker compose up -d --quiet-pull
  for _ in $(seq 90); do
    if curl -fsS "$URL/api/health" 2>/dev/null; then echo; return 0; fi
    sleep 2
  done
  echo "The hub ($1) did not answer within 3 minutes"; return 1
}

# api <method> <path> [json]; uses $TOKEN when set
api() {
  curl -fsS -X "$1" "$URL$2" -H 'Content-Type: application/json' \
    ${TOKEN:+-H "Authorization: Bearer $TOKEN"} ${3:+-d "$3"}
}
field() { python3 -c "import json,sys; print(json.load(sys.stdin)[sys.argv[1]])" "$1"; }

echo "== Start ${OLD:-$NEW}"
start "${OLD:-$NEW}"
curl -fsS "$URL/" | grep -qi '<html'
[ "$(api GET /api/setup/status | field needs_setup)" = True ]
TOKEN=$(api POST /api/setup/admin "{\"username\":\"mia\",\"email\":\"mia@example.org\",\"password\":\"$PW\"}" | field access_token)
api POST /api/shopping '{"item":"Smoke test milk"}' >/dev/null

if [ -n "$OLD" ]; then
  echo "== Update $OLD -> $NEW"
  start "$NEW"
else
  echo "== Restart"
  docker compose up -d --force-recreate familienhub
  start "$NEW"
fi
TOKEN=
TOKEN=$(api POST /api/auth/login "{\"username\":\"mia\",\"password\":\"$PW\"}" | field access_token)
api GET /api/shopping | grep -q 'Smoke test milk'
api GET /api/today >/dev/null
api GET /api/modules >/dev/null
docker compose exec -T familienhub python -m scripts.reset_password mia | grep -Eq '[A-Z2-9]{4}-[A-Z2-9]{4}-[A-Z2-9]{4}'
if docker compose logs familienhub | grep -E 'Traceback|CRITICAL'; then echo "Errors in the log"; exit 1; fi
echo "== Web app files"
unreadable=$(docker compose exec -T familienhub find /app/public ! -readable 2>/dev/null || true)
[ -z "$unreadable" ] || { echo "The hub cannot read:"; echo "$unreadable" | head; exit 1; }
font=$(docker compose exec -T familienhub find /app/public/assets/fonts/fallback/notocoloremoji -name '*.woff2' -print -quit)
[ -n "$font" ] || { echo "The emoji font is missing"; exit 1; }
curl -fsS -o /dev/null "$URL${font#/app/public}"
echo "== OK"
