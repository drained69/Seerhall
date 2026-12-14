#!/usr/bin/env bash
# Clones gnolang/gno at the commit gno.land mainnet and the Onyx testnet run
# (gno/GNO_COMMIT, v1.8.1)
# into .work/gno and builds gno, gnoland, gnokey, gnoweb and gpao into
# .work/bin. Needs Go 1.25.9 or newer (or Go 1.21+, which fetches it) and a C
# compiler (gnoland and gpao use cgo).
#   scripts/setup.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
COMMIT="$(cat "$ROOT/gno/GNO_COMMIT")"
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
echo "== building gno tools at ${COMMIT:0:9} (v1.8.1, as on mainnet and Onyx)"
# gnoland and gpao use a C database library whose compiler warnings are
# noise; the build log is kept in .work/build.log and shown on failure.
build() { # <dir> <package> <binary>
  (cd "$1" && go build -o "$BIN/$3" "$2") >>"$ROOT/.work/build.log" 2>&1 ||
    { tail -30 "$ROOT/.work/build.log"; echo "error: building $3 failed" >&2; exit 1; }
}
: >"$ROOT/.work/build.log"
build "$GNO" ./gnovm/cmd/gno gno
for c in gnoland gnokey gnoweb; do build "$GNO/gno.land" "./cmd/$c" "$c"; done
build "$GNO/contribs/gpao" . gpao # the package-approval oracle, for e2e.sh
for c in gno gnoland gnokey gnoweb gpao; do [ -x "$BIN/$c" ] || { echo "error: $BIN/$c missing" >&2; exit 1; }; done
echo "== ready: $BIN"
