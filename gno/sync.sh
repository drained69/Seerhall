#!/usr/bin/env bash
# Copies Seerhall's packages into a gno checkout's examples tree so they can
# be tested with `gno test` and loaded at genesis by a local node.
#   gno/sync.sh /path/to/gno
set -euo pipefail
GNO="${1:?usage: gno/sync.sh /path/to/gno}"
HERE="$(cd "$(dirname "$0")" && pwd)"
for kind in p r; do
  [ -d "$HERE/$kind/seerhall" ] || continue
  rm -rf "$GNO/examples/gno.land/$kind/seerhall"
  cp -r "$HERE/$kind/seerhall" "$GNO/examples/gno.land/$kind/seerhall"
done
