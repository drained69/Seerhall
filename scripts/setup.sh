#!/usr/bin/env bash
# Clones gnolang/gno at the commit the Onyx testnet runs (gno/ONYX_COMMIT)
# into .work/gno and builds gno, gnoland, gnokey and gnoweb into .work/bin.
#   scripts/setup.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
COMMIT="$(cat "$ROOT/gno/ONYX_COMMIT")"
GNO="$ROOT/.work/gno"
BIN="$ROOT/.work/bin"
if [ ! -d "$GNO/.git" ]; then
  mkdir -p "$ROOT/.work"
  git clone --filter=blob:none https://github.com/gnolang/gno "$GNO"
fi
git -C "$GNO" fetch -q --depth 1 origin "$COMMIT" 2>/dev/null || true
git -C "$GNO" checkout -q --force "$COMMIT"
git -C "$GNO" clean -fdq examples
mkdir -p "$BIN"
echo "== building gno tools at ${COMMIT:0:9} (Onyx v1.8.1-rc.1)"
(cd "$GNO" && go build -o "$BIN/gno" ./gnovm/cmd/gno)
(cd "$GNO/gno.land" && for c in gnoland gnokey gnoweb; do go build -o "$BIN/$c" "./cmd/$c"; done) 2>&1 |
  grep -vE 'warning|note:|mdb|cgo|In file|from /|At top|^\s*[0-9]* \||^\s*\||^#' || true
echo "== ready: $BIN"
