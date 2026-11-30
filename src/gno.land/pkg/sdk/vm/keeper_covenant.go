package vm

// Covenant: programmable session keys.
//
// A session's AllowPaths can only say "this realm". Its SpendLimit only
// bounds native coins leaving the master's bank balance. Neither covers
// realm-held assets (GRC20, GRC721, votes, game state), which key on the
// caller address — and for a session-signed tx the caller is the master.
//
// Covenant lets a master bind a session to a policy realm (via the sys
// realm gno.land/r/sys/covenant). For every MsgCall / MsgRun signed by a
// bound session, the keeper runs, in DeliverTx and on the tx's own gas:
//
//	policy.Before(master, session, kind, pkgPath, fn, args, send) string
//	policy.Snapshot(master, session) string
//	<the message>
//	policy.After(master, session, kind, pkgPath, fn, args, send, snapshot) string
//
// A non-empty string from Before/After rejects the message; msg execution
// is cache-wrapped, so an After rejection reverts everything the message
// did. Any panic, missing function or missing policy realm also rejects
// (fail-closed). Hook functions are non-crossing, so policies are pure:
// they can read any realm's state but write none.
//
// Unlike the "realm-level auth callbacks" rejected in tm2 ADR-002, nothing
// here runs in the AnteHandler or in CheckTx: the cost is metered gas paid
// by the session's own transaction, and only bound sessions pay it.

import (
	"fmt"
	"strconv"
	"strings"

	gno "github.com/gnolang/gno/gnovm/pkg/gnolang"
	"github.com/gnolang/gno/gnovm/stdlibs"
	"github.com/gnolang/gno/tm2/pkg/crypto"
	"github.com/gnolang/gno/tm2/pkg/sdk"
	"github.com/gnolang/gno/tm2/pkg/std"
	"github.com/gnolang/gno/tm2/pkg/store"
)

// covenantRealmSuffix is joined to the chain domain. A follow-up should make
// this a VM param (like SysCLAPkgPath) so governance can relocate or disable it.
const covenantRealmSuffix = "/r/sys/covenant"

// covenantParamPrefix must match ParamPrefix in r/sys/covenant. The realm
// mirrors each binding into "vm:<covenant realm>:bind:<master>/<session>".
const covenantParamPrefix = "bind:"

// covenantMsg describes a session-signed vm message to its policy.
type covenantMsg struct {
	policy  string
	master  crypto.Address
	session crypto.Address
	kind    string // "call" | "run"
	pkgPath string
	fn      string
	args    []string
	send    std.Coins

	snapshot string
}

// covenantPolicy returns the policy realm bound to the session signing for
// caller, or "" (also for master signatures). It is a single param-store
// read: unbound sessions never run Gno code for Covenant.
func (vm *VMKeeper) covenantPolicy(ctx sdk.Context, caller crypto.Address) (string, crypto.Address) {
	sess := getSessionAccount(ctx, caller)
	if sess == nil {
		return "", crypto.Address{}
	}
	sessionAddr := sess.(std.Account).GetAddress()
	key := "vm:" + vm.GetParams(ctx).ChainDomain + covenantRealmSuffix + ":" +
		covenantParamPrefix + caller.String() + "/" + sessionAddr.String()
	var policy string
	vm.prmk.GetString(ctx, key, &policy)
	return policy, sessionAddr
}

// covenantBefore runs Before and Snapshot of the policy bound to the
// signing session (if any) and returns the guard that covenantAfter must be
// called with once the message succeeded. It returns (nil, nil) when the
// signer is not a bound session.
func (vm *VMKeeper) covenantBefore(ctx sdk.Context, caller crypto.Address,
	kind, pkgPath, fn string, args []string, send std.Coins,
) (g *covenantMsg, err error) {
	policy, sessionAddr := vm.covenantPolicy(ctx, caller)
	if policy == "" {
		return nil, nil
	}
	g = &covenantMsg{
		policy: policy, master: caller, session: sessionAddr,
		kind: kind, pkgPath: pkgPath, fn: fn, args: args, send: send,
	}
	// One fork, one machine, one import for both pre-state hooks; Snapshot
	// is skipped when Before already rejected.
	res, err := vm.evalRealmStrings(ctx, caller, policy,
		func(i int, r string) bool { return i == 0 && r != "" },
		"x.Before("+g.hookArgs()+")",
		fmt.Sprintf("x.Snapshot(%s, %s)",
			strconv.Quote(caller.String()), strconv.Quote(sessionAddr.String())),
	)
	if err != nil {
		return nil, covenantErr(policy+" Before/Snapshot", err)
	}
	if res[0] != "" {
		return nil, covenantDenied(policy, "Before", res[0])
	}
	g.snapshot = res[1]
	return g, nil
}

// covenantAfter runs the post-condition. A rejection is returned as an
// error, which makes baseapp discard the message's cached writes.
func (vm *VMKeeper) covenantAfter(ctx sdk.Context, g *covenantMsg) error {
	if g == nil {
		return nil
	}
	res, err := vm.evalRealmStrings(ctx, g.master, g.policy, nil,
		"x.After("+g.hookArgs()+", "+strconv.Quote(g.snapshot)+")")
	if err != nil {
		return covenantErr(g.policy+".After", err)
	}
	if res[0] != "" {
		return covenantDenied(g.policy, "After", res[0])
	}
	return nil
}

// forkGnoStore layers a throwaway gno store over parent, backed by ctx's
// (already cache-wrapped) base and iavl stores. Mirrors
// newGnoTransactionStore's gas configuration.
func (vm *VMKeeper) forkGnoStore(ctx sdk.Context, parent gno.TransactionStore) gno.TransactionStore {
	gctx := ctx.GasContext()
	if gctx != nil {
		cfg := gctx.Config
		vm.GetParams(ctx).ApplyToGasConfig(&cfg)
		gctx = &store.GasContext{Meter: gctx.Meter, Config: cfg}
	}
	return parent.BeginTransaction(ctx.Store(vm.baseKey), ctx.Store(vm.iavlKey), gctx, ctx.GasMeter())
}

func (g *covenantMsg) hookArgs() string {
	var sb strings.Builder
	sb.WriteString(strconv.Quote(g.master.String()))
	sb.WriteString(", ")
	sb.WriteString(strconv.Quote(g.session.String()))
	sb.WriteString(", ")
	sb.WriteString(strconv.Quote(g.kind))
	sb.WriteString(", ")
	sb.WriteString(strconv.Quote(g.pkgPath))
	sb.WriteString(", ")
	sb.WriteString(strconv.Quote(g.fn))
	sb.WriteString(", []string{")
	for i, a := range g.args {
		if i > 0 {
			sb.WriteString(", ")
		}
		sb.WriteString(strconv.Quote(a))
	}
	sb.WriteString("}, ")
	sb.WriteString(strconv.Quote(g.send.String()))
	return sb.String()
}

// evalRealmStrings imports pkgPath as `x` and evaluates exprs in order on
// one machine; each must yield exactly one string. stop may end early. It runs with the tx gas meter and the session
// context, so policies see GetSessionInfo() and OriginCaller == master.
// Panics (including a missing package or function) become errors; out of
// gas re-panics so baseapp fails the tx as usual.
//
// Purity: a non-crossing call into a realm borrows that realm's storage
// context, so a hook *could* write its own package state (and anyone can
// call a policy's exported hooks via MsgRun). To make policies pure by
// construction, evaluation runs on a fork: a cache-wrap of the message's
// multistore plus a child gno store layered on the current tx store (so it
// sees everything the message did so far), with a private event logger.
// The fork is never written back; only gas is charged.
func (vm *VMKeeper) evalRealmStrings(ctx sdk.Context, caller crypto.Address,
	pkgPath string, stop func(i int, r string) bool, exprs ...string,
) (res []string, err error) {
	chainDomain := vm.GetParams(ctx).ChainDomain
	defer doRecoverNoMachine(&err)
	sessionAcc := getSessionAccount(ctx, caller)
	parent := vm.getGnoTransactionStore(ctx)
	ctx = ctx.
		WithMultiStore(ctx.MultiStore().MultiCacheWrap()).
		WithEventLogger(sdk.NewEventLogger())
	store := vm.forkGnoStore(ctx, parent)
	if store.GetPackage(pkgPath, false) == nil {
		return nil, fmt.Errorf("package %q not found", pkgPath)
	}
	msgCtx := stdlibs.ExecContext{
		ChainID:         ctx.ChainID(),
		ChainDomain:     chainDomain,
		Height:          ctx.BlockHeight(),
		Timestamp:       ctx.BlockTime().Unix(),
		OriginCaller:    caller.Bech32(),
		OriginSendSpent: new(std.Coins),
		Banker:          NewSDKBanker(vm, ctx),
		Params:          NewSDKParams(vm.prmk, ctx),
		EventLogger:     ctx.EventLogger(),
		SessionAccount:  sessionAcc,
	}
	preAlloc := gno.NewAllocator(maxAllocTx)
	preAlloc.SetGasMeter(ctx.GasMeter())
	store.SetPreprocessAllocator(preAlloc)
	defer store.SetPreprocessAllocator(nil)
	m := gno.NewMachineWithOptions(gno.MachineOptions{
		PkgPath:            "",
		Output:             vm.Output,
		Store:              store,
		Context:            msgCtx,
		Alloc:              store.GetAllocator(),
		GasMeter:           ctx.GasMeter(),
		BoundedPanicRender: true,
	})
	defer m.Release()
	defer doRecover(m, &err)

	mpv := gno.NewPackageNode("main", "main", nil).NewPackage(m.Alloc)
	m.SetActivePackage(mpv)
	m.RunDeclaration(gno.ImportD("x", pkgPath))
	for i, expr := range exprs {
		ret := m.Eval(m.MustParseExpr(expr))
		if len(ret) != 1 || ret[0].T == nil || ret[0].T.Kind() != gno.StringKind {
			return nil, fmt.Errorf("%s: expected a single string result", expr[:strings.IndexByte(expr, '(')])
		}
		res = append(res, ret[0].GetString())
		if stop != nil && stop(i, res[i]) {
			break
		}
	}
	return res, nil
}

// ErrUnauthorizedUser treats its argument as a format string; policy-chosen
// text must not be interpreted as verbs.
func covenantErr(what string, err error) error {
	return ErrUnauthorizedUser(escapeFmt(fmt.Sprintf("covenant: %s failed (fail-closed): %v", what, err)))
}

func covenantDenied(policy, hook, reason string) error {
	if len(reason) > maxCovenantReason {
		reason = reason[:maxCovenantReason] + "..."
	}
	return ErrUnauthorizedUser(escapeFmt(fmt.Sprintf("covenant: %s.%s denied: %s", policy, hook, reason)))
}

const maxCovenantReason = 512

func escapeFmt(s string) string { return strings.ReplaceAll(s, "%", "%%") }
