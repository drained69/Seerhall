// Package killswitch is a per-account pause button for Covenant policies.
//
// A master flips its own switch with a direct call signed by the master
// key. Sessions can never flip it (not even "*" sessions), so a hijacked
// agent cannot turn its own brakes off. Policies read it with
// covenant.Switch("killswitch", killswitch.Engaged).
package killswitch

import (
	"chain"
	"chain/runtime"

	"gno.land/p/nt/avl/v0"
)

var engaged avl.Tree // master address -> true

// Engage pauses every session whose policy reads this switch.
func Engage(cur realm) {
	m := assertMaster(cur)
	engaged.Set(m.String(), true)
	chain.Emit("KillSwitch", "master", m.String(), "engaged", "true")
}

// Release resumes them.
func Release(cur realm) {
	m := assertMaster(cur)
	engaged.Remove(m.String())
	chain.Emit("KillSwitch", "master", m.String(), "engaged", "false")
}

// Engaged reports whether master's switch is engaged.
func Engaged(master address) bool {
	return engaged.Has(master.String())
}

func assertMaster(cur realm) address {
	if _, _, _, isSession := runtime.GetSessionInfo(); isSession {
		panic("killswitch: sessions cannot flip the switch")
	}
	prev := cur.Previous()
	if !prev.IsUserCall() {
		panic("killswitch: must be called directly by the account")
	}
	return prev.Address()
}

func Render(path string) string {
	if path != "" {
		if Engaged(address(path)) {
			return "**ENGAGED**: all covenant sessions of `" + path + "` are paused."
		}
		return "released: sessions of `" + path + "` run under their policies."
	}
	return "# Kill switch\n\nCall `Engage` with your master key to pause every Covenant session that reads this switch; `Release` to resume. Sessions cannot flip it.\n\nView an account: `:<address>`."
}
