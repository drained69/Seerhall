#!/usr/bin/env bash
# Runs Seerhall's Gno unit tests and lint against gnolang/gno at the commit
# mainnet and Onyx run, and checks every import against Onyx's genesis
# package list (scripts/deploy.sh re-checks them on the target chain).
#   tests/unit.sh [path/to/gno]   (default .work/gno from scripts/setup.sh)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GNO="$(cd "${1:-$ROOT/.work/gno}" && pwd)"
GNOBIN="${GNOBIN:-$ROOT/.work/bin/gno}"
[ -x "$GNOBIN" ] || GNOBIN="go run $GNO/gnovm/cmd/gno"

echo "== imports must exist on chain (gno/onyx-packages.txt)"
bad=0
# import lines only: `"pkg"` or `name "pkg"` alone on a line, or `import "pkg"`
for imp in $(grep -rhE '^[[:space:]]*(import[[:space:]]+)?([A-Za-z_][A-Za-z0-9_]*[[:space:]]+)?"gno\.land/[^"]+"[[:space:]]*$' "$ROOT/gno" --include='*.gno' |
  grep -oE '"gno\.land/[^"]+"' | tr -d '"' | sort -u); do
  case "$imp" in gno.land/p/seerhall/*|gno.land/r/seerhall/*) continue ;; esac
  grep -qx "$imp" "$ROOT/gno/onyx-packages.txt" || { echo "   not on Onyx: $imp"; bad=1; }
done
[ "$bad" = 0 ] && echo "   ok"
[ "$bad" = 0 ] || exit 1

"$ROOT/gno/sync.sh" "$GNO"
trap 'rm -rf "$GNO/examples/gno.land/p/seerhall" "$GNO/examples/gno.land/r/seerhall"' EXIT
cd "$GNO/examples"
echo "== gno lint"
$GNOBIN lint ./gno.land/p/seerhall/... ./gno.land/r/seerhall/...
echo "== gno test"
$GNOBIN test -v ./gno.land/p/seerhall/... ./gno.land/r/seerhall/... 2>&1 | grep -E '^(--- |ok|FAIL|panic)' | grep -v -- '--- GAS'
echo "== all unit tests passed"
