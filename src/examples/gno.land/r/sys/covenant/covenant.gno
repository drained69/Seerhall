// Package covenant binds session keys to policy realms.
//
// A master account binds one of its sessions to a policy realm. From then
// on, every vm/exec (MsgCall) and vm/run (MsgRun) that the session signs is
// checked by the VM keeper against that policy:
//
//	Before(...)   runs before the message; a non-empty string rejects it.
//	Snapshot(...) runs before the message; its result is handed to After.
//	After(...)    runs after the message; a non-empty string rejects it and
//	              the whole transaction is reverted.
//
// Policies are ordinary realms whose hook functions are non-crossing, so
// they are pure: they can read any realm's public state but cannot write
// any, and their source is on-chain for humans and agents to audit.
//
// Only the master key itself can bind or unbind. A session can never
// change its own policy, even with AllowPaths "*".
//
// Each binding is mirrored into a realm-scoped chain param,
// "vm:gno.land/r/sys/covenant:bind:<master>/<session>", which the keeper
// reads with a single store lookup: sessions without a covenant pay no VM
// execution for the check.
package covenant

import (
	"chain"
	"chain/params"
	"chain/runtime"
	"strings"

	"gno.land/p/nt/avl/v0"
)

const (
	BoundEvent   = "CovenantBound"
	UnboundEvent = "CovenantUnbound"

	// ParamPrefix is the realm-param key prefix the VM keeper reads.
	// Keep in sync with gno.land/pkg/sdk/vm/keeper_covenant.go.
	ParamPrefix = "bind:"

	maxPolicyPathLen = 256
)

// bindings: "<master>/<session>" -> policy realm path.
var bindings avl.Tree

func key(master, session address) string {
	return master.String() + "/" + session.String()
}

// Bind attaches the policy realm at policyPath to the caller's session.
// Binding may happen before the session exists, so the master can bind
// first and create the session afterwards (no unguarded window), or put
// both messages in a single transaction.
func Bind(cur realm, session address, policyPath string) {
	master := assertMaster(cur)
	if !session.IsValid() {
		panic("invalid session address")
	}
	if err := validatePolicyPath(policyPath); err != "" {
		panic(err)
	}
	bindings.Set(key(master, session), policyPath)
	params.SetString(ParamPrefix+key(master, session), policyPath)
	chain.Emit(BoundEvent,
		"master", master.String(),
		"session", session.String(),
		"policy", policyPath,
	)
}

// Unbind removes the policy from the caller's session. The session is not
// revoked; use gnokey session revoke for that.
func Unbind(cur realm, session address) {
	master := assertMaster(cur)
	if _, ok := bindings.Remove(key(master, session)); !ok {
		panic("no covenant bound to this session")
	}
	params.SetString(ParamPrefix+key(master, session), "") // "" = unbound
	chain.Emit(UnboundEvent,
		"master", master.String(),
		"session", session.String(),
	)
}

// PolicyOf returns the policy realm bound to (master, session), or "".
// (The keeper reads the mirrored param instead; this is for clients.)
func PolicyOf(master, session address) string {
	v := bindings.Get(key(master, session))
	if v == nil {
		return ""
	}
	return v.(string)
}

// assertMaster requires a direct call signed by the master key: not a
// session, not a realm, not a maketx-run script.
func assertMaster(cur realm) address {
	if _, _, _, isSession := runtime.GetSessionInfo(); isSession {
		panic("covenant: sessions cannot bind or unbind policies")
	}
	prev := cur.Previous()
	if !prev.IsUserCall() {
		panic("covenant: must be called directly by the master account")
	}
	return prev.Address()
}

func validatePolicyPath(p string) string {
	if p == "" || len(p) > maxPolicyPathLen {
		return "invalid policy path length"
	}
	if !strings.HasPrefix(p, runtime.ChainDomain()+"/r/") {
		return "policy must be a realm path (" + runtime.ChainDomain() + "/r/...)"
	}
	for _, c := range p {
		ok := c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' ||
			c == '_' || c == '-' || c == '.' || c == '/'
		if !ok {
			return "invalid characters in policy path"
		}
	}
	if strings.Contains(p, "//") || strings.HasSuffix(p, "/") {
		return "invalid policy path"
	}
	return ""
}

func Render(path string) string {
	if path == "" {
		var sb strings.Builder
		sb.WriteString("# Covenant\n\n")
		sb.WriteString("Programmable session keys: each binding below routes every message a session signs through a policy realm.\n\n")
		sb.WriteString("| master / session | policy |\n|---|---|\n")
		bindings.Iterate("", "", func(k string, v any) bool {
			sb.WriteString("| `" + k + "` | [" + v.(string) + "](/" + strings.TrimPrefix(v.(string), "gno.land/") + ") |\n")
			return false
		})
		return sb.String()
	}
	return "not found"
}
