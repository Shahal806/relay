#!/usr/bin/env bash
# Start disposable localhost services for the Flutter integration test.
set -euo pipefail
test -f build/web/main.dart.js
export WRANGLER_SEND_METRICS=false
export NODE_PATH="$(node -p "require('node:path').resolve('worker/node_modules')")"
if [[ $1 == emulator-* ]]; then
  adb reverse tcp:9812 tcp:9812
  adb reverse tcp:8787 tcp:8787
fi
logs=$(mktemp -d)
(cd worker && exec node node_modules/wrangler/bin/wrangler.js dev --local --port 8787 --ip 127.0.0.1) > "$logs/server" 2>&1 &
worker=$!
trap 'kill "$worker" ${peer:-} 2>/dev/null || true' EXIT
for attempt in {1..45}; do
  if curl -fsS http://127.0.0.1:8787/ > /dev/null 2>&1; then break; fi
  sleep 1
done
curl -fsS http://127.0.0.1:8787/ > /dev/null || { tail "$logs/server"; exit 1; }
node tool/peer.cjs > "$logs/peer" 2>&1 &
peer=$!
for attempt in {1..25}; do
  if grep -q 'Browser peer listening' "$logs/peer"; then break; fi
  sleep 1
done
grep 'Browser peer listening' "$logs/peer" || { tail "$logs/peer"; exit 1; }
if ! flutter test integration_test/interoperability_test.dart -d "$1" --reporter expanded; then
  tail -20 "$logs/peer"
  exit 1
fi
wait "$peer"
cat "$logs/peer"
