#!/usr/bin/env bash
# Sends the current code to the server and restarts what changed.
#
#   tools/deploy.sh api    API source -> rebuild and restart the API container
#   tools/deploy.sh web    the Flutter web build (app/build/web) -> the web container
#   tools/deploy.sh all    both
#
# Needs the "jobcard-server" SSH entry. Secrets are not sent: /opt/jobcard/.env and
# /opt/jobcard/secrets/ (the push-notification key) stay as they are.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOST=jobcard-server
REMOTE=/opt/jobcard
WHAT="${1:-all}"

ssh "$HOST" "mkdir -p $REMOTE/server $REMOTE/web $REMOTE/data/files $REMOTE/migration $REMOTE/backups $REMOTE/secrets"

# The compose and nginx files are small: always keep them current.
scp -q "$ROOT/deploy/docker-compose.yml" "$ROOT/deploy/nginx.conf" "$ROOT/deploy/backup.sh" "$HOST:$REMOTE/"

if [[ "$WHAT" == "api" || "$WHAT" == "all" ]]; then
  echo "Sending the API…"
  tar -C "$ROOT/server" --exclude=node_modules --exclude=dist --exclude=data --exclude=test --exclude='.env*' -cz . |
    ssh "$HOST" "rm -rf $REMOTE/server.new && mkdir $REMOTE/server.new && tar -xz -C $REMOTE/server.new && rm -rf $REMOTE/server && mv $REMOTE/server.new $REMOTE/server"
  ssh "$HOST" "cd $REMOTE && docker compose up -d --build api && docker image prune -f >/dev/null"
fi

if [[ "$WHAT" == "web" || "$WHAT" == "all" ]]; then
  if [[ -f "$ROOT/app/build/web/index.html" ]]; then
    echo "Sending the web portal…"
    tar -C "$ROOT/app/build/web" -cz . |
      ssh "$HOST" "rm -rf $REMOTE/web.new && mkdir $REMOTE/web.new && tar -xz -C $REMOTE/web.new && rm -rf $REMOTE/web.old && mv $REMOTE/web $REMOTE/web.old && mv $REMOTE/web.new $REMOTE/web && rm -rf $REMOTE/web.old"
  else
    echo "No web build found (run in Git Bash: cd app && MSYS_NO_PATHCONV=1 flutter build web --release --base-href /jobcard/)"
  fi
  # The web folder was replaced, so nginx must pick up the new mount.
  ssh "$HOST" "cd $REMOTE && docker compose up -d web && docker compose restart web >/dev/null"
fi

# Start anything that is not running yet (for example a newly added service).
ssh "$HOST" "cd $REMOTE && docker compose up -d && docker compose ps --format 'table {{.Name}}\t{{.Status}}'"
