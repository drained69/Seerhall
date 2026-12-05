package gnoclient

import (
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/gnolang/gno/gno.land/pkg/gnoland"
	"github.com/gnolang/gno/gno.land/pkg/gnoland/ugnot"
	"github.com/gnolang/gno/gno.land/pkg/integration"
	"github.com/gnolang/gno/gno.land/pkg/sdk/vm"
	"github.com/gnolang/gno/gnovm/pkg/gnoenv"
	rpcclient "github.com/gnolang/gno/tm2/pkg/bft/rpc/client"
	ctypes "github.com/gnolang/gno/tm2/pkg/bft/rpc/core/types"
	"github.com/gnolang/gno/tm2/pkg/crypto"
	"github.com/gnolang/gno/tm2/pkg/crypto/keys"
	"github.com/gnolang/gno/tm2/pkg/log"
	"github.com/gnolang/gno/tm2/pkg/sdk/auth"
	"github.com/gnolang/gno/tm2/pkg/std"
)

const (
	foo20Path    = "gno.land/r/demo/defi/foo20"
	covenantPath = "gno.land/r/sys/covenant"
	guardPath    = "gno.land/r/demo/covenant/foo20guard"
	// killswitchPath is the master-only pause button foo20guard reads.
	killswitchPath = "gno.land/r/demo/covenant/killswitch"
	// evilWritePath's Before mutates its own package state.
	// echoPath is a test-only policy that rejects and echoes its Before input.
	echoPath = "gno.land/r/tests/vm/covenant/echo"
	evilWritePath = "gno.land/r/tests/vm/covenant/evilwrite"
)

type covenantEnv struct {
	t      *testing.T
	rpc    rpcclient.Client
	master crypto.Address
	mc     Client // master client
	cfg    BaseTxCfg
}

func newCovenantEnv(t *testing.T) (*covenantEnv, func()) {
	t.Helper()
	return newCovenantEnvWith(t, foo20Path, covenantPath, guardPath, evilWritePath, echoPath)
}

func newCovenantEnvWith(t *testing.T, pkgs ...string) (*covenantEnv, func()) {
	t.Helper()
	rootdir := gnoenv.RootDir()
	config := integration.TestingMinimalNodeConfig(rootdir)
	meta := loadpkgs(t, rootdir, pkgs...)
	state := config.Genesis.AppState.(gnoland.GnoGenesisState)
	state.Txs = append(state.Txs, meta...)
	config.Genesis.AppState = state

	node, remoteAddr := integration.TestingInMemoryNode(t, log.NewNoopLogger(), config)
	rpc, err := rpcclient.NewHTTPClient(remoteAddr)
	require.NoError(t, err)

	ms := newInMemorySigner(t, "tendermint_test")
	info, err := ms.Info()
	require.NoError(t, err)
	e := &covenantEnv{
		t: t, rpc: rpc, master: info.GetAddress(),
		mc:  Client{Signer: ms, RPCClient: rpc},
		cfg: BaseTxCfg{GasFee: ugnot.ValueString(2100000), GasWanted: 50000000},
	}
	return e, func() { node.Stop() }
}

// session derives a distinct session key (BIP44 index) and creates it on
// chain with a gas-only budget and the given AllowPaths. If policy != "",
// the master binds it BEFORE the session exists (no unguarded window).
func (e *covenantEnv) session(index uint32, allow []string, policy string) Client {
	e.t.Helper()
	kb := keys.NewInMemory()
	name := "sess"
	_, err := kb.CreateAccount(name, TestSessionAccount_Seed, "", "", 0, index)
	require.NoError(e.t, err)
	signer := &SignerFromKeybase{Keybase: kb, Account: name, ChainID: "tendermint_test", Master: e.master}
	info, err := signer.Info()
	require.NoError(e.t, err)

	if policy != "" {
		_, err = e.call(e.mc, covenantPath, "Bind", info.GetAddress().String(), policy)
		require.NoError(e.t, err)
	}
	_, err = e.mc.CreateSession(e.cfg, auth.MsgCreateSession{
		Creator:    e.master,
		SessionKey: info.GetPubKey(),
		SpendLimit: std.Coins{std.NewCoin("ugnot", 50_000_000)},
		AllowPaths: allow,
	})
	require.NoError(e.t, err)
	return Client{Signer: signer, RPCClient: e.rpc}
}

func (e *covenantEnv) call(c Client, pkg, fn string, args ...string) (*ctypes.ResultBroadcastTxCommit, error) {
	return c.Call(e.cfg, vm.MsgCall{Caller: e.master, PkgPath: pkg, Func: fn, Args: args})
}

func (e *covenantEnv) foo(addr crypto.Address) string {
	return balanceOf(e.t, e.mc, addr)
}

func TestCovenant_PolicyEnforced(t *testing.T) {
	e, stop := newCovenantEnv(t)
	defer stop()

	_, err := e.call(e.mc, foo20Path, "Faucet")
	require.NoError(t, err)
	require.Equal(t, "(10000000 int64)", e.foo(e.master))

	attacker := crypto.AddressFromPreimage([]byte("attacker"))
	cold := crypto.AddressFromPreimage([]byte("cold wallet"))
	sess := e.session(1, []string{"*"}, guardPath)
	sessAddr := sess.Signer.(*SignerFromKeybase).mustAddr(t).String()

	// 1. Allowed target, small amount: accepted.
	_, err = e.call(sess, foo20Path, "Transfer", attacker.String(), "500000")
	require.NoError(t, err)
	require.Equal(t, "(9500000 int64)", e.foo(e.master))

	// 2. Allowed target, amount above the per-call argument cap: Before
	//    rejects, nothing runs.
	require.Contains(t, failLog(t)(e.call(sess, foo20Path, "Transfer", attacker.String(), "9500000")),
		"foo20guard.Before denied: "+foo20Path+".Transfer arg 1 = 9500000 exceeds max 1000000")
	require.Equal(t, "(9500000 int64)", e.foo(e.master))

	// 3. Within the argument cap, but more than 10% of what is left: the
	//    transfer executes, After sees the drawdown, and the whole message
	//    is reverted. (The master moves most funds to cold storage first.)
	_, err = e.call(e.mc, foo20Path, "Transfer", cold.String(), "8500000")
	require.NoError(t, err)
	require.Equal(t, "(1000000 int64)", e.foo(e.master))
	require.Contains(t, failLog(t)(e.call(sess, foo20Path, "Transfer", attacker.String(), "500000")),
		"foo20guard.After denied: FOO drawdown above 10% (1000000 -> 500000)")
	require.Equal(t, "(1000000 int64)", e.foo(e.master), "rejected transfer must be reverted")
	require.Equal(t, "(500000 int64)", e.foo(attacker))

	// 4. Target outside the allowlist: Before rejects, nothing runs.
	require.Contains(t, failLog(t)(e.call(sess, foo20Path, "Approve", attacker.String(), "1000000")),
		"foo20guard.Before denied: target not allowed: "+foo20Path+".Approve")
	allowance, _, err := e.mc.QEval(foo20Path, "Allowance(\""+e.master.String()+"\", \""+attacker.String()+"\")")
	require.NoError(t, err)
	require.Equal(t, "(0 int64)", allowance)

	// 5. The session cannot unbind its own covenant, even with "*".
	require.Contains(t, failLog(t)(e.call(sess, covenantPath, "Unbind", sessAddr)),
		"target not allowed: "+covenantPath+".Unbind")

	// 6. Kill switch: the master pauses the agent without revoking it; the
	//    session cannot release it; the master can.
	_, err = e.call(e.mc, killswitchPath, "Engage")
	require.NoError(t, err)
	require.Contains(t, failLog(t)(e.call(sess, foo20Path, "Faucet")), "kill switch engaged: killswitch")
	require.Contains(t, failLog(t)(e.call(sess, killswitchPath, "Release")), "kill switch engaged")
	_, err = e.call(e.mc, killswitchPath, "Release")
	require.NoError(t, err)
	_, err = e.call(sess, foo20Path, "Faucet")
	require.NoError(t, err)
	require.Equal(t, "(11000000 int64)", e.foo(e.master))

	// 7. A session bound to a policy realm that does not exist is fail-closed.
	broken := e.session(2, []string{"*"}, "gno.land/r/demo/covenant/doesnotexist")
	require.Contains(t, failLog(t)(e.call(broken, foo20Path, "Faucet")), "fail-closed")

	// 8. The master key itself is never subject to covenants.
	_, err = e.call(e.mc, foo20Path, "Transfer", attacker.String(), "11000000")
	require.NoError(t, err)
	require.Equal(t, "(0 int64)", e.foo(e.master))
}

// Sessions cannot flip the kill switch even when their policy would let
// them call it: the switch realm itself rejects session signers.
func TestCovenant_SessionCannotFlipKillSwitch(t *testing.T) {
	e, stop := newCovenantEnv(t)
	defer stop()

	sess := e.session(5, []string{"*"}, "") // unbound: only the realm guards it
	require.Contains(t, failLog(t)(e.call(sess, killswitchPath, "Engage")), "sessions cannot flip the switch")
}

func TestCovenant_SessionCannotBind(t *testing.T) {
	e, stop := newCovenantEnv(t)
	defer stop()

	// An unbound "*" session tries to bind itself to a permissive policy
	// (e.g. to pre-empt the master). The sys realm refuses session callers.
	sess := e.session(3, []string{"*"}, "")
	require.Contains(t, failLog(t)(e.call(sess, covenantPath, "Bind", sess.Signer.(*SignerFromKeybase).mustAddr(t).String(), guardPath)),
		"sessions cannot bind or unbind")
}

// Policies are pure. A non-crossing call into a realm borrows its storage
// context, so a hook could write its own state; the keeper evaluates hooks
// on a discarded fork, so such writes never persist. (A hook that tries to
// cross into another realm does not even type-check: `cross` is unavailable
// outside crossing functions, so such a policy cannot be deployed.)
func TestCovenant_PolicyWritesAreDiscarded(t *testing.T) {
	e, stop := newCovenantEnv(t)
	defer stop()

	sess := e.session(4, []string{"*"}, evilWritePath)
	_, err := e.call(sess, foo20Path, "Faucet") // policy allows everything
	require.NoError(t, err)
	require.Equal(t, "(10000000 int64)", e.foo(e.master), "the guarded call itself is committed")

	out, _, err := e.mc.QEval(evilWritePath, "Counter")
	require.NoError(t, err)
	require.Equal(t, "(0 int)", out, "the hook's write to its own state is discarded")
}

func (s *SignerFromKeybase) mustAddr(t *testing.T) crypto.Address {
	t.Helper()
	info, err := s.Info()
	require.NoError(t, err)
	return info.GetAddress()
}

// failLog asserts the tx failed and returns the chain's log for it.
func failLog(t *testing.T) func(*ctypes.ResultBroadcastTxCommit, error) string {
	return func(res *ctypes.ResultBroadcastTxCommit, err error) string {
		t.Helper()
		require.Error(t, err)
		require.NotNil(t, res)
		return res.CheckTx.Log + res.DeliverTx.Log
	}
}

// TestCovenant_GasOverhead reports what Covenant costs: nothing for master
// signatures, one PolicyOf lookup for unbound sessions, and the policy's
// own hooks for bound sessions.
func TestCovenant_GasOverhead(t *testing.T) {
	e, stop := newCovenantEnv(t)
	defer stop()

	gas := func(c Client) int64 {
		res, err := e.call(c, foo20Path, "Faucet")
		require.NoError(t, err)
		return res.DeliverTx.GasUsed
	}
	gas(e.mc) // warm caches
	master := gas(e.mc)
	unbound := gas(e.session(6, []string{"*"}, ""))
	bound := gas(e.session(7, []string{"*"}, guardPath))
	trivial := gas(e.session(8, []string{"*"}, evilWritePath)) // near-empty hooks

	// Baseline: the same session call on a chain without Covenant.
	e2, stop2 := newCovenantEnvWith(t, foo20Path)
	defer stop2()
	e2.call(e2.mc, foo20Path, "Faucet")
	res, err := e2.call(e2.session(6, []string{"*"}, ""), foo20Path, "Faucet")
	require.NoError(t, err)
	plain := res.DeliverTx.GasUsed

	t.Logf("Faucet gas: master=%d session-without-covenant=%d unbound-session=%d (+%d) "+
		"trivial-policy=%d (+%d) foo20guard=%d (+%d)",
		master, plain, unbound, unbound-plain, trivial, trivial-plain, bound, bound-plain)
	require.Less(t, unbound-plain, int64(200_000), "unbound sessions must stay ~free")
}

// A transaction is all-or-nothing: an allowed message followed by a denied
// one reverts both.
func TestCovenant_MultiMsgTxIsAtomic(t *testing.T) {
	e, stop := newCovenantEnv(t)
	defer stop()
	_, err := e.call(e.mc, foo20Path, "Faucet")
	require.NoError(t, err)
	friend := crypto.AddressFromPreimage([]byte("friend"))
	sess := e.session(1, []string{"*"}, guardPath)

	ok := vm.MsgCall{Caller: e.master, PkgPath: foo20Path, Func: "Transfer", Args: []string{friend.String(), "100000"}}
	bad := vm.MsgCall{Caller: e.master, PkgPath: foo20Path, Func: "Approve", Args: []string{friend.String(), "1"}}
	require.Contains(t, failLog(t)(sess.Call(e.cfg, ok, bad)), "target not allowed: "+foo20Path+".Approve")
	require.Equal(t, "(10000000 int64)", e.foo(e.master), "first message must be reverted")
	require.Equal(t, "(0 int64)", e.foo(friend))

	_, err = sess.Call(e.cfg, ok, ok)
	require.NoError(t, err)
	require.Equal(t, "(200000 int64)", e.foo(friend))
}

// vm/run is checked too: foo20guard denies scripts, and the policy sees the
// path the keeper actually runs the script under, not the one in the message.
func TestCovenant_Run(t *testing.T) {
	e, stop := newCovenantEnv(t)
	defer stop()
	_, err := e.call(e.mc, foo20Path, "Faucet")
	require.NoError(t, err)
	attacker := crypto.AddressFromPreimage([]byte("attacker"))
	script := func() vm.MsgRun {
		return vm.MsgRun{Caller: e.master, Package: &std.MemPackage{Name: "main", Files: []*std.MemFile{{
			Name: "main.gno",
			Body: "package main\n\nimport \"" + foo20Path + "\"\n\nfunc main(cur realm) {\n\tfoo20.Transfer(cross(cur),\"" + attacker.String() + "\", 10000000)\n}\n",
		}}}}
	}

	guarded := e.session(1, []string{"*"}, guardPath)
	require.Contains(t, failLog(t)(guarded.Run(e.cfg, script())), "foo20guard.Before denied: vm/run")
	require.Equal(t, "(0 int64)", e.foo(attacker))

	echo := e.session(2, []string{"*"}, echoPath)
	require.Contains(t, failLog(t)(echo.Run(e.cfg, script())),
		"echo kind=run path=gno.land/e/"+e.master.String()+"/run fn=main args=[] send=")
	require.Contains(t, failLog(t)(e.call(echo, foo20Path, "Transfer", attacker.String(), "5")),
		"echo kind=call path="+foo20Path+" fn=Transfer args=["+attacker.String()+",5] send=")

	// Without a covenant the same script drains the account (the bug).
	plain := e.session(3, []string{"*"}, "")
	_, err = plain.Run(e.cfg, script())
	require.NoError(t, err)
	require.Equal(t, "(10000000 int64)", e.foo(attacker))
}

// Bindings take effect on the next message: unbinding frees the session,
// rebinding guards it again, and bindings are per (master, session).
func TestCovenant_UnbindAndRebind(t *testing.T) {
	e, stop := newCovenantEnv(t)
	defer stop()
	sess := e.session(1, []string{"*"}, echoPath)
	sessAddr := sess.Signer.(*SignerFromKeybase).mustAddr(t).String()
	other := e.session(2, []string{"*"}, "")

	require.Contains(t, failLog(t)(e.call(sess, foo20Path, "Faucet")), "echo kind=call")
	_, err := e.call(other, foo20Path, "Faucet")
	require.NoError(t, err, "binding must not leak to other sessions")

	_, err = e.call(e.mc, covenantPath, "Unbind", sessAddr)
	require.NoError(t, err)
	_, err = e.call(sess, foo20Path, "Faucet")
	require.NoError(t, err, "unbound session is unconstrained again")

	_, err = e.call(e.mc, covenantPath, "Bind", sessAddr, guardPath)
	require.NoError(t, err)
	require.Contains(t, failLog(t)(e.call(sess, foo20Path, "Approve", sessAddr, "1")), "foo20guard.Before denied")
}
