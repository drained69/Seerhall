package covenant

import (
	"strings"
	"testing"

	"gno.land/p/nt/testutils/v0"
	"gno.land/p/nt/uassert/v0"
)

var (
	alice   = testutils.TestAddress("alice")
	bob     = testutils.TestAddress("bob")
	sessA   = testutils.TestAddress("alice-agent")
	policyA = "gno.land/r/demo/covenant/foo20guard"
)

func TestBindAndUnbind(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	Bind(cross(cur), sessA, policyA)
	uassert.Equal(t, policyA, PolicyOf(alice, sessA))
	uassert.Equal(t, "", PolicyOf(bob, sessA), "bindings are per master")

	// Rebinding replaces.
	Bind(cross(cur), sessA, "gno.land/r/demo/covenant/other")
	uassert.Equal(t, "gno.land/r/demo/covenant/other", PolicyOf(alice, sessA))

	// Another master cannot unbind alice's session.
	testing.SetRealm(testing.NewUserRealm(bob))
	uassert.AbortsWithMessage(t, cur, "no covenant bound to this session", func() {
		Unbind(cross(cur), sessA)
	})
	uassert.Equal(t, "gno.land/r/demo/covenant/other", PolicyOf(alice, sessA))

	testing.SetRealm(testing.NewUserRealm(alice))
	Unbind(cross(cur), sessA)
	uassert.Equal(t, "", PolicyOf(alice, sessA))
}

func TestBindValidation(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	for _, bad := range []string{"", "gno.land/p/demo/covenant/v0", "gno.land/r/x\")+evil(\"", "gno.land/r/a b",
		"gno.land/p/x/r/y", "evil.land/r/x", "gno.land/r/x|y", "gno.land/r/x](javascript:y)", "gno.land/r/x//y", "gno.land/r/x/"} {
		uassert.AbortsContains(t, cur, "", func() { Bind(cross(cur), sessA, bad) }, "path "+bad)
	}
	uassert.AbortsWithMessage(t, cur, "invalid session address", func() {
		Bind(cross(cur), address("nope"), policyA)
	})
}

func TestBindRequiresDirectUserCall(cur realm, t *testing.T) {
	// A realm (e.g. a malicious dApp the master interacts with) cannot bind
	// on the master's behalf.
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/evil/dapp"))
	uassert.AbortsWithMessage(t, cur, "covenant: must be called directly by the master account", func() {
		Bind(cross(cur), sessA, policyA)
	})
}

func TestRender(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	Bind(cross(cur), sessA, policyA)
	out := Render("")
	uassert.True(t, len(out) > 0)
	uassert.True(t, strings.Contains(out, alice.String()+"/"+sessA.String()))
	uassert.True(t, strings.Contains(out, "[gno.land/r/demo/covenant/foo20guard](/r/demo/covenant/foo20guard)"))
}
