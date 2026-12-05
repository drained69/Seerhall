package gnoclient

import (
	"strings"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/gnolang/gno/gno.land/pkg/gnoland"
	"github.com/gnolang/gno/gno.land/pkg/gnoland/ugnot"
	"github.com/gnolang/gno/gno.land/pkg/integration"
	"github.com/gnolang/gno/gno.land/pkg/sdk/vm"
	"github.com/gnolang/gno/gnovm/pkg/gnoenv"
	rpcclient "github.com/gnolang/gno/tm2/pkg/bft/rpc/client"
	"github.com/gnolang/gno/tm2/pkg/crypto"
	"github.com/gnolang/gno/tm2/pkg/log"
	"github.com/gnolang/gno/tm2/pkg/sdk/auth"
	"github.com/gnolang/gno/tm2/pkg/std"
)

// TestCovenant_SessionDrainsGRC20 shows that a session's SpendLimit bounds
// only native coins. A session with a zero-GNOT-transfer budget (only gas
// allowed) can still move every GRC20 token the master holds, because
// realm-held balances key on the caller address, which for a session tx is
// the master.
//
// Two variants:
//   - "*" (the device-login pattern the ADR calls safe)
//   - "vm/exec:gno.land/r/demo/defi/foo20" (realm-scoped: the session was meant
//     for e.g. a faucet bot, but realm scope cannot express "only Faucet").
func TestCovenant_SessionDrainsGRC20(t *testing.T) {
	for _, allow := range [][]string{
		{"*"},
		{"vm/exec:gno.land/r/demo/defi/foo20"},
	} {
		t.Run(strings.Join(allow, ","), func(t *testing.T) {
			rootdir := gnoenv.RootDir()
			config := integration.TestingMinimalNodeConfig(rootdir)
			meta := loadpkgs(t, rootdir, "gno.land/r/demo/defi/foo20")
			state := config.Genesis.AppState.(gnoland.GnoGenesisState)
			state.Txs = append(state.Txs, meta...)
			config.Genesis.AppState = state

			node, remoteAddr := integration.TestingInMemoryNode(t, log.NewNoopLogger(), config)
			defer node.Stop()
			rpcClient, err := rpcclient.NewHTTPClient(remoteAddr)
			require.NoError(t, err)

			masterSigner := newInMemorySigner(t, "tendermint_test")
			masterInfo, err := masterSigner.Info()
			require.NoError(t, err)
			master := masterInfo.GetAddress()
			masterClient := Client{Signer: masterSigner, RPCClient: rpcClient}

			cfg := BaseTxCfg{GasFee: ugnot.ValueString(2100000), GasWanted: 50000000}

			// Master gets 1,000 FOO.
			_, err = masterClient.Call(cfg, vm.MsgCall{
				Caller: master, PkgPath: "gno.land/r/demo/defi/foo20", Func: "Faucet",
			})
			require.NoError(t, err)
			before := balanceOf(t, masterClient, master)
			require.Equal(t, "(10000000 int64)", before)

			// Master grants a session: gas budget only (10 GNOT of ugnot),
			// short expiry semantics irrelevant here.
			sessSigner := newInMemorySessionSigner(t, "tendermint_test", master)
			sessInfo, err := sessSigner.Info()
			require.NoError(t, err)
			_, err = masterClient.CreateSession(cfg, auth.MsgCreateSession{
				Creator:    master,
				SessionKey: sessInfo.GetPubKey(),
				SpendLimit: std.Coins{std.NewCoin("ugnot", 10_000_000)},
				AllowPaths: allow,
			})
			require.NoError(t, err)

			// The session (e.g. a compromised agent) transfers all FOO away.
			attacker := crypto.AddressFromPreimage([]byte("attacker"))
			sessClient := Client{Signer: sessSigner, RPCClient: rpcClient}
			_, err = sessClient.Call(cfg, vm.MsgCall{
				Caller: master, PkgPath: "gno.land/r/demo/defi/foo20", Func: "Transfer",
				Args: []string{attacker.String(), "10000000"},
			})
			require.NoError(t, err, "session-signed GRC20 drain was accepted by the chain")

			require.Equal(t, "(0 int64)", balanceOf(t, masterClient, master))
			require.Equal(t, "(10000000 int64)", balanceOf(t, masterClient, attacker))
		})
	}
}

func balanceOf(t *testing.T, c Client, addr crypto.Address) string {
	t.Helper()
	out, _, err := c.QEval("gno.land/r/demo/defi/foo20", "BalanceOf(\""+addr.String()+"\")")
	require.NoError(t, err)
	return strings.TrimSpace(out)
}
