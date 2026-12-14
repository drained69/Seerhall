# shellcheck shell=bash
# Sets up a terminal for playing and administering Seerhall on gno.land
# mainnet (or the Onyx testnet with NETWORK=onyx).
# Source it from the repository root, in bash or zsh:
#
#   source scripts/env.sh
#
# It puts the tools from scripts/setup.sh on PATH and sets:
#   PKG  the hall realm path (from NS, default: the live deployment)
#   RPC  the network's RPC; WEB its gnoweb
#   NET  the gnokey flags for that network, as an array: use "${NET[@]}"
#
#   gnokey maketx call -pkgpath $PKG -func Forecast -args 1 -args 70 "${NET[@]}" <key>

if [ ! -x .work/bin/gnokey ]; then
  echo "run this from the repository root, after scripts/setup.sh" >&2
  return 1 2>/dev/null || exit 1
fi
export PATH="$PWD/.work/bin:$PATH"
export NS="${NS:-g10y4q0lhfkynwmnsg5vwme0558l38ez94t39epw}"
export PKG="gno.land/r/$NS/seerhall/hall"
if [ "${NETWORK:-mainnet}" = onyx ]; then
  export RPC="https://rpc.onyx.testnets.gno.land:443" CHAINID="onyx-1" WEB="https://onyx.testnets.gno.land"
else
  export RPC="https://rpc.gno.land:443" CHAINID="gnoland-1" WEB="https://gno.land"
fi
# 50M gas at the minimum price (1 ugnot per 1000 gas) is 0.05 GNOT; pay twice
# that so transactions still go through if the price rises.
# shellcheck disable=SC2034 # NET is used by the shell that sources this file
NET=(-gas-fee 100000ugnot -gas-wanted 50000000 -broadcast -chainid "$CHAINID" -remote "$RPC")
echo "Seerhall on $CHAINID: $PKG"
echo "page: $WEB/r/$NS/seerhall/hall"
