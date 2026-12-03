#!/usr/bin/env bash
# Asks a deployed Covenant policy whether a call would be allowed, without
# signing anything. Works on any chain (including Onyx today); on a chain
# running the Covenant patch, the same verdict is enforced by the chain.
#
#   POLICY=gno.land/r/<ns>/covenant/foo20guard \
#   MASTER=g1... SESSION=g1... \
#   scripts/preflight.sh <pkgpath> <func> [args...]
#
# Prints ALLOW, or DENY with the policy's reason, and exits 0/1 (2 if the
# policy could not be evaluated, which a wallet must treat as DENY).
# Only Before is evaluated here: After needs the post-state, which a
# simulated transaction (gnokey ... -simulate only) provides on a patched
# chain.
set -euo pipefail

REMOTE="${REMOTE:-https://rpc.onyx.testnets.gno.land:443}"
POLICY="${POLICY:?set POLICY to the policy realm path}"
MASTER="${MASTER:?set MASTER}"
SESSION="${SESSION:?set SESSION}"
PKG="${1:?pkgpath}"; FN="${2:?func}"; shift 2

q() { printf '"%s"' "$(printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g')"; }
args=""
for a in "$@"; do args="${args:+$args, }$(q "$a")"; done
expr="Before($(q "$MASTER"), $(q "$SESSION"), \"call\", $(q "$PKG"), $(q "$FN"), []string{$args}, \"\")"

if ! raw="$(gnokey query --remote "$REMOTE" vm/qeval --data "$POLICY.$expr" 2>&1)"; then
  echo "ERROR could not evaluate $POLICY.Before on $REMOTE (treat as DENY):" >&2
  echo "$raw" | head -5 >&2
  exit 2
fi
out="$(printf '%s\n' "$raw" | sed -n 's/^data: //p')"
case "$out" in
  '("" string)') echo "ALLOW $PKG.$FN"; exit 0 ;;
  *) echo "DENY  $PKG.$FN: $out"; exit 1 ;;
esac
