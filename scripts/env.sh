# shellcheck shell=bash
# Sets up a terminal for playing and administering Seerhall on Onyx.
# Source it from the repository root, in bash or zsh:
#
#   source scripts/env.sh
#
# It puts the tools from scripts/setup.sh on PATH and sets:
#   PKG  the hall realm path (from NS, default: the live deployment)
#   NET  the gnokey flags for Onyx, as an array: use "${NET[@]}"
#
#   gnokey maketx call -pkgpath $PKG -func Forecast -args 1 -args 70 "${NET[@]}" <key>

if [ ! -x .work/bin/gnokey ]; then
  echo "run this from the repository root, after scripts/setup.sh" >&2
  return 1 2>/dev/null || exit 1
fi
export PATH="$PWD/.work/bin:$PATH"
export NS="${NS:-g10y4q0lhfkynwmnsg5vwme0558l38ez94t39epw}"
export PKG="gno.land/r/$NS/seerhall/hall"
export RPC="https://rpc.onyx.testnets.gno.land:443"
# shellcheck disable=SC2034 # NET is used by the shell that sources this file
NET=(-gas-fee 1000000ugnot -gas-wanted 50000000 -broadcast -chainid onyx-1 -remote "$RPC")
echo "Seerhall on Onyx: $PKG"
echo "page: https://onyx.testnets.gno.land/r/$NS/seerhall/hall"
