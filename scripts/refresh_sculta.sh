#!/usr/bin/env bash
# Re-pull the Sculta WASM engine + JS loader from upstream into ScultaPOC/Web/sculta.
# Needs only git. Pin SCULTA_REF to a tag/commit for reproducible builds.
set -euo pipefail
REF="${SCULTA_REF:-main}"
DEST="$(cd "$(dirname "$0")/.." && pwd)/ScultaPOC/Web/sculta"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

git clone --depth 1 --branch "$REF" https://github.com/wrong-nebula/sculta.git "$TMP/sculta"
rm -rf "$DEST"; mkdir -p "$DEST/lib" "$DEST/wasm"
cp "$TMP/sculta/lib/edge.mjs"      "$DEST/lib/"
cp "$TMP/sculta/wasm/sculta.wasm"  "$DEST/wasm/"
cp "$TMP/sculta/LICENSE"           "$DEST/LICENSE"
echo "Updated $DEST ($(git -C "$TMP/sculta" rev-parse --short HEAD))"
