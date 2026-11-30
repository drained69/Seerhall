// Package foo20guard is an example Covenant policy for an agent that may
// use foo20's Faucet and Transfer and nothing else.
//
// Bind it to a session with your master key:
//
//	gnokey maketx call -pkgpath gno.land/r/sys/covenant -func Bind \
//	    -args <session address> -args gno.land/r/demo/covenant/foo20guard ...
package foo20guard

import (
	"gno.land/p/demo/covenant/v0"
	"gno.land/r/demo/covenant/killswitch"
	"gno.land/r/demo/defi/foo20"
)

const foo = "gno.land/r/demo/defi/foo20"

func policy() *covenant.Policy {
	return covenant.New("foo20 agent").
		Require(
			covenant.Switch("killswitch", killswitch.Engaged),
			covenant.Allow(foo+".Faucet", foo+".Transfer"),
			covenant.ArgMaxInt(foo, "Transfer", 1, 1_000_000), // 100 FOO per transfer
			covenant.NoSend(),
		).
		Guard(covenant.MaxDrawdownBps("FOO", foo20.BalanceOf, 1000)) // 10% per message
}

func Before(master, session address, kind, pkgPath, fn string, args []string, send string) string {
	return policy().Before(master, session, kind, pkgPath, fn, args, send)
}

func Snapshot(master, session address) string {
	return policy().Snapshot(master, session)
}

func After(master, session address, kind, pkgPath, fn string, args []string, send string, snapshot string) string {
	return policy().After(master, session, kind, pkgPath, fn, args, send, snapshot)
}

func Render(path string) string {
	return policy().Markdown()
}
