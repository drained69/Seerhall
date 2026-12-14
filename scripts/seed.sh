#!/usr/bin/env bash
# Seeds a freshly deployed hall: adds an elder and asks a few questions.
# Waits until the realm is live (on mainnet new code waits for the approval
# oracle), then asks for the admin key's passphrase once.
#
#   KEY=seerhall-admin ELDER=<g1 address> scripts/seed.sh
#
# Optional: NS (default: the live deployment), REMOTE, CHAINID, GAS_FEE,
# GNOKEY_HOME, NO_ELDER=1, NO_QUESTIONS=1.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
[ -x "$ROOT/.work/bin/gnokey" ] && PATH="$ROOT/.work/bin:$PATH"
KEY="${KEY:?set KEY to the admin key name}"
NS="${NS:-g10y4q0lhfkynwmnsg5vwme0558l38ez94t39epw}"
REMOTE="${REMOTE:-https://rpc.gno.land:443}"
CHAINID="${CHAINID:-gnoland-1}"
GAS_FEE="${GAS_FEE:-100000ugnot}"
PKG="gno.land/r/$NS/seerhall/hall"
home=()
[ -z "${GNOKEY_HOME:-}" ] || home=(-home "$GNOKEY_HOME")

echo "== waiting for $PKG to be live on $CHAINID"
until gnokey query -remote "$REMOTE" vm/qfile -data "$PKG" >/dev/null 2>&1; do
  printf '.'
  sleep 30
done
echo " live"

read -r -s -p "Passphrase for $KEY: " PASS
echo

call() { # <description> <func> [args...]
  local what="$1" fn="$2"; shift 2
  local args=()
  for a in "$@"; do args+=(-args "$a"); done
  echo "== $what"
  printf '%s\n' "$PASS" | gnokey maketx call ${home[@]+"${home[@]}"} -pkgpath "$PKG" -func "$fn" ${args[@]+"${args[@]}"} \
    -gas-fee "$GAS_FEE" -gas-wanted 50000000 -broadcast -chainid "$CHAINID" -remote "$REMOTE" \
    -insecure-password-stdin "$KEY" 2>&1 | grep -E "^(\(|OK!|GAS USED|TX HASH|Data:|--= Error|.*(error|panic))" | sed 's/^/   /' || true
}

if [ -z "${NO_ELDER:-}" ] && [ -n "${ELDER:-}" ]; then
  call "AddElder $ELDER" AddElder "$ELDER"
fi

if [ -z "${NO_QUESTIONS:-}" ]; then
  call "ask: mainnet block height" Ask \
    "Will gno.land mainnet pass block 2,700,000 before 2027?" \
    "YES if the latest block height of gnoland-1 (https://rpc.gno.land/status) is above 2,700,000 at 2027-01-01 00:00 UTC. NO otherwise." \
    2026-12-24 2027-01-01
  call "ask: gno v1.9.0" Ask \
    "Will gnolang/gno tag a v1.9.0 release before 2027-01-15?" \
    "YES if a tag named exactly v1.9.0 (not a release candidate) exists on github.com/gnolang/gno before 2027-01-15 00:00 UTC. NO otherwise." \
    2027-01-08 2027-01-15
  call "ask: approval queue" Ask \
    "Will fewer than 100 packages await approval on gno.land on Dec 21?" \
    "YES if the vm/qinertpaths query on https://rpc.gno.land lists fewer than 100 package paths at 2026-12-21 12:00 UTC. NO otherwise." \
    2026-12-20 2026-12-21T12:00:00Z
fi

unset PASS
echo
echo "done: https://gno.land/r/$NS/seerhall/hall"
