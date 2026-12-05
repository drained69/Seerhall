#!/usr/bin/env bash
# Regenerates patches/covenant.patch and the browsable src/ mirror from a
# gnolang/gno checkout that has the Covenant changes applied.
#
#   scripts/export.sh /path/to/gnolang/gno
set -euo pipefail

GNO_DIR="${1:?usage: scripts/export.sh /path/to/gnolang/gno}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BASE="$(cat "$ROOT/UPSTREAM_COMMIT")"

cd "$GNO_DIR"
if [ "$(git rev-parse HEAD)" != "$BASE" ]; then
  echo "warning: $GNO_DIR HEAD is $(git rev-parse HEAD), expected $BASE" >&2
fi

# Stage everything (including new files) in a temporary index so the
# user's real index is untouched.
TMP_INDEX="$(mktemp)"
trap 'rm -f "$TMP_INDEX"' EXIT
cp "$(git rev-parse --git-dir)/index" "$TMP_INDEX"
GIT_INDEX_FILE="$TMP_INDEX" git add -A
GIT_INDEX_FILE="$TMP_INDEX" git diff --cached --binary "$BASE" > "$ROOT/patches/covenant.patch"

rm -rf "$ROOT/src"
GIT_INDEX_FILE="$TMP_INDEX" git diff --cached --name-only --diff-filter=AM "$BASE" |
  while read -r f; do
    mkdir -p "$ROOT/src/$(dirname "$f")"
    cp "$f" "$ROOT/src/$f"
  done

echo "wrote $ROOT/patches/covenant.patch ($(wc -l < "$ROOT/patches/covenant.patch") lines)"
echo "mirrored $(find "$ROOT/src" -type f | wc -l) files into $ROOT/src"
