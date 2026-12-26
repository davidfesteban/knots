#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
temp="$(mktemp -d)"
container=""
mock=""
cleanup() {
  if [[ -n "$mock" ]]; then kill "$mock" 2>/dev/null || true; fi
  if [[ -n "$container" ]]; then docker rm -f "$container" >/dev/null; fi
  rm -rf "$temp"
}
trap cleanup EXIT
swiftc Knots/Prose.swift Knots/NotePart.swift Knots/Sheet.swift Knots/Document.swift Knots/Storage.swift Knots/Intelligence.swift Knots/Library.swift Tests/Smoke.swift -o "$temp/check"
unset KNOTS_TEST_MODEL
if [[ "${1:-}" == "--docker" ]]; then
  swiftc Knots/LocalMCP.swift Tests/LocalBridge.swift -o "$temp/bridge"
  node Tests/local-mcp.mjs "$temp/bridge"
  node Tests/model.mjs "$temp/model" &
  mock=$!
  docker build -t knots:local .
  openssl rand -hex 32 > "$temp/token"
  container="$(docker run --read-only -d -p 127.0.0.1::8080 --tmpfs /db:uid=1000,gid=1000,mode=0700 -v "$temp/token:/run/secrets/knots_token:ro" knots:local)"
  export KNOTS_TEST_BASE="http://$(docker port "$container" 8080/tcp)"
  curl -fsS --retry 8 --retry-all-errors --retry-delay 1 "$KNOTS_TEST_BASE/health"
  KNOTS_TEST_MODEL="$(cat "$temp/model")" "$temp/check" < "$temp/token"
else
  unset KNOTS_TEST_BASE
  "$temp/check"
fi
