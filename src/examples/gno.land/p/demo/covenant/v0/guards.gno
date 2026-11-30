package covenant

import (
	"strconv"
	"strings"
)

// BalanceFunc reads a balance, e.g. foo20.BalanceOf, a GRC721 BalanceOf,
// or func(a address) int64 { return grc20reg.MustGet(key).BalanceOf(a) }.
type BalanceFunc func(owner address) int64

type balanceGuard struct {
	name    string
	balance BalanceFunc
	maxBps  int64 // max relative loss in basis points; -1 = unused
	maxAbs  int64 // max absolute loss; -1 = unused
}

// MaxDrawdownBps reverts any message that lowers the master's balance by
// more than maxBps basis points (1/100 of a percent) of what it was before
// the message. 0 forbids any decrease.
func MaxDrawdownBps(name string, balance BalanceFunc, maxBps int64) Guard {
	if maxBps < 0 || maxBps > 10_000 {
		panic("covenant: maxBps must be in [0, 10000]")
	}
	return balanceGuard{name, balance, maxBps, -1}
}

// MaxLoss reverts any message that lowers the master's balance by more
// than maxLoss units.
func MaxLoss(name string, balance BalanceFunc, maxLoss int64) Guard {
	if maxLoss < 0 {
		panic("covenant: maxLoss must be >= 0")
	}
	return balanceGuard{name, balance, -1, maxLoss}
}

func (g balanceGuard) Snapshot(master address) string {
	return strconv.FormatInt(g.balance(master), 10)
}

func (g balanceGuard) Check(m Msg, snapshot string) string {
	before, err := strconv.ParseInt(snapshot, 10, 64)
	if err != nil {
		return "corrupt snapshot for " + g.name
	}
	after := g.balance(m.Master)
	loss := before - after
	if loss <= 0 {
		return ""
	}
	if g.maxAbs >= 0 && loss > g.maxAbs {
		return g.name + " loss " + strconv.FormatInt(loss, 10) + " exceeds max " + strconv.FormatInt(g.maxAbs, 10) +
			" (" + strconv.FormatInt(before, 10) + " -> " + strconv.FormatInt(after, 10) + ")"
	}
	// loss*10000 > before*maxBps, written to avoid overflow on large balances.
	if g.maxBps >= 0 && loss > mulDiv(before, g.maxBps, 10_000) {
		return g.name + " drawdown above " + bpsString(g.maxBps) +
			" (" + strconv.FormatInt(before, 10) + " -> " + strconv.FormatInt(after, 10) + ")"
	}
	return ""
}

func (g balanceGuard) Describe() string {
	if g.maxAbs >= 0 {
		return "`" + g.name + "` balance may drop by at most " + strconv.FormatInt(g.maxAbs, 10) + " per message"
	}
	return "`" + g.name + "` balance may drop by at most " + bpsString(g.maxBps) + " per message"
}

type invariantGuard struct {
	name     string
	snapshot func(master address) string
	check    func(m Msg, before string) string
}

// Invariant is a fully custom post-condition: snapshot captures any state
// before the message, check compares it with the state after.
func Invariant(name string, snapshot func(master address) string, check func(m Msg, before string) string) Guard {
	return invariantGuard{name, snapshot, check}
}

func (g invariantGuard) Snapshot(master address) string   { return g.snapshot(master) }
func (g invariantGuard) Check(m Msg, before string) string { return g.check(m, before) }
func (g invariantGuard) Describe() string                  { return "invariant: " + g.name }

// mulDiv returns floor(a*b/c) for a >= 0, 0 <= b <= c, without overflow.
func mulDiv(a, b, c int64) int64 {
	q, r := a/c, a%c
	return q*b + r*b/c
}

func bpsString(bps int64) string {
	s := strconv.FormatInt(bps/100, 10)
	if rem := bps % 100; rem != 0 {
		frac := strconv.FormatInt(rem, 10)
		if rem < 10 {
			frac = "0" + frac
		}
		s += "." + strings.TrimSuffix(frac, "0")
	}
	return s + "%"
}
