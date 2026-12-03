package foo20guard

import (
	"strings"
	"testing"

	"gno.land/p/nt/testutils/v0"
	"gno.land/p/nt/uassert/v0"
	"gno.land/r/demo/covenant/killswitch"
)

var (
	master  = testutils.TestAddress("master")
	session = testutils.TestAddress("session")
	friend  = testutils.TestAddress("friend")
)

func before(fn string, args ...string) string {
	return Before(master, session, "call", foo, fn, args, "")
}

func TestBeforeAllowlistAndCaps(t *testing.T) {
	uassert.Equal(t, "", before("Faucet"))
	uassert.Equal(t, "", before("Transfer", friend.String(), "1000000"))

	for _, c := range []struct{ name, got, want string }{
		{"cap", before("Transfer", friend.String(), "1000001"), "exceeds max 1000000"},
		{"non-integer", before("Transfer", friend.String(), "1e9"), "is not an integer"},
		{"hex", before("Transfer", friend.String(), "0x10"), "is not an integer"},
		{"missing amount", before("Transfer", friend.String()), "missing argument #1"},
		{"approve", before("Approve", friend.String(), "1"), "target not allowed"},
		{"other realm", Before(master, session, "call", "gno.land/r/demo/defi/bar20", "Transfer", nil, ""), "target not allowed"},
		{"prefix attack", Before(master, session, "call", foo+"x", "Faucet", nil, ""), "target not allowed"},
		{"coins", Before(master, session, "call", foo, "Faucet", nil, "1ugnot"), "attaching coins"},
		{"run", Before(master, session, "run", "gno.land/e/x/run", "main", nil, ""), "vm/run"},
		{"kind", Before(master, session, "bank", foo, "Faucet", nil, ""), "unknown message kind"},
	} {
		if !strings.Contains(c.got, c.want) {
			t.Errorf("%s: got %q, want it to contain %q", c.name, c.got, c.want)
		}
	}
}

func TestKillSwitch(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(master))
	killswitch.Engage(cross(cur))
	uassert.True(t, strings.Contains(before("Faucet"), "kill switch engaged"))
	// Other accounts' sessions are unaffected.
	uassert.Equal(t, "", Before(friend, session, "call", foo, "Faucet", nil, ""))
	testing.SetRealm(testing.NewUserRealm(master))
	killswitch.Release(cross(cur))
	uassert.Equal(t, "", before("Faucet"))
}

func TestSnapshotAfterRoundTrip(t *testing.T) {
	snap := Snapshot(master, session)
	uassert.Equal(t, "", After(master, session, "call", foo, "Faucet", nil, "", snap))
	r := After(master, session, "call", foo, "Faucet", nil, "", "garbage")
	uassert.True(t, r != "", "corrupt snapshot must fail closed")
}

func TestRender(t *testing.T) {
	md := Render("")
	for _, want := range []string{"foo20 agent", foo + ".Faucet", "≤ 1000000", "FOO", "10%"} {
		uassert.True(t, strings.Contains(md, want), "render missing "+want+":\n"+md)
	}
}
