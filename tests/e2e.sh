#!/usr/bin/env bash
# Seerhall end to end on a real local gno.land node at mainnet's commit,
# configured like mainnet and Onyx (inert code-submission policy, the gpao oracle as
# the only approver; INERT=0 turns that off): deploys with
# scripts/deploy.sh, then plays a full
# game with gnokey, checking every result, then serves gnoweb and checks
# the pages in a browser.
#
#   tests/e2e.sh [path/to/gno] [path/to/bin]
#     (defaults: .work/gno and .work/bin from scripts/setup.sh)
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
WORK="$(mktemp -d)"
KEYS="$WORK/keys"
RPC="tcp://127.0.0.1:26657"
CHAIN="dev"
FEE=1000000 # ugnot per tx
BOND=1000000
SEED="source bonus chronic canvas draft south burst lottery vacant surface solve popular case indicate oppose farm nothing bullet exhibit title speed wink action roast"
SHOTS="${SHOTS:-$ROOT/docs/screens}"

pass=0
step() { printf '\n\033[1;36m▶ %s\033[0m\n' "$*"; }
ok()   { pass=$((pass + 1)); printf '\033[32m  ✔ %s\033[0m\n' "$*"; }
die()  { printf '\033[31m  ✘ %s\033[0m\n' "$*"; exit 1; }

pids=()
cleanup() { for p in "${pids[@]}"; do kill "$p" 2>/dev/null || true; done; }
trap cleanup EXIT

addkey() { printf '%s\n\n' "$SEED" | gnokey add -home "$KEYS" -recover -index "$2" -insecure-password-stdin "$1" >/dev/null 2>&1; }
addr()   { gnokey list -home "$KEYS" | sed -n "s/.* $1 (local) - addr: \([^ ]*\) .*/\1/p"; }
names=(keeper host alice bob reporter challenger elder1 elder2 elder3 seer)
for i in "${!names[@]}"; do addkey "${names[$i]}" "$i"; done
# gpao keeps its keystore locked, so it gets its own; it also needs a
# non-empty key password (it treats an empty one as unset).
printf '%s\n%s\n%s\n' "$SEED" approverpw approverpw | gnokey add -home "$WORK/approver" -recover -index 50 -insecure-password-stdin approver >/dev/null 2>&1
declare -A A
for n in "${names[@]}"; do A[$n]="$(addr "$n")"; done
KEEPER="${A[keeper]}"
APPROVER="$(gnokey list -home "$WORK/approver" | sed -n "s/.* approver (local) - addr: \([^ ]*\) .*/\1/p")"

startnode() {
  (cd "$GNO/gno.land" && GNOROOT="$GNO" exec gnoland start --lazy --skip-genesis-sig-verification \
    --data-dir "$WORK/node" --genesis "$WORK/genesis.json" --log-level error >>"$WORK/node.log" 2>&1) &
  NODE=$!
  pids+=("$NODE")
  for _ in $(seq 1 600); do
    gnokey query -remote "$RPC" vm/qfile -data gno.land/r/sys/users >/dev/null 2>&1 && return
    sleep 1
  done
  tail -30 "$WORK/node.log"; die "node did not start"
}

step "Starting a local node at $(git -C "$GNO" rev-parse --short HEAD) (no Seerhall in genesis)"
rm -rf "$GNO/examples/gno.land/p/seerhall" "$GNO/examples/gno.land/r/seerhall"
if gnokey query -remote "$RPC" auth/accounts/g1jg8mtutu9khhfwc4nxmuhcpftf0pajdhfvsqf5 >/dev/null 2>&1; then
  die "something is already listening on $RPC"
fi
startnode
if [ "${INERT:-1}" = 1 ]; then
  # Like mainnet and Onyx: new packages are parked ("inert") until the gpao oracle,
  # the only approver, type-checks them and sends MsgEnablePackage.
  kill "$NODE"; wait "$NODE" 2>/dev/null || true
  jq --arg a "$APPROVER" '.app_state.vm.params.code_submission_policy = "inert"
    | .app_state.vm.params.pkg_approvers = [$a]
    | .app_state.balances += [$a + "=1000000000000ugnot"]' "$WORK/genesis.json" >"$WORK/g.json"
  mv "$WORK/g.json" "$WORK/genesis.json"
  rm -rf "$WORK/node/db" "$WORK/node/secrets/priv_validator_state.json" # keep the validator key
  startnode
  GPAO_PASSWORD=approverpw gpao --remote http://127.0.0.1:26657 --chain-id "$CHAIN" --home "$WORK/approver" --key approver \
    --gno-root "$GNO" --status-listen 127.0.0.1:8546 >"$WORK/gpao.log" 2>&1 &
  pids+=($!)
  [ "$(gnokey query -remote "$RPC" params/vm:p:code_submission_policy | sed -n 's/^data: "\(.*\)"$/\1/p')" = inert ] ||
    die "the node is not running the inert policy"
  ok "node up with mainnet's inert code-submission policy and gpao as the only approver"
else
  ok "node up"
fi

for n in "${names[@]}"; do
  [ "$n" = keeper ] && continue
  echo "" | gnokey maketx send -home "$KEYS" -send 200000000ugnot -to "${A[$n]}" -gas-fee ${FEE}ugnot -gas-wanted 2000000 \
    -broadcast -chainid "$CHAIN" -remote "$RPC" -insecure-password-stdin keeper >"$WORK/fund.log" 2>&1 ||
    { grep -E "Data:|error" "$WORK/fund.log" | head -5; die "funding $n failed"; }
done
ok "funded 9 players from the genesis account"

step "Deploying with scripts/deploy.sh (NS = the deployer's address)"
NS="$KEEPER" KEY=keeper PASSWORD="" GNOKEY_HOME="$KEYS" REMOTE="$RPC" CHAINID="$CHAIN" \
  bash "$ROOT/scripts/deploy.sh" 2>&1 | sed 's/^/  /' || { [ -f "$WORK/gpao.log" ] && tail -20 "$WORK/gpao.log"; die "deploy failed"; }
PKG="gno.land/r/$KEEPER/seerhall/hall"
ok "deployed $PKG"

step "The same deploy as a person would type it: a password-protected key, no PASSWORD variable"
printf '%s\n%s\n%s\n' "$SEED" devpass123 devpass123 | gnokey add -home "$KEYS" -recover -index 60 -insecure-password-stdin dev >/dev/null 2>&1
DEV="$(addr dev)"
echo "" | gnokey maketx send -home "$KEYS" -send 50000000ugnot -to "$DEV" -gas-fee ${FEE}ugnot -gas-wanted 2000000 \
  -broadcast -chainid "$CHAIN" -remote "$RPC" -insecure-password-stdin keeper >/dev/null 2>&1 || die "funding dev"
(unset PASSWORD; NS="$DEV" KEY=dev GNOKEY_HOME="$KEYS" REMOTE="$RPC" CHAINID="$CHAIN" \
  python3 "$ROOT/tests/tty-deploy.py" devpass123 "$ROOT/scripts/deploy.sh") >"$WORK/tty-deploy.log" 2>&1 ||
  { tail -20 "$WORK/tty-deploy.log"; die "interactive deploy failed"; }
gnokey query -remote "$RPC" vm/qrender -data "gno.land/r/$DEV/seerhall/hall:" | grep -q "# Seerhall" ||
  die "the interactively deployed realm does not render"
[ "$(gnokey query -remote "$RPC" vm/qeval -data "gno.land/r/$DEV/seerhall/hall.QuestionCount()" | sed -n 's/^data: (\([0-9]*\) int)$/\1/p')" = 0 ] ||
  die "the interactively deployed realm is not callable"
ok "deployed interactively under $DEV (password typed at the prompt, approved by gpao)"

gnoweb -remote 127.0.0.1:26657 -chainid "$CHAIN" -bind 127.0.0.1:8888 >"$WORK/gnoweb.log" 2>&1 &
pids+=($!)
for _ in $(seq 1 60); do curl -sf http://127.0.0.1:8888/ >/dev/null && break; sleep 1; done
mkdir -p "$SHOTS"
if node -e "require('playwright')" >/dev/null 2>&1; then HAVE_BROWSER=1; else HAVE_BROWSER=; fi
browser() { [ -n "$HAVE_BROWSER" ] || { echo "  (browser check skipped: Node.js with Playwright is not installed)"; return; }
  ONLY="$1" BASE="http://127.0.0.1:8888/r/$KEEPER/seerhall/hall" ALICE="${A[alice]}" SHOTS="$SHOTS" \
  node "$ROOT/tests/browser-check.js" | sed 's/^/  /'; }

# call <signer> <func> [args...]   (SEND=<ugnot> attaches coins)
call() {
  local who="$1" fn="$2"; shift 2
  local args=() send=()
  for a in "$@"; do args+=(-args "$a"); done
  [ -z "${SEND:-}" ] || send=(-send "${SEND}ugnot")
  echo "" | gnokey maketx call -home "$KEYS" -pkgpath "$PKG" -func "$fn" "${args[@]}" "${send[@]}" \
    -gas-fee ${FEE}ugnot -gas-wanted 100000000 -broadcast -chainid "$CHAIN" -remote "$RPC" \
    -insecure-password-stdin "$who" 2>&1
}
must()  { local out; out="$(call "$@")" || { echo "$out" | tail -15; die "$1: $2 failed"; }; echo "$out" | grep -q "OK!" || { echo "$out"; die "$1: $2 not OK"; }; }
# refuse <expected substring> <signer> <func> [args...]
refuse() {
  local want="$1"; shift
  local out; out="$(call "$@" || true)"
  echo "$out" | grep -q "OK!" && die "$1: $2 should have been refused"
  echo "$out" | grep -qF "$want" || { echo "$out" | tail -15; die "$1: $2 refused for the wrong reason (wanted: $want)"; }
  ok "refused $1 $2: $want"
}
qeval()  { gnokey query -remote "$RPC" vm/qeval -data "$PKG.$1" | sed -n 's/^data: (\(.*\) [a-z0-9]*)$/\1/p' | sed 's/^"\(.*\)"$/\1/'; }
render() { gnokey query -remote "$RPC" vm/qrender -data "$PKG:$1" | sed -n '/^data:/,$p'; }
bal()    { gnokey query -remote "$RPC" bank/balances/"$1" | sed -n 's/^data: "\([0-9]*\)ugnot"$/\1/p'; }
at()     { date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -r "$1" +%Y-%m-%dT%H:%M:%SZ; }
# The local node makes blocks only when there are transactions (Onyx makes
# them continuously), so after waiting, a no-op tx moves the chain clock.
# A block's time comes from the votes on the block before it, so the first
# block after an idle wait can carry an old time: send two.
waituntil() {
  while [ "$(date +%s)" -lt "$(($1 + 3))" ]; do sleep 1; done
  for _ in 1 2; do
    echo "" | gnokey maketx send -home "$KEYS" -send 1ugnot -to "$KEEPER" -gas-fee ${FEE}ugnot -gas-wanted 2000000 \
      -broadcast -chainid "$CHAIN" -remote "$RPC" -insecure-password-stdin keeper >/dev/null 2>&1
  done
}
expect() { [ "$2" = "$3" ] || die "$1: expected '$3', got '$2'"; ok "$1 = $3"; }

step "Admin setup: the deployer is admin; short windows for the demo"
must keeper SetParams $BOND 60 60 600 3 true
must keeper AddHost "${A[host]}"
for e in elder1 elder2 elder3; do must keeper AddElder "${A[$e]}"; done
refuse "admin only" alice AddHost "${A[alice]}"
refuse "only hosts can ask questions" alice Ask "Will alice be a host?" "" "2099-01-01" "2099-01-02"
ok "admin and hosts in place"

step "The host asks three questions"
T0="$(date +%s)"; CLOSE=$((T0 + 75)); RESOLVE=$((T0 + 80))
must host Ask "Will the river bridge reopen before March 1?" "YES if the city announces the reopening before 2027-03-01 00:00 UTC. NO otherwise." "$(at $CLOSE)" "$(at $RESOLVE)"
must host Ask "Will the grant-funded indexer ship v1 by January?" "YES if v1 is tagged on its public repository before 2027-01-01. INVALID if the project is cancelled." "$(at $CLOSE)" "$(at $RESOLVE)"
must host Ask "Will Gno.land mainnet process 1M transactions in 2027?" "YES if the public explorer shows 1,000,000 total transactions before 2028-01-01 UTC." "2027-12-01" "2028-01-01"
expect "open questions" "$(qeval 'OpenQuestions()')" "3,2,1"
refuse "must not be before" host Ask "Will this be rejected for its dates?" "" "$(at $((T0 + 3600)))" "$(at $((T0 + 1800)))"

step "Players forecast"
must alice Forecast 1 85
must bob Forecast 1 30
must alice Forecast 2 20
must bob Forecast 2 70
must alice Forecast 3 64
must bob Forecast 3 40
must alice Forecast 1 90 # changed her mind: the last forecast counts
expect "alice on #1" "$(qeval "ForecastOf(1, \"${A[alice]}\")")" "90"
refuse "probability must be between 1 and 99" bob Forecast 1 100
refuse "hosts cannot forecast on their own questions" host Forecast 1 50
SEND=5 refuse "this function does not accept coins" bob Forecast 1 50
echo "  the bot plays:"
KEY=seer PKG="$PKG" GNOKEY_HOME="$KEYS" REMOTE="$RPC" CHAINID="$CHAIN" bash "$ROOT/scripts/bot.sh" | sed 's/^/    /'
expect "bot on #1 (crowd baseline)" "$(qeval "ForecastOf(1, \"${A[seer]}\")")" "60"
expect "crowd on #1" "$(qeval 'Info(1)' | cut -d'|' -f5,6)" "60|3"

step "Waiting for the events (about a minute)"
waituntil "$RESOLVE"
refuse "forecasting is closed" bob Forecast 1 55
expect "status #1" "$(qeval 'Info(1)' | cut -d'|' -f2)" "awaiting report"

step "#1: a true report, unchallenged"
SEND=$((BOND - 1)) refuse "send exactly 1000000ugnot" reporter Report 1 yes
SEND=$BOND must reporter Report 1 yes
SEND=$BOND refuse "you cannot challenge your own report" reporter Challenge 1 no
refuse "can still be challenged" alice Finalize 1

step "#2: a false report, challenged, decided by the jury"
SEND=$BOND must reporter Report 2 yes
SEND=$BOND must challenger Challenge 2 no
refuse "forecasters cannot judge" alice Vote 2 no
refuse "parties to the dispute cannot judge it" reporter Vote 2 no
refuse "forecasters cannot judge" seer Vote 2 no
refuse "jurors need level 3" keeper Vote 2 no
browser question-vote
[ -z "$HAVE_BROWSER" ] || ok "the jury vote form renders in gnoweb with three choices"
must elder1 Vote 2 no
must elder2 Vote 2 no
must elder3 Vote 2 yes
refuse "already voted" elder1 Vote 2 yes
REPORTED_AT="$(date +%s)"
waituntil $((REPORTED_AT + 60))

step "Settling both (called by a bystander, so payouts are exact balance changes)"
r0="$(bal "${A[reporter]}")"; c0="$(bal "${A[challenger]}")"
e10="$(bal "${A[elder1]}")"; e20="$(bal "${A[elder2]}")"; e30="$(bal "${A[elder3]}")"
must bob Finalize 1
must bob Finalize 2
refuse "already settled" bob Finalize 1
expect "#1" "$(qeval 'Info(1)' | cut -d'|' -f2)" "final"
expect "#2" "$(qeval 'Info(2)' | cut -d'|' -f2)" "final"
expect "reporter: #1 deposit back, #2 deposit lost" "$(( $(bal "${A[reporter]}") - r0 ))" "$BOND"
expect "challenger: deposit back + half the reporter's" "$(( $(bal "${A[challenger]}") - c0 ))" "$((BOND + BOND / 2))"
expect "elder1: quarter of the reporter's deposit" "$(( $(bal "${A[elder1]}") - e10 ))" "$((BOND / 4))"
expect "elder2: quarter of the reporter's deposit" "$(( $(bal "${A[elder2]}") - e20 ))" "$((BOND / 4))"
expect "elder3 (minority): nothing" "$(( $(bal "${A[elder3]}") - e30 ))" "0"
left="$(bal "$(qeval 'RealmAddress()')")"
expect "the realm holds no leftover deposits" "${left:-0}" "0"

expect "nothing left to score (small questions score in Finalize)" "$(qeval 'NeedsScoring()')" ""

step "Scores"
# alice: 90% YES on #1 (+2400), 20% on #2 which was NO (+2100)
expect "alice rating|level|title|honor|forecasts|scored" "$(qeval "PlayerInfo(\"${A[alice]}\")")" "4500|2|Hedge Seer|0|3|2"
# bob: 30% on #1 YES (-2400), 70% on #2 NO (-2400)
expect "bob" "$(qeval "PlayerInfo(\"${A[bob]}\")")" "-4800|1|Apprentice|0|3|2"
# the bot: 60% on #1 YES (+900), 45% on #2 NO (+475)
expect "bot" "$(qeval "PlayerInfo(\"${A[seer]}\")" | cut -d'|' -f1)" "1375"
expect "reporter honor (+1 true report, -1 false report)" "$(qeval "PlayerInfo(\"${A[reporter]}\")" | cut -d'|' -f4)" "0"
expect "challenger honor" "$(qeval "PlayerInfo(\"${A[challenger]}\")" | cut -d'|' -f4)" "1"

step "Pages (vm/qrender)"
home="$(render "")"
echo "$home" | grep -qF 'mainnet process 1M transactions in 2027?](' && ok "home lists the open question" || die "home page"
echo "$home" | grep -q "| 1 | \[@\?[^]]*\](/r/$KEEPER/seerhall/hall:p/${A[alice]}) | 2 Hedge Seer | +4500 |" && ok "leaderboard: alice first" || die "leaderboard"
render "q/2" | grep -qF 'final outcome | **NO**: decided by the jury \(2 of 3 votes\)' && ok "#2 page shows the jury verdict" || die "#2 page"
render "q/3" | grep -q '<gno-form exec="Forecast">' && ok "#3 page has the forecast form" || die "#3 page"
render "p/${A[alice]}" | grep -q "data:image/svg+xml;base64," && ok "alice's page draws her gnome" || die "player page"

step "gnoweb in a browser"
browser ""
[ -z "$HAVE_BROWSER" ] || ok "pages render in gnoweb (screenshots in ${SHOTS#"$ROOT"/})"

step "Landing site (site/) against this node"
if [ -n "$HAVE_BROWSER" ]; then
  RPC=http://127.0.0.1:26657 PKG="$PKG" SCORE="gno.land/p/$KEEPER/seerhall/score" CHAIN="$CHAIN" \
    KEYS="$KEYS" KEY=bob ADDR="${A[bob]}" SHOTS="$SHOTS" \
    node "$ROOT/tests/site-check.js" | sed 's/^/  /'
  [ "${PIPESTATUS[0]}" = 0 ] || die "site check failed"
  ok "site shows the chain's questions, draws the realm's gnomes, and forecasts through a wallet"
else
  echo "  (site check skipped: Node.js with Playwright is not installed)"
fi

printf '\n\033[1;32mAll %d end-to-end checks passed.\033[0m\n' "$pass"
