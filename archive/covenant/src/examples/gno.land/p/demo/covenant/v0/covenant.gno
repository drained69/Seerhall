// Package covenant is a library for writing Covenant session policies.
//
// A Covenant policy is a realm exporting three non-crossing hooks that the
// VM keeper calls for every message signed by a bound session key:
//
//	func Before(master, session address, kind, pkgPath, fn string, args []string, send string) string
//	func Snapshot(master, session address) string
//	func After(master, session address, kind, pkgPath, fn string, args []string, send string, snapshot string) string
//
// An empty string allows; anything else rejects with that reason. After
// runs once the message has executed; a rejection reverts the message.
// Hooks are evaluated on a discarded fork of state, so they are pure.
//
// This package composes such hooks from small, auditable pieces:
//
//	func policy() *covenant.Policy {
//		return covenant.New("trading agent").
//			Require(
//				covenant.Allow(swap+".Swap", swap+".Collect"),
//				covenant.ArgMaxInt(swap, "Swap", 1, 50_000_000),
//				covenant.NoSend(),
//				covenant.HoursUTC(9, 17),
//			).
//			Guard(covenant.MaxDrawdownBps("FOO", foo20.BalanceOf, 500))
//	}
//
//	func Before(master, session address, kind, pkgPath, fn string, args []string, send string) string {
//		return policy().Before(master, session, kind, pkgPath, fn, args, send)
//	}
//	// ... Snapshot and After likewise, plus Render returning policy().Markdown().
//
// Build the policy inside each hook (as above) rather than storing it in a
// package variable: it then never persists foreign function values, and the
// realm's source is the whole truth about what it enforces.
package covenant

import (
	"strconv"
	"strings"
)

// Msg is the session-signed message being checked.
type Msg struct {
	Master  address
	Session address
	Kind    string // "call" (vm/exec) or "run" (vm/run)
	PkgPath string
	Func    string // "main" for runs
	Args    []string
	Send    string // coins, e.g. "1000ugnot"; "" when none
}

// Target returns "<pkgPath>.<Func>".
func (m Msg) Target() string { return m.PkgPath + "." + m.Func }

// Rule is a pre-condition. It returns "" to allow or a reason to reject.
type Rule interface {
	Check(m Msg) string
	Describe() string
}

// Guard is a post-condition over state: it snapshots before the message
// and checks after it.
type Guard interface {
	Snapshot(master address) string
	Check(m Msg, snapshot string) string
	Describe() string
}

// Policy is a named set of rules (all must pass) and guards (all must pass).
// Runs ("vm/run" messages, i.e. arbitrary code) are denied unless AllowRun
// is set, because a run can do anything a call can, without a Func to
// match rules on.
type Policy struct {
	name     string
	rules    []Rule
	guards   []Guard
	allowRun bool
}

func New(name string) *Policy { return &Policy{name: name} }

func (p *Policy) Require(rs ...Rule) *Policy {
	p.rules = append(p.rules, rs...)
	return p
}

func (p *Policy) Guard(gs ...Guard) *Policy {
	p.guards = append(p.guards, gs...)
	return p
}

// AllowRun lets the session submit vm/run scripts. Rules still see them
// (Kind "run", Func "main"); guards still check their effects.
func (p *Policy) AllowRun() *Policy {
	p.allowRun = true
	return p
}

func (p *Policy) Before(master, session address, kind, pkgPath, fn string, args []string, send string) string {
	m := Msg{master, session, kind, pkgPath, fn, args, send}
	if kind == "run" && !p.allowRun {
		return "vm/run is not allowed by policy " + strconv.Quote(p.name)
	}
	if kind != "call" && kind != "run" {
		return "unknown message kind " + strconv.Quote(kind)
	}
	for _, r := range p.rules {
		if reason := r.Check(m); reason != "" {
			return reason
		}
	}
	return ""
}

// Snapshot concatenates every guard's snapshot, length-prefixed, so guard
// output can contain any byte.
func (p *Policy) Snapshot(master, session address) string {
	var sb strings.Builder
	for _, g := range p.guards {
		s := g.Snapshot(master)
		sb.WriteString(strconv.Itoa(len(s)))
		sb.WriteString(":")
		sb.WriteString(s)
	}
	return sb.String()
}

func (p *Policy) After(master, session address, kind, pkgPath, fn string, args []string, send string, snapshot string) string {
	m := Msg{master, session, kind, pkgPath, fn, args, send}
	parts, ok := splitSnapshot(snapshot, len(p.guards))
	if !ok {
		return "corrupt snapshot"
	}
	for i, g := range p.guards {
		if reason := g.Check(m, parts[i]); reason != "" {
			return reason
		}
	}
	return ""
}

func splitSnapshot(s string, n int) ([]string, bool) {
	out := make([]string, 0, n)
	for i := 0; i < n; i++ {
		colon := strings.IndexByte(s, ':')
		if colon < 0 {
			return nil, false
		}
		l, err := strconv.Atoi(s[:colon])
		if err != nil || l < 0 || colon+1+l > len(s) {
			return nil, false
		}
		out = append(out, s[colon+1:colon+1+l])
		s = s[colon+1+l:]
	}
	return out, s == ""
}

// Markdown renders the policy for humans (and agents) to audit, e.g. from
// the policy realm's Render.
func (p *Policy) Markdown() string {
	var sb strings.Builder
	sb.WriteString("# Covenant policy: " + p.name + "\n\n")
	sb.WriteString("Every message a bound session signs must satisfy all of the following.\n\n")
	sb.WriteString("## Before the message\n\n")
	if p.allowRun {
		sb.WriteString("- vm/run scripts are allowed\n")
	} else {
		sb.WriteString("- vm/run scripts are **denied**\n")
	}
	for _, r := range p.rules {
		sb.WriteString("- " + r.Describe() + "\n")
	}
	sb.WriteString("\n## After the message (otherwise it is reverted)\n\n")
	if len(p.guards) == 0 {
		sb.WriteString("- (no post-conditions)\n")
	}
	for _, g := range p.guards {
		sb.WriteString("- " + g.Describe() + "\n")
	}
	return sb.String()
}
