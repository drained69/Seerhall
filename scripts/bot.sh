#!/usr/bin/env bash
# A Seerhall player: forecasts every open question it has not forecast yet,
# then scores settled questions that still have forecasts to grade.
#
#   KEY=<gnokey key> PKG=gno.land/r/<ns>/seerhall/hall scripts/bot.sh
#
# Strategy: if BOT_CMD is set, it is run once per question with the
# question (title, then resolution criteria) on stdin and must print a
# probability from 1 to 99. Point it at any LLM CLI, e.g.
#   BOT_CMD='llm -s "Reply with only a probability 1-99 that this resolves YES"'
# Without BOT_CMD it plays a baseline: the crowd's current forecast, or 50.
#
# Optional: REMOTE, CHAINID, GNOKEY_HOME, PASSWORD (key password, default
# empty), GAS_FEE.
set -euo pipefail
KEY="${KEY:?set KEY}"
PKG="${PKG:?set PKG to the hall realm path}"
REMOTE="${REMOTE:-https://rpc.onyx.testnets.gno.land:443}"
CHAINID="${CHAINID:-onyx-1}"
GAS_FEE="${GAS_FEE:-1000000ugnot}"
home=()
[ -z "${GNOKEY_HOME:-}" ] || home=(-home "$GNOKEY_HOME")

ME="$(gnokey list ${home[@]+"${home[@]}"} | sed -n "s/.* $KEY ([a-z]*) - addr: \([^ ]*\) .*/\1/p" | head -1)"
[ -n "$ME" ] || { echo "key $KEY not found" >&2; exit 1; }

qeval() { # prints the Go value of a qeval, unquoting strings
  gnokey query -remote "$REMOTE" vm/qeval -data "$PKG.$1" | sed -n 's/^data: (\(.*\) [a-z0-9]*)$/\1/p' | sed 's/^"\(.*\)"$/\1/'
}

ids="$(qeval 'OpenQuestions()')"
[ -n "$ids" ] || echo "no open questions"
for id in ${ids//,/ }; do
  if [ "$(qeval "ForecastOf($id, \"$ME\")")" != "0" ]; then
    echo "#$id: already forecast"
    continue
  fi
  info="$(qeval "Info($id)")"
  title="${info#*|*|*|*|*|*|*|}"
  crowd="$(echo "$info" | cut -d'|' -f5)"
  if [ -n "${BOT_CMD:-}" ]; then
    p="$(printf '%s\n\n%s\n' "$title" "$(qeval "Details($id)")" | bash -c "$BOT_CMD" | grep -oE '[0-9]+' | head -1 || true)"
  else
    p="$crowd"
  fi
  [[ "$p" =~ ^[0-9]+$ ]] && [ "$p" -ge 1 ] && [ "$p" -le 99 ] || p=50
  echo "#$id: $title -> $p%"
  if ! out="$(printf '%s\n' "${PASSWORD:-}" | gnokey maketx call ${home[@]+"${home[@]}"} -pkgpath "$PKG" -func Forecast -args "$id" -args "$p" \
    -gas-fee "$GAS_FEE" -gas-wanted 50000000 -broadcast -chainid "$CHAINID" -remote "$REMOTE" \
    -insecure-password-stdin "$KEY" 2>&1)"; then
    echo "#$id: forecast failed:" >&2
    echo "$out" | grep -E "Data:|panic:" | head -2 >&2
    failed=1
  fi
done

# Settled questions with forecasts left to grade: score them, so every
# forecaster (this bot included) gets their points.
todo="$(qeval 'NeedsScoring()')"
for id in ${todo//,/ }; do
  while [ "$(qeval 'NeedsScoring()' | tr ',' '\n' | grep -cx "$id")" = 1 ]; do
    echo "#$id: scoring the next batch"
    printf '%s\n' "${PASSWORD:-}" | gnokey maketx call ${home[@]+"${home[@]}"} -pkgpath "$PKG" -func Score -args "$id" \
      -gas-fee "$GAS_FEE" -gas-wanted 100000000 -broadcast -chainid "$CHAINID" -remote "$REMOTE" \
      -insecure-password-stdin "$KEY" >/dev/null 2>&1 || { echo "#$id: scoring failed" >&2; failed=1; break; }
  done
done
exit "${failed:-0}"
