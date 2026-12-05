# Covenant

> **Archived.** This is an earlier, unrelated experiment (session-key
> policies for gno.land), kept for reference. It is not part of Seerhall
> and not part of the hackathon submission.

**Programmable session keys for Gno.land, enforced by the chain.**

Give your AI agent a session key, and also a contract it cannot break.
Covenant lets the account owner attach a **policy realm** to any session key. On every
transaction that key signs, the chain runs the policy's checks:

- **`Before`**: may this call happen at all? (allowed functions, argument
  caps, recipient allowlists, time windows, kill switch)
- **`After`**: is the world still acceptable after it ran? (for example, "my FOO
  balance did not drop more than 10%"). If not, **the whole transaction is
  reverted**.

Policies are plain Gno, published on-chain, readable by humans and agents, and pure
(they cannot write state). If anything goes wrong, the policy rejects
(fail-closed). Sessions without a policy pay about 1% extra gas; the account
owner's own (master) key pays nothing extra.

> Built for the [Gnome Tavern Hackathon](https://dorahacks.io/hackathon/gnome-tavern)
> (Tool track: AI agents on Gno.land).

---

## The problem: session keys don't protect your tokens

Gno.land's session keys (tm2 ADR-002, gno.land ADR-001) are becoming the way agents act for users:
[Adena MCP](https://github.com/onbloc/adena-wallet/pull/961),
[x402 session payments](https://github.com/gnoverse/x402/pull/12),
gnomcp. A session is bounded by an expiry, a **GNOT** spend limit, and a
list of allowed realms.

But most of what users own lives **inside realms**: GRC20 balances,
NFTs, votes, game state, DeFi positions. Realms see a session-signed transaction
as coming from the master, so the GNOT spend limit doesn't apply.

[`TestCovenant_SessionDrainsGRC20`](src/gno.land/pkg/gnoclient/covenant_session_grc20_test.go)
reproduces this on unmodified `gnolang/gno` master. A session with a
**gas-only** budget transfers the master's **entire** GRC20 balance to an
attacker:

- with `AllowPaths: ["*"]` (the "device login" mode ADR-001 calls safe)
- with `AllowPaths: ["vm/exec:gno.land/r/demo/defi/foo20"]` (scoped to
  one realm: scope can't say "Faucet only" or "max 100 FOO")

One prompt injection against an agent holding such a key, and the user's tokens
are gone.

## The fix

```text
 user's master key ── Bind(session, policy) ──▶ r/sys/covenant
                                                   │ (mirrored to a chain param)
 agent's session key ── MsgCall ──▶ VM handler ────┤
                                     │  1. read binding (1 KV read)
                                     │  2. policy.Before + Snapshot   ┐ evaluated on a
                                     │  3. run the call               │ discarded fork:
                                     │  4. policy.After(snapshot)     ┘ pure, gas-metered
                                     └─ any "no" → tx rejected, effects reverted
```

A policy, using the bundled library [`p/demo/covenant/v0`](src/examples/gno.land/p/demo/covenant/v0):

```go
package foo20guard

func policy() *covenant.Policy {
	return covenant.New("foo20 agent").
		Require(
			covenant.Switch("killswitch", killswitch.Engaged),
			covenant.Allow(foo+".Faucet", foo+".Transfer"),
			covenant.ArgMaxInt(foo, "Transfer", 1, 1_000_000), // 100 FOO per transfer
			covenant.NoSend(),
		).
		Guard(covenant.MaxDrawdownBps("FOO", foo20.BalanceOf, 1000)) // ≤10% per message
}

func Before(master, session address, kind, pkgPath, fn string, args []string, send string) string {
	return policy().Before(master, session, kind, pkgPath, fn, args, send)
}
func Snapshot(master, session address) string { return policy().Snapshot(master, session) }
func After(master, session address, kind, pkgPath, fn string, args []string, send string, snapshot string) string {
	return policy().After(master, session, kind, pkgPath, fn, args, send, snapshot)
}
func Render(string) string { return policy().Markdown() } // the policy, readable on gnoweb
```

What happens when a prompt-injected agent attacks (all from the live demo and tests):

| agent tries | result |
|---|---|
| pay a friend 50 FOO | ✅ allowed |
| send all FOO to the attacker | ❌ `Before denied: …Transfer arg 1 = 9500000 exceeds max 1000000` |
| 50 FOO when only 100 are left | ❌ runs, then `After denied: FOO drawdown above 10% (1000000 -> 500000)`, **reverted** |
| `Approve` the attacker | ❌ `Before denied: target not allowed: …foo20.Approve` |
| `Unbind` its own covenant | ❌ denied (sessions can never bind/unbind) |
| anything, after the owner hits the kill switch | ❌ `kill switch engaged` |
| policy realm missing or buggy | ❌ `fail-closed` |

## Security properties (each one is tested)

| property | how | test |
|---|---|---|
| Sessions can't change their own policy | sys realm requires a direct master-key call with no session (`GetSessionInfo`) | `TestCovenant_SessionCannotBind`, `PolicyEnforced` step 5 |
| No unguarded window | bind **before** creating the session (or in the same tx) | `newCovenantEnv.session` |
| `After` rejection reverts the call | message execution is cache-wrapped | `PolicyEnforced` step 3 |
| Policies are pure | hooks run on a discarded fork; `cross` is unusable in hooks | `TestCovenant_PolicyWritesAreDiscarded` |
| Multi-message txs are all-or-nothing | every message is checked; one rejection reverts the whole tx | `TestCovenant_MultiMsgTxIsAtomic` |
| `vm/run` scripts can't bypass it | runs go through the same hooks (denied by default), with the path the keeper actually uses | `TestCovenant_Run` |
| Bindings are per session and take effect immediately | unbind frees, rebind guards, other sessions unaffected | `TestCovenant_UnbindAndRebind` |
| Bindings can't be malformed | policy path must be `<chain domain>/r/...` with a strict charset | sys realm `TestBindValidation` |
| Fail-closed | missing realm, missing hook, panic, wrong type or corrupt snapshot → reject | `PolicyEnforced` step 7, library tests |
| Kill switch only flippable by owner | realm rejects session and realm callers | `TestCovenant_SessionCannotFlipKillSwitch` |
| No cost for others | unbound session: 1 KV read (+59k gas, ~1%); master: 0 | `TestCovenant_GasOverhead` |
| No mempool or DoS cost | nothing in AnteHandler; CheckTx skips handlers; rejected txs still pay fees | see ADR |
| Error text injection | policy reasons are `%`-escaped and length-capped | found and fixed during development |

### Found along the way

1. **Session keys don't bound realm-held assets.** This is the motivation
   above, reproduced by `TestCovenant_SessionDrainsGRC20` on upstream master.
2. **`tm2/pkg/errors.Wrapf` formats its message twice.** Any `%` in a
   transaction log is garbled when `gnokey` prints it
   (`10%!(MISSING)`). The fix is one line plus a regression test
   (`TestWrapfDoesNotFormatTwice`) and is included in the patch. It is
   independent of Covenant and can be upstreamed on its own.

The full design, alternatives and measurements are in
[**docs/ADR-covenant.md**](docs/ADR-covenant.md). It is written as an upstream
ADR for `gnolang/gno`.

## Try it

Prerequisites: Go (the version from gnolang/gno's `go.mod`), git, and a C compiler.

```bash
scripts/verify.sh
```

This clones `gnolang/gno` at the pinned commit (`UPSTREAM_COMMIT`), applies
[`patches/covenant.patch`](patches/covenant.patch), and runs:

- the Gno unit tests and lint for the library, sys realm and examples,
- 9 end-to-end tests on an in-memory gno.land node (the vulnerability repro plus Covenant),
- the existing VM, session and gnoclient regression suites (`QUICK=1` skips these).

```bash
demo/run-demo.sh
```

The live demo builds `gnoland` and `gnokey` from the patched tree, starts a node,
and plays the attack story above with real `gnokey` commands.

### On the Onyx testnet today

Onyx runs mainnet code, so it doesn't have the keeper hooks; those are the
upstream proposal. The library, kill switch and policies still deploy and
work there today. Wallets and agents can ask a policy before signing:

```bash
NS=<your namespace> KEY=<your key> scripts/deploy-onyx.sh
```

(`DRY_RUN=1` only writes the rewritten packages; the script checks that the
packages it depends on, `p/nt/avl/v0` and `r/demo/defi/foo20`, exist on the
target chain before deploying.)

```bash
POLICY=gno.land/r/<ns>/covenant/foo20guard MASTER=g1... SESSION=g1... \
  scripts/preflight.sh gno.land/r/demo/defi/foo20 Transfer g1attacker... 9500000
```

The second command prints `DENY  …: ("…exceeds max 1000000" string)`.

## Writing a policy

| rules (checked before the call) | guards (checked after the call; revert on failure) |
|---|---|
| `Allow("pkg.Fn", "pkg.*")` / `Deny(...)` | `MaxDrawdownBps(name, balanceFn, bps)` |
| `ArgMaxInt(pkg, fn, idx, max)` | `MaxLoss(name, balanceFn, units)` |
| `ArgOneOf(pkg, fn, idx, values...)` | `Invariant(name, snapshotFn, checkFn)` |
| `NoSend()`, `HoursUTC(from, to)`, `Until(unix)` | |
| `Switch(name, engagedFn)`, `Custom(desc, fn)` | |

`vm/run` scripts are denied unless the policy calls `.AllowRun()`. A balance function
can be any `func(address) int64`: a GRC20's `BalanceOf`, a token from
`grc20reg`, an NFT count, a vault position.

You can also write the three hooks by hand, with no library.

## Repository layout

```
patches/covenant.patch   the full change against gnolang/gno@UPSTREAM_COMMIT
src/                     the same files, browsable (generated by scripts/export.sh)
  gno.land/pkg/sdk/vm/keeper_covenant.go   keeper: binding lookup, hooks, purity fork
  gno.land/pkg/sdk/vm/handler.go           the two hook call sites
  examples/gno.land/r/sys/covenant/        Bind / Unbind / PolicyOf / Render
  examples/gno.land/p/demo/covenant/v0/    policy library (+ tests)
  examples/gno.land/r/demo/covenant/       foo20guard policy, killswitch
  gno.land/pkg/gnoclient/covenant*_test.go end-to-end + vulnerability repro
  tm2/pkg/errors/errors.go                 Wrapf double-format fix (independent)
docs/ADR-covenant.md     design record (upstream-ready)
demo/run-demo.sh         live node demo
scripts/                 verify, export, deploy-onyx, preflight
```

## Status and next steps

- [x] Vulnerability reproduced on upstream master
- [x] Chain prototype: hooks, binding, purity, fail-closed, gas measured
- [x] Policy library, kill switch, example policy, tests
- [ ] Upstream: open the ADR and PR on `gnolang/gno`. Follow-ups:
  - a VM param for the sys realm path,
  - a dedicated error type,
  - keeper-maintained usage counters for rate limits
- [ ] Wallet / MCP integration: show the bound policy when creating a session;
  `-simulate only` preflight including `After`
