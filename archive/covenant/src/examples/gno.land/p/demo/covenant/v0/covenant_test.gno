package covenant

import (
	"strings"
	"testing"
)

const (
	master  = address("g1jg8mtutu9khhfwc4nxmuhcpftf0pajdhfvsqf5")
	session = address("g1sss8mtutu9khhfwc4nxmuhcpftf0pajdhfvsqf")
	tok     = "gno.land/r/demo/defi/foo20"
	other   = "gno.land/r/evil/drain"
)

func testPolicy() *Policy {
	return testPolicyWith(func(address) int64 { return 0 })
}

func testPolicyWith(bal BalanceFunc) *Policy {
	return New("test").
		Require(
			Allow(tok+".Transfer", tok+".Faucet", "gno.land/r/demo/swap.*"),
			ArgMaxInt(tok, "Transfer", 1, 100),
			ArgOneOf(tok, "Transfer", 0, "g1friend"),
			NoSend(),
		).
		Guard(MaxDrawdownBps("FOO", bal, 1000), MaxLoss("FOO-abs", bal, 150))
}

func before(p *Policy, kind, pkg, fn, send string, args ...string) string {
	return p.Before(master, session, kind, pkg, fn, args, send)
}

func expectReason(t *testing.T, got, want string) {
	t.Helper()
	if want == "" {
		if got != "" {
			t.Fatalf("expected allow, got %q", got)
		}
		return
	}
	if !strings.Contains(got, want) {
		t.Fatalf("expected reason containing %q, got %q", want, got)
	}
}

func TestBefore(t *testing.T) {
	p := testPolicy()
	expectReason(t, before(p, "call", tok, "Transfer", "", "g1friend", "100"), "")
	expectReason(t, before(p, "call", tok, "Faucet", ""), "")
	expectReason(t, before(p, "call", "gno.land/r/demo/swap", "Anything", ""), "")
	expectReason(t, before(p, "call", "gno.land/r/demo/swapper", "X", ""), "target not allowed") // prefix attack
	expectReason(t, before(p, "call", tok, "Approve", "", "g1friend", "1"), "target not allowed: "+tok+".Approve")
	expectReason(t, before(p, "call", other, "Transfer", ""), "target not allowed")
	expectReason(t, before(p, "call", tok, "Transfer", "", "g1friend", "101"), "exceeds max 100")
	expectReason(t, before(p, "call", tok, "Transfer", "", "g1friend", "1e3"), "not an integer")
	expectReason(t, before(p, "call", tok, "Transfer", "", "g1friend"), "missing argument #1")
	expectReason(t, before(p, "call", tok, "Transfer", "", "g1stranger", "1"), "is not allowed")
	expectReason(t, before(p, "call", tok, "Faucet", "5ugnot"), "attaching coins")
	expectReason(t, before(p, "run", "gno.land/e/g1x/run", "main", ""), "vm/run is not allowed")
	expectReason(t, before(p, "bogus", tok, "Faucet", ""), "unknown message kind")
	expectReason(t, before(p.AllowRun(), "run", "gno.land/e/g1x/run", "main", ""), "target not allowed")
}

func TestGuards(t *testing.T) {
	balances := map[address]int64{}
	p := testPolicyWith(func(a address) int64 { return balances[a] })
	balances[master] = 1000
	snap := p.Snapshot(master, session)

	after := func() string {
		return p.After(master, session, "call", tok, "Transfer", []string{"g1friend", "1"}, "", snap)
	}
	balances[master] = 900 // -10%: at the limit, allowed
	expectReason(t, after(), "")
	balances[master] = 899 // -10.1%
	expectReason(t, after(), "FOO drawdown above 10% (1000 -> 899)")
	balances[master] = 2000 // gains are always fine
	expectReason(t, after(), "")

	balances[master] = 100_000
	snap = p.Snapshot(master, session)
	balances[master] = 99_849 // -151: within 10% but above the absolute cap
	expectReason(t, after(), "FOO-abs loss 151 exceeds max 150")

	expectReason(t, p.After(master, session, "call", tok, "Transfer", nil, "", "garbage"), "corrupt snapshot")
	expectReason(t, p.After(master, session, "call", tok, "Transfer", nil, "", snap+"1:x"), "corrupt snapshot")
}

func TestSnapshotEncoding(t *testing.T) {
	weird := "a:b\x00c:"
	p := New("enc").Guard(
		Invariant("weird", func(address) string { return weird },
			func(m Msg, b string) string {
				if b != weird {
					return "mismatch: " + b
				}
				return ""
			}),
		Invariant("empty", func(address) string { return "" },
			func(m Msg, b string) string {
				if b != "" {
					return "mismatch"
				}
				return ""
			}),
	)
	snap := p.Snapshot(master, session)
	expectReason(t, p.After(master, session, "call", tok, "X", nil, "", snap), "")
}

func TestSwitchAndCustom(t *testing.T) {
	on := false
	p := New("switch").Require(
		Switch("panic button", func(address) bool { return on }),
		Custom("no zero-arg calls", func(m Msg) string {
			if len(m.Args) == 0 {
				return "need args"
			}
			return ""
		}),
	)
	expectReason(t, before(p, "call", tok, "Transfer", "", "x"), "")
	expectReason(t, before(p, "call", tok, "Transfer", ""), "need args")
	on = true
	expectReason(t, before(p, "call", tok, "Transfer", "", "x"), "kill switch engaged: panic button")
}

func TestDeny(t *testing.T) {
	p := New("deny").Require(Deny("gno.land/r/sys/covenant.*", tok+".Approve"))
	expectReason(t, before(p, "call", "gno.land/r/sys/covenant", "Unbind", ""), "target denied")
	expectReason(t, before(p, "call", tok, "Approve", ""), "target denied")
	expectReason(t, before(p, "call", tok, "Transfer", ""), "")
}

func TestMulDivAndBps(t *testing.T) {
	if got := mulDiv(9_000_000_000_000_000_000, 10_000, 10_000); got != 9_000_000_000_000_000_000 {
		t.Fatalf("mulDiv overflow: %d", got)
	}
	if got := mulDiv(1000, 1000, 10_000); got != 100 {
		t.Fatalf("mulDiv: %d", got)
	}
	for bps, want := range map[int64]string{0: "0%", 500: "5%", 1050: "10.5%", 1: "0.01%", 10_000: "100%"} {
		if got := bpsString(bps); got != want {
			t.Fatalf("bpsString(%d) = %q, want %q", bps, got, want)
		}
	}
}

func TestMarkdown(t *testing.T) {
	md := testPolicy().Markdown()
	for _, want := range []string{
		"# Covenant policy: test",
		"vm/run scripts are **denied**",
		"`" + tok + ".Transfer` argument #1 ≤ 100",
		"`FOO` balance may drop by at most 10% per message",
		"`FOO-abs` balance may drop by at most 150 per message",
	} {
		if !strings.Contains(md, want) {
			t.Fatalf("markdown missing %q:\n%s", want, md)
		}
	}
}
