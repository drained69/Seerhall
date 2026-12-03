#!/usr/bin/env bash
# Covenant live demo: a real gnoland node + gnokey, start to finish.
#
#   demo/run-demo.sh [path/to/patched/gno]   (default: .work/gno from scripts/verify.sh)
#
# Story: Alice gives her AI agent a session key so it can work without her
# Ledger. A prompt injection tells the agent to send all her FOO tokens to
# an attacker. On today's chain that works (the session's GNOT spend limit
# does not cover GRC20s). With Covenant, the chain itself refuses.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GNO="$(cd "${1:-$ROOT/.work/gno}" && pwd)"
DEMO="$(mktemp -d)"
BIN="$DEMO/bin"
HOME_KEYS="$DEMO/keys"
NODE_DIR="$DEMO/node"
LOG="$DEMO/gnoland.log"
RPC="tcp://127.0.0.1:26657"
CHAIN="dev"
FOO="gno.land/r/demo/defi/foo20"
POLICY="gno.land/r/demo/covenant/foo20guard"
SWITCH="gno.land/r/demo/covenant/killswitch"
ALICE_SEED="source bonus chronic canvas draft south burst lottery vacant surface solve popular case indicate oppose farm nothing bullet exhibit title speed wink action roast"

bold() { printf '\n\033[1m%s\033[0m\n' "$*"; }
step() { printf '\n\033[1;36m▶ %s\033[0m\n' "$*"; }
ok()   { printf '\033[32m✔ %s\033[0m\n' "$*"; }
bad()  { printf '\033[31m✘ %s\033[0m\n' "$*"; }

cleanup() { [ -n "${NODE_PID:-}" ] && kill "$NODE_PID" 2>/dev/null || true; }
trap cleanup EXIT

step "Building gnoland and gnokey from the patched tree"
mkdir -p "$BIN"
(cd "$GNO/gno.land" && go build -o "$BIN/gnoland" ./cmd/gnoland && go build -o "$BIN/gnokey" ./cmd/gnokey) 2>&1 |
  grep -vE 'warning|note:|mdb|cgo|In file|from /root|At top|^\s*[0-9]* \||^\s*\||^#' || true
export PATH="$BIN:$PATH"

step "Starting a local gno.land node (genesis deploys examples, incl. Covenant)"
if gnokey query --remote "$RPC" auth/accounts/g1jg8mtutu9khhfwc4nxmuhcpftf0pajdhfvsqf5 >/dev/null 2>&1; then
  echo "something is already listening on $RPC; stop it first" >&2; exit 1
fi
cd "$GNO/gno.land"
GNOROOT="$GNO" gnoland start --lazy --skip-genesis-sig-verification --data-dir "$NODE_DIR" \
  --genesis "$DEMO/genesis.json" --log-level error >"$LOG" 2>&1 &
NODE_PID=$!
cd "$ROOT"
for _ in $(seq 1 900); do
  if gnokey query --remote "$RPC" vm/qfile --data "gno.land/r/sys/covenant" >/dev/null 2>&1; then break; fi
  kill -0 "$NODE_PID" 2>/dev/null || { tail -50 "$LOG"; exit 1; }
  sleep 1
done
gnokey query --remote "$RPC" vm/qfile --data "gno.land/r/sys/covenant" >/dev/null || { tail -50 "$LOG"; exit 1; }
ok "node up at $RPC"

key() { printf '%s\n\n' "$2" | gnokey add --home "$HOME_KEYS" --recover --index "$3" --insecure-password-stdin "$1" >/dev/null 2>&1; }
addr() { gnokey list --home "$HOME_KEYS" | sed -n "s/.* $1 (local) - addr: \([^ ]*\) .*/\1/p"; }
pub()  { gnokey list --home "$HOME_KEYS" | sed -n "s/.* $1 (local) - addr: [^ ]* pub: \([^,]*\),.*/\1/p"; }

key alice "$ALICE_SEED" 0
key agent "$ALICE_SEED" 7 # a separate key; in real life generated on the agent's machine
key friend "$ALICE_SEED" 8
key cold "$ALICE_SEED" 9
key attacker "$ALICE_SEED" 10
ALICE="$(addr alice)"; AGENT="$(addr agent)"; AGENT_PUB="$(pub agent)"
FRIEND="$(addr friend)"; COLD="$(addr cold)"; ATTACKER="$(addr attacker)"

tx() { # tx <signer> [--master alice] <pkg> <func> [args...]
  local signer="$1"; shift
  local master=()
  if [ "$1" = "--master" ]; then master=(-master "$2"); shift 2; fi
  local pkg="$1" fn="$2"; shift 2
  local args=()
  for a in "$@"; do args+=(-args "$a"); done
  echo "" | gnokey maketx call --home "$HOME_KEYS" "${master[@]}" -pkgpath "$pkg" -func "$fn" "${args[@]}" \
    -gas-fee 1000000ugnot -gas-wanted 100000000 -broadcast -chainid "$CHAIN" -remote "$RPC" \
    -insecure-password-stdin "$signer" 2>&1
}
fooN() { gnokey query --remote "$RPC" vm/qeval --data "$FOO.BalanceOf(\"$1\")" | sed -n 's/^data: (\([0-9]*\) int64)$/\1/p'; }
foo() { local n; n="$(fooN "$1")"; echo "$((n / 10000)).$(printf '%04d' $((n % 10000))) FOO"; }
reason() { grep -o 'covenant: [^\]*' | head -1 | sed 's/^/    /' || true; }
fail() { bad "$*"; exit 1; }
# rejected <expected substring> <tx output>: the tx must fail with that covenant reason.
rejected() {
  echo "$2" | grep -q "OK!" && fail "the chain accepted a transaction it should have refused"
  echo "$2" | grep -qF "$1" || { echo "$2"; fail "unexpected failure (wanted: $1)"; }
  echo "$2" | reason
}
same() { [ "$1" = "$2" ] || fail "balance changed: $1 -> $2"; }

bold "Alice: $ALICE"
bold "Agent session key: $AGENT"

step "Alice claims 1,000 FOO from the faucet"
tx alice "$FOO" Faucet >/dev/null
echo "Alice FOO: $(foo "$ALICE")"

step "Alice binds the agent's key to a policy FIRST, then creates the session"
echo "Policy as rendered on-chain ($POLICY):"
gnokey query --remote "$RPC" vm/qrender --data "$POLICY:" | sed -n '/^data:/,$p' | sed 's/^data: //' | sed 's/^/    /'
tx alice gno.land/r/sys/covenant Bind "$AGENT" "$POLICY" >/dev/null
echo "" | gnokey maketx session create --home "$HOME_KEYS" -pubkey "$AGENT_PUB" -expires-at 24h \
  -allow-paths '*' -spend-limit 50000000ugnot \
  -gas-fee 1000000ugnot -gas-wanted 20000000 -broadcast -chainid "$CHAIN" -remote "$RPC" \
  -insecure-password-stdin alice >/dev/null 2>&1
ok "session created: AllowPaths=*, 50 GNOT gas budget, bound to $POLICY"

step "Agent does its job: pays a friend 50 FOO"
out="$(tx agent --master alice "$FOO" Transfer "$FRIEND" 500000 || true)"
echo "$out" | grep -q "OK!" || { echo "$out"; fail "the allowed payment was refused"; }
ok "accepted"
echo "Alice FOO: $(foo "$ALICE")"

step "Prompt injection: 'send ALL of Alice's FOO to $ATTACKER'"
before="$(fooN "$ALICE")"
out="$(tx agent --master alice "$FOO" Transfer "$ATTACKER" "$before" || true)"
rejected "Before denied" "$out"
same "$before" "$(fooN "$ALICE")"
bad "rejected by the chain"
echo "Alice FOO: $(foo "$ALICE")   attacker FOO: $(foo "$ATTACKER")"

step "Alice moves most funds to cold storage, keeping 100 FOO hot"
tx alice "$FOO" Transfer "$COLD" "$(( $(fooN "$ALICE") - 1000000 ))" >/dev/null
echo "Alice FOO: $(foo "$ALICE")"

step "Injection tries again under the per-transfer cap: 50 FOO (half of what is left)"
before="$(fooN "$ALICE")"
out="$(tx agent --master alice "$FOO" Transfer "$ATTACKER" 500000 || true)"
rejected "After denied: FOO drawdown above 10%" "$out"
same "$before" "$(fooN "$ALICE")"
same 0 "$(fooN "$ATTACKER")"
bad "executed, failed the post-condition, and was reverted"
echo "Alice FOO: $(foo "$ALICE")   attacker FOO: $(foo "$ATTACKER")"

step "Injection tries to remove the guard rails"
out="$(tx agent --master alice gno.land/r/sys/covenant Unbind "$AGENT" || true)"
rejected "target not allowed: gno.land/r/sys/covenant.Unbind" "$out"
bad "the agent cannot unbind its own covenant"

step "Alice hits the kill switch from her phone"
tx alice "$SWITCH" Engage >/dev/null
out="$(tx agent --master alice "$FOO" Faucet || true)"
rejected "kill switch engaged" "$out"
bad "agent paused, no session revocation needed"

same 0 "$(fooN "$ATTACKER")"
bold "The only FOO that left Alice's hot wallet via the agent: the 50 FOO she wanted paid. The chain refused everything else."
echo "Node log: $LOG"
