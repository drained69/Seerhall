#!/usr/bin/env bash
# Deploys Seerhall to a gno.land chain (default: gno.land mainnet,
# gnoland-1) under
# your namespace:
#
#   gno.land/p/<NS>/seerhall/score    scoring, levels, gnome avatars
#   gno.land/r/<NS>/seerhall/hall     the game (you become its admin)
#
#   NS=<your username or g1 address> KEY=<gnokey key name> scripts/deploy.sh
#
# Optional: REMOTE, CHAINID, GAS_FEE, GAS_WANTED, GNOKEY_HOME,
# PASSWORD (read the key password from this variable instead of a prompt),
# DRY_RUN=1 (only write the rewritten packages), OUT=<dir>.
#
# For the Onyx testnet: REMOTE=https://rpc.onyx.testnets.gno.land:443
# CHAINID=onyx-1.
#
# On mainnet and Onyx a deployed package is stored inert until the network's
# approval oracle (gpao) type-checks it and enables it, usually within a few
# blocks; the script waits for that.
set -euo pipefail

NS="${NS:?set NS to your namespace (registered username or your g1 address)}"
DRY_RUN="${DRY_RUN:-}"
[ -n "$DRY_RUN" ] || KEY="${KEY:?set KEY to your gnokey key name}"
REMOTE="${REMOTE:-https://rpc.gno.land:443}"
CHAINID="${CHAINID:-gnoland-1}"
GAS_FEE="${GAS_FEE:-300000ugnot}" # 0.3 GNOT: 3x the minimum price for 100M gas
GAS_WANTED="${GAS_WANTED:-100000000}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${OUT:-$(mktemp -d)}"
home=()
[ -z "${GNOKEY_HOME:-}" ] || home=(-home "$GNOKEY_HOME")

case "$NS" in
  *[!a-z0-9_]*) echo "NS must be lowercase letters, digits or _ (a username or g1 address)" >&2; exit 1 ;;
esac

P_PATH="gno.land/p/$NS/seerhall/score"
R_PATH="gno.land/r/$NS/seerhall/hall"

rewrite() { # <src dir> <dst dir>: copy without tests, retarget import paths
  mkdir -p "$2"
  for f in "$1"/*; do
    case "$f" in *_test.gno) continue ;; esac
    sed -e "s#gno.land/p/seerhall/#gno.land/p/$NS/seerhall/#g" \
        -e "s#gno.land/r/seerhall/#gno.land/r/$NS/seerhall/#g" "$f" > "$2/$(basename "$f")"
  done
}
rewrite "$ROOT/gno/p/seerhall/score" "$OUT/score"
rewrite "$ROOT/gno/r/seerhall/hall" "$OUT/hall"
grep -q "module = \"$P_PATH\"" "$OUT/score/gnomod.toml"
grep -q "module = \"$R_PATH\"" "$OUT/hall/gnomod.toml"
grep -q "const pkgPath = \"$R_PATH\"" "$OUT/hall/render.gno"

if [ -n "$DRY_RUN" ]; then
  echo "rewritten packages in $OUT (dry run, nothing deployed)"
  exit 0
fi

live() { gnokey query -remote "$REMOTE" vm/qfile -data "$1" >/dev/null 2>&1; }

for dep in gno.land/p/nt/avl/v0 gno.land/p/nt/svg/v0 gno.land/p/nt/markdown/sanitize/v0 gno.land/r/sys/users; do
  live "$dep" || { echo "error: $dep is not available on $REMOTE" >&2; exit 1; }
done

deploy() { # <dir> <pkgpath>
  if live "$2"; then
    echo "== $2 is already live, skipping"
    return
  fi
  echo "== deploying $2"
  local tx=(gnokey maketx addpkg ${home[@]+"${home[@]}"} -pkgdir "$1" -pkgpath "$2"
    -gas-fee "$GAS_FEE" -gas-wanted "$GAS_WANTED" -broadcast -chainid "$CHAINID" -remote "$REMOTE")
  if [ -n "${PASSWORD+x}" ]; then
    printf '%s\n' "$PASSWORD" | "${tx[@]}" -insecure-password-stdin "$KEY"
  else
    "${tx[@]}" "$KEY" # gnokey asks for the key password on the terminal
  fi
  # Inert-policy chains enable the package a few blocks later.
  for _ in $(seq 1 60); do
    live "$2" && { echo "   live"; return; }
    sleep 3
  done
  echo "error: $2 was submitted but is not live after 3 minutes (still awaiting approval?)" >&2
  exit 1
}

deploy "$OUT/score" "$P_PATH"
deploy "$OUT/hall" "$R_PATH"

echo
echo "Seerhall is live: $R_PATH"
echo "  page:  /r/$NS/seerhall/hall on the network's gnoweb (mainnet: https://gno.land/r/$NS/seerhall/hall)"
echo "  you are its admin and first host; seed the jury with AddElder (see docs/DEPLOY.md)."
