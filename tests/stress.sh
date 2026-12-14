#!/usr/bin/env bash
# Seerhall at its limits on a local node at mainnet's commit: N forecasters on
# one question (default 100; the realm allows 300), then report and
# finalize. Prints the gas of each step and checks that the pages still
# render. Use it to make sure settlement fits in a block on a live chain.
#
#   N=100 tests/stress.sh [path/to/gno] [path/to/bin]
set -euo pipefail
# Needs bash 4.4+ (macOS ships 3.2: brew install bash).
if [ "${BASH_VERSINFO[0]}" -lt 4 ] || { [ "${BASH_VERSINFO[0]}" = 4 ] && [ "${BASH_VERSINFO[1]}" -lt 4 ]; }; then
  for b in /opt/homebrew/bin/bash /usr/local/bin/bash; do [ -x "$b" ] && exec "$b" "$0" "$@"; done
  echo "this script needs bash 4.4 or newer (on macOS: brew install bash)" >&2; exit 1
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GNO="$(cd "${1:-$ROOT/.work/gno}" && pwd)"
BIN="$(cd "${2:-$ROOT/.work/bin}" && pwd)"
export PATH="$BIN:$PATH"
N="${N:-100}"
WORK="$(mktemp -d)"
KEYS="$WORK/keys"
RPC="tcp://127.0.0.1:26657"
CHAIN="dev"
FEE=1000000
SEED="source bonus chronic canvas draft south burst lottery vacant surface solve popular case indicate oppose farm nothing bullet exhibit title speed wink action roast"

pids=()
cleanup() { for p in "${pids[@]}"; do kill "$p" 2>/dev/null || true; done; }
trap cleanup EXIT
die() { echo "FAIL: $*" >&2; exit 1; }

gnokey query -remote "$RPC" auth/accounts/g1jg8mtutu9khhfwc4nxmuhcpftf0pajdhfvsqf5 >/dev/null 2>&1 && die "something is already listening on $RPC"
rm -rf "$GNO/examples/gno.land/p/seerhall" "$GNO/examples/gno.land/r/seerhall"
addkey() { printf '%s\n\n' "$SEED" | gnokey add -home "${3:-$KEYS}" -recover -index "$2" -insecure-password-stdin "$1" >/dev/null 2>&1; }
addr()   { gnokey list -home "${2:-$KEYS}" | sed -n "s/.* $1 (local) - addr: \([^ ]*\) .*/\1/p"; }
addkey keeper 0; addkey host 1; addkey reporter 2
# one keystore per forecaster, so forecasts can be signed in parallel
for i in $(seq 1 "$N"); do addkey "f$i" $((100 + i)) "$KEYS/f$i"; done
KEEPER="$(addr keeper)"

startnode() {
  (cd "$GNO/gno.land" && GNOROOT="$GNO" exec gnoland start --lazy --skip-genesis-sig-verification \
    --data-dir "$WORK/node" --genesis "$WORK/genesis.json" --log-level error >>"$WORK/node.log" 2>&1) &
  NODE=$!
  pids+=("$NODE")
  for _ in $(seq 1 600); do
    gnokey query -remote "$RPC" vm/qfile -data gno.land/r/sys/users >/dev/null 2>&1 && return
    sleep 1
  done
  die "node did not start"
}
# Fund everyone in the genesis: 300 transfers would take 20 minutes.
startnode
kill "$NODE"; wait "$NODE" 2>/dev/null || true
{ echo "$(addr host)=100000000ugnot"; echo "$(addr reporter)=100000000ugnot"
  for i in $(seq 1 "$N"); do echo "$(addr "f$i" "$KEYS/f$i")=20000000ugnot"; done; } | jq -R . | jq -s . >"$WORK/bal.json"
jq --slurpfile b "$WORK/bal.json" '.app_state.balances += $b[0]' "$WORK/genesis.json" >"$WORK/g.json"
mv "$WORK/g.json" "$WORK/genesis.json"
rm -rf "$WORK/node/db" "$WORK/node/secrets/priv_validator_state.json" # keep the validator key
startnode
send() { echo "" | gnokey maketx send -home "$KEYS" -send "$2" -to "$1" -gas-fee ${FEE}ugnot -gas-wanted 2000000 \
  -broadcast -chainid "$CHAIN" -remote "$RPC" -insecure-password-stdin keeper >/dev/null 2>&1 || die "send to $1"; }
echo "funded $N forecasters"

NS="$KEEPER" KEY=keeper PASSWORD="" GNOKEY_HOME="$KEYS" REMOTE="$RPC" CHAINID="$CHAIN" GAS_FEE=10000000ugnot \
  bash "$ROOT/scripts/deploy.sh" >/dev/null
PKG="gno.land/r/$KEEPER/seerhall/hall"

call() {
  local who="$1" fn="$2"; shift 2
  local args=() send=()
  for a in "$@"; do args+=(-args "$a"); done
  [ -z "${SEND:-}" ] || send=(-send "${SEND}ugnot")
  echo "" | gnokey maketx call -home "${KH:-$KEYS}" -pkgpath "$PKG" -func "$fn" "${args[@]}" "${send[@]}" \
    -gas-fee $(( ${GAS:-100000000} / 1000 > FEE ? ${GAS:-100000000} / 1000 : FEE ))ugnot -gas-wanted "${GAS:-100000000}" -broadcast -chainid "$CHAIN" -remote "$RPC" \
    -insecure-password-stdin "$who" 2>&1
}
gas() { local out; out="$(call "$@")"; echo "$out" | grep -q "OK!" || { echo "$out" | grep -iE "panic|error:|Data:|msg" | head -8 >&2; die "$1 $2"; }; echo "$out" | sed -n 's/^GAS USED: *//p'; }
tick() { send "$KEEPER" 1ugnot; send "$KEEPER" 1ugnot; } # two blocks: see e2e.sh waituntil

gas keeper SetParams 1000000 60 60 600 3 true >/dev/null
gas keeper AddHost "$(addr host)" >/dev/null
T0="$(date +%s)"; CLOSE=$((T0 + 120 + N)); RESOLVE=$CLOSE
at() { date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -r "$1" +%Y-%m-%dT%H:%M:%SZ; }
gas host Ask "A question with $N forecasters?" "Stress test." "$(at $CLOSE)" "$(at $RESOLVE)" >/dev/null

first="$(KH="$KEYS/f1" gas f1 Forecast 1 50)"
export -f call gas die; export KEYS PKG FEE CHAIN RPC
seq 2 "$N" | xargs -P 8 -I{} bash -c 'KH="$KEYS/f{}" gas f{} Forecast 1 $(( ({} * 37) % 99 + 1 )) >/dev/null'
last="$(KH="$KEYS/f1" gas f1 Forecast 1 60)"
echo "Forecast gas: first $first, after $N forecasters $last"
info="$(gnokey query -remote "$RPC" vm/qeval -data "$PKG.Info(1)" | sed -n 's/^data: //p')"
[ "$(echo "$info" | cut -d'|' -f6)" = "$N" ] || die "forecast count: $info"

render() { gnokey query -remote "$RPC" vm/qrender -data "$PKG:$1" >/dev/null 2>&1 || die "render $1"; }
render ""; render "q/1"; render "board"; render "p/$(addr f1 "$KEYS/f1")"
echo "pages render with $N forecasters"

while [ "$(date +%s)" -lt $((RESOLVE + 3)) ]; do sleep 1; done; tick
rep="$(SEND=1000000 gas reporter Report 1 yes)"
sleep 64; tick
fin="$(gas keeper Finalize 1)"
echo "Report gas: $rep"
echo "Finalize gas (settles, pays deposits, scores the first batch): $fin"
qv() { gnokey query -remote "$RPC" vm/qeval -data "$PKG.$1" | sed -n 's/^data: ("\(.*\)" string)$/\1/p'; }
calls=0; max=0
if [ "${SCORER:-}" = bot ]; then # let the agent bot do the scoring
  KEY=keeper PKG="$PKG" GNOKEY_HOME="$KEYS" PASSWORD="" REMOTE="$RPC" CHAINID="$CHAIN" bash "$ROOT/scripts/bot.sh" | grep -v "^Enter"
  [ -z "$(qv 'NeedsScoring()')" ] || die "the bot left forecasts unscored"
fi
while [ -n "$(qv 'NeedsScoring()')" ]; do
  g="$(GAS=${SCORE_GAS:-100000000} gas keeper Score 1)"; calls=$((calls + 1)); [ "$g" -gt "$max" ] && max=$g; echo "  Score call $calls: $g gas"
done
echo "Score: $calls more calls, at most $max gas each"
for i in 1 $((N / 2)) "$N"; do
  got="$(qv "PlayerInfo(\"$(addr "f$i" "$KEYS/f$i")\")" | cut -d'|' -f6)"
  [ "$got" = 1 ] || die "f$i scored $got times"
done
echo "forecasters 1, $((N / 2)) and $N were each scored exactly once"
render "q/1"; render "board"
echo "pages render after settlement"
