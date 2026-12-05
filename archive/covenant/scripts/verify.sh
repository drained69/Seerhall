#!/usr/bin/env bash
# Clones gnolang/gno at the pinned commit, applies the Covenant patch, and
# runs every Covenant test plus the VM/session regression suites.
#
#   scripts/verify.sh [workdir]     (default: ./.work)
#
# Needs: git, Go (version per gnolang/gno go.mod), a C compiler (cgo).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="${1:-$ROOT/.work}"
BASE="$(cat "$ROOT/UPSTREAM_COMMIT")"
GNO="$WORK/gno"

if [ ! -d "$GNO/.git" ]; then
  mkdir -p "$WORK"
  git clone --filter=blob:none https://github.com/gnolang/gno "$GNO"
fi
cd "$GNO"
git fetch --depth 1 origin "$BASE" 2>/dev/null || true
git checkout -q --force "$BASE"
git clean -fdq
git apply "$ROOT/patches/covenant.patch"
echo "== applied Covenant on gnolang/gno@${BASE:0:12}"

echo "== Gno packages (unit tests + lint)"
(cd examples && go run ../gnovm/cmd/gno test \
  ./gno.land/p/demo/covenant/... ./gno.land/r/sys/covenant ./gno.land/r/demo/covenant/...)
(cd examples && go run ../gnovm/cmd/gno lint \
  ./gno.land/p/demo/covenant/... ./gno.land/r/sys/covenant ./gno.land/r/demo/covenant/... ./gno.land/r/tests/vm/covenant/...)

echo "== Chain integration tests (in-memory node)"
(cd gno.land && go test ./pkg/gnoclient/ -run 'TestCovenant' -count=1 -v 2>&1 |
  grep -E '^(=== RUN|--- |\s+---|PASS|FAIL|ok)|Faucet gas')

if [ "${QUICK:-}" = "" ]; then
  echo "== Regression suites (set QUICK=1 to skip)"
  (cd tm2 && go test ./pkg/errors/ ./pkg/sdk/... -count=1)
  (cd gno.land && go test ./pkg/sdk/vm/ ./pkg/gnoland/ ./pkg/gnoclient/ ./pkg/keyscli/ ./pkg/integration/ -count=1 -timeout 60m)
fi
echo "== all Covenant checks passed"
