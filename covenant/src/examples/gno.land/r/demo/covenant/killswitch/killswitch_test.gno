package killswitch

import (
	"strings"
	"testing"

	"gno.land/p/nt/testutils/v0"
	"gno.land/p/nt/uassert/v0"
)

func TestSwitch(cur realm, t *testing.T) {
	alice := testutils.TestAddress("alice")
	bob := testutils.TestAddress("bob")

	testing.SetRealm(testing.NewUserRealm(alice))
	uassert.False(t, Engaged(alice))
	Engage(cross(cur))
	uassert.True(t, Engaged(alice))
	uassert.False(t, Engaged(bob), "switches are per account")
	uassert.True(t, strings.Contains(Render(alice.String()), "ENGAGED"))

	Release(cross(cur))
	uassert.False(t, Engaged(alice))

	testing.SetRealm(testing.NewCodeRealm("gno.land/r/evil/dapp"))
	uassert.AbortsWithMessage(t, cur, "killswitch: must be called directly by the account", func() {
		Release(cross(cur))
	})
}
