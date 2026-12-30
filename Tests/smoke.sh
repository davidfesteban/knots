#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
temp="$(mktemp -d)"
mock=""
cleanup() {
  if [[ -n "$mock" ]]; then kill "$mock" 2>/dev/null || true; wait "$mock" 2>/dev/null || true; fi
  rm -rf "$temp"
}
trap cleanup EXIT
swiftc Knots/Documents/*.swift Knots/Library/{EditHistory,Folder,FolderSync,GroupStore,Library}.swift \
  Knots/Integrations/{SushiClient,WritingService,LocalModel}.swift Knots/Shortcuts/*.swift Tests/Smoke.swift Tests/Shortcuts.swift Tests/SyncChecks.swift Tests/InteractionChecks.swift -o "$temp/check"
node Tests/model.mjs "$temp/model" &
mock=$!
for i in {1..100}; do
  [[ -s "$temp/model" ]] && break
  sleep .05
done
KNOTS_TEST_MODEL="$(cat "$temp/model")" "$temp/check"
if [[ -n "${1:-}" ]]; then
  node Tests/local-mcp.mjs "$1"
fi
swiftc Knots/Documents/*.swift Knots/App/Theme.swift Knots/Editor/{MarkdownField,WritingDesk}.swift \
  Tests/EditorLayout.swift -o "$temp/editor-layout"
"$temp/editor-layout"
