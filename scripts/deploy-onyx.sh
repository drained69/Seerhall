#!/usr/bin/env bash
# Deploys the Covenant policy library, kill switch and example policy to the
# Gno.land Onyx testnet under YOUR namespace.
#
#   NS=<your username or g1 address> KEY=<gnokey key name> scripts/deploy-onyx.sh
#   DRY_RUN=1 NS=<ns> scripts/deploy-onyx.sh   # only write the rewritten packages
#
# Onyx runs mainnet's code, which does not include the Covenant keeper
# hooks (that is the upstream proposal). What this deploys is live and
# useful today:
#   - p/$NS/covenant/v0             the policy library
#   - r/$NS/covenant/killswitch     master-only pause switch
#   - r/$NS/covenant/foo20guard     example policy, rendered on gnoweb
# Wallets and agents can evaluate any deployed policy before signing with
# scripts/preflight.sh, and the same realms are enforced by the chain on a
# node running the patch.
set -euo pipefail

NS="${NS:?set NS to your namespace (registered username or g1 address)}"
DRY_RUN="${DRY_RUN:-}"
[ -n "$DRY_RUN" ] || KEY="${KEY:?set KEY to your gnokey key name}"
REMOTE="${REMOTE:-https://rpc.onyx.testnets.gno.land:443}"
CHAINID="${CHAINID:-onyx-1}"
GAS_FEE="${GAS_FEE:-10000000ugnot}"
GAS_WANTED="${GAS_WANTED:-50000000}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/src/examples/gno.land"
OUT="${OUT:-$(mktemp -d)}"

rewrite() { # copy a package and point its own + sibling import paths at $NS
  local from="$1" to="$2"
  mkdir -p "$OUT/$to"
  for f in "$SRC/$from"/*; do
    case "$f" in *_test.gno) continue ;; esac
    sed -e "s#gno.land/p/demo/covenant/v0#gno.land/p/$NS/covenant/v0#g" \
        -e "s#gno.land/r/demo/covenant/#gno.land/r/$NS/covenant/#g" \
        "$f" > "$OUT/$to/$(basename "$f")"
  done
}

deploy() {
  local dir="$1" path="$2"
  echo "== deploying $path"
  gnokey maketx addpkg -pkgdir "$OUT/$dir" -pkgpath "$path" \
    -gas-fee "$GAS_FEE" -gas-wanted "$GAS_WANTED" \
    -broadcast -chainid "$CHAINID" -remote "$REMOTE" "$KEY"
}

rewrite p/demo/covenant/v0 lib
rewrite r/demo/covenant/killswitch killswitch
rewrite r/demo/covenant/foo20guard foo20guard

if [ -n "$DRY_RUN" ]; then
  echo "rewritten packages in $OUT (dry run, nothing deployed)"
  exit 0
fi

# Everything the packages import from outside Covenant must already be on
# the target chain.
for dep in gno.land/p/nt/avl/v0 gno.land/r/demo/defi/foo20; do
  if ! gnokey query --remote "$REMOTE" vm/qfile --data "$dep" >/dev/null 2>&1; then
    echo "error: dependency $dep is not deployed on $REMOTE" >&2
    exit 1
  fi
done

deploy lib "gno.land/p/$NS/covenant/v0"
deploy killswitch "gno.land/r/$NS/covenant/killswitch"
deploy foo20guard "gno.land/r/$NS/covenant/foo20guard"

echo
echo "Live:"
echo "  https://gno.land/r/$NS/covenant/foo20guard  (policy, human-readable)"
echo "  https://gno.land/r/$NS/covenant/killswitch"
echo "(on Onyx, use the testnet gnoweb host shown in docs/resources/gnoland-networks.md)"
