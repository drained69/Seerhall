# ADR: Covenant: programmable session policies

## Status

Proposed. Working prototype on `gnolang/gno@9f436b73`
([patch](../patches/covenant.patch)); all tests pass. See [README](../README.md).

## Context

Session subaccounts (tm2 ADR-002, gno.land ADR-001) let a master key
authorize a short-lived key, for example an AI agent's key. Sessions are bounded by:

- `ExpiresAt`,
- `SpendLimit` / `SpendPeriod` on coins leaving the master's **bank balance**,
- `AllowPaths`: message types, and for `vm/exec` a realm **prefix**.

gno.land ADR-001 says wildcard (`"*"`) device-login sessions are
"safe even when the session can call arbitrary attacker-deployed realms"
because `SpendLimit` is authoritative across every outflow. That holds for
native coins only. Most user value on gno.land is **realm-held**: GRC20
balances, GRC721 ownership, DAO votes, game state, positions in DeFi realms.
Those realms key state on `cur.Previous().Address()`. For a session-signed
transaction that address is the master. A session can therefore do
anything the master can do in any realm its `AllowPaths` reaches, and
`SpendLimit` does not see it.

`TestCovenant_SessionDrainsGRC20` reproduces this on unmodified
`master`. A session with a 10 GNOT gas budget, and no other coin allowance,
transfers the master's entire `foo20` balance away. This works both with
`AllowPaths: ["*"]` and with `AllowPaths: ["vm/exec:gno.land/r/demo/defi/foo20"]`.
Realm scope cannot express "Faucet only", "at most 100 FOO", "only to
my treasury" or "never more than 10% of my holdings".

Existing escape hatches don't close the gap:

- **Realm opt-in** (`runtime.GetSessionInfo()` in every realm). This puts the
  burden on every realm author and lets the master express nothing. A user
  cannot protect a GRC20 they hold in a realm that never opted in.
- **Smart-account vault realms.** Assets must first move into the vault,
  and the vault can only proxy calls it was written for, because Gno has no
  dynamic dispatch. The agent no longer acts as the user.
- **Realm-level auth callbacks in the AnteHandler** were rejected by
  ADR-002 as too slow (2-15 ms per tx) and a DoS vector, since they run in
  CheckTx for every transaction.

AI agents are the main new users of sessions: Adena MCP via session
accounts, x402 "pay as a gno session key", gnomcp. That makes this gap
urgent: a prompt-injected agent with a `"*"` session can empty every
token its user holds.

## Decision

A master may **bind** a session to a **policy realm**. For every
`vm/exec` (`MsgCall`) and `vm/run` (`MsgRun`) that a bound session signs,
the VM keeper evaluates the policy around the message, in DeliverTx, on the
transaction's own gas meter.

### Policy interface

A policy is any realm exporting three **non-crossing** functions:

```go
func Before(master, session address, kind, pkgPath, fn string, args []string, send string) string
func Snapshot(master, session address) string
func After(master, session address, kind, pkgPath, fn string, args []string, send string, snapshot string) string
```

- `kind` is `"call"` or `"run"`; for runs, `pkgPath` is the path the
  keeper runs the script under (`<domain>/e/<master>/run`, whatever the
  message carried) and `fn` is `"main"`. `send` is the coin string (`""` if none).
- An empty return value allows. Any other string rejects, and the string
  becomes the error the user sees, e.g. `covenant: gno.land/r/.../policy.After
  denied: FOO drawdown above 10% (1000000 -> 500000)`.
- `Snapshot` runs before the message. Its result is passed verbatim to
  `After`, which runs once the message has executed. Message execution is
  cache-wrapped (`baseapp.runMsgs`), so an `After` rejection **reverts
  everything the message did**. Post-conditions over state close the gap
  that argument checks cannot: hidden side effects, swaps, game moves and
  any token the policy can read.

### Handler flow

```
handleMsgCall / handleMsgRun
  └─ covenantPolicy(ctx, caller)       one param-store read; "" → plain path
  └─ Before + Snapshot                 one throwaway fork, one machine
  └─ vm.Call / vm.Run                  unchanged
  └─ After                             one throwaway fork, sees post-state
```

`bank/send` and `bank/multisend` are not routed through policies. They
remain bounded by `SpendLimit`, which is authoritative for native coins.
A master binding a session should leave them out of `AllowPaths`.

### Binding

`gno.land/r/sys/covenant` (sys realm, deployed at genesis):

- `Bind(cur, session, policyPath)` and `Unbind(cur, session)` must be
  called **directly by the master key**: `cur.Previous().IsUserCall()`
  and `runtime.GetSessionInfo()` reports no session. A session can never
  change or remove its own covenant, even with `"*"`. A dApp realm cannot
  bind on the user's behalf.
- Binding may precede session creation. The master binds first, then
  creates the session (or sends both messages in one transaction), so
  there is no unguarded window.
- `policyPath` must be `<chain domain>/r/...` using only `[A-Za-z0-9_./-]`.
- Each binding is mirrored into a realm-scoped param
  `vm:gno.land/r/sys/covenant:bind:<master>/<session>`. The keeper reads it
  with a **single KV lookup**, so sessions without a covenant run no Gno
  code for Covenant (measured: +59k gas, about 1%).

### Purity

A non-crossing call into a realm *borrows* its storage context
(interrealm v2, borrow rule #1). A hook could therefore write its own
package state, and anyone can call a policy's exported hooks with
`MsgRun`. The prototype found this (`TestCovenant_PolicyWritesAreDiscarded`
failed on the first implementation). Hooks are therefore evaluated on a
**discarded fork**:

- a `MultiCacheWrap` of the message's multistore, plus a child gno store
  layered on the current transaction store (`parent.BeginTransaction`), so
  `After` sees the message's effects,
- a private event logger,
- nothing is ever written back. Only gas is charged.

Hooks also cannot cross (`cross` does not type-check outside crossing
functions), so a policy cannot move assets even inside the fork. The
result: **a policy is a pure function of chain state**, and its source
on-chain is the complete truth about what it enforces.

### Failure semantics: fail-closed

A missing policy realm, missing hook, wrong signature, non-string result,
panic or corrupt snapshot all **reject** the message. Out-of-gas
re-panics and fails the transaction as usual. Rejection reasons are
length-capped (512 bytes) and `%`-escaped. The VM's error constructor
treats its message as a format string; the prototype found that a `%` in
policy-supplied text was being interpreted.

### Why this is not the rejected "auth callback"

| ADR-002 concern | Covenant |
|---|---|
| 2-15 ms in the AnteHandler for every tx | Nothing in the AnteHandler. CheckTx skips handlers (`baseapp.go` runMsgs), so there is **zero mempool cost**. |
| DoS vector | Runs in DeliverTx on the **tx's own metered gas**, and only for bound sessions. A rejected tx still pays its fee (ante writes are checkpointed). |
| Cost for everyone | Unbound sessions: one param read (+59k gas, about 1%). Master signatures: zero. |

Simulation does run handlers, so agents and wallets can dry-run a
transaction (`-simulate only`) and see the covenant verdict, including
`After`, before broadcasting.

## Measured cost

`TestCovenant_GasOverhead`, `foo20.Faucet`:

| signer | gas | overhead |
|---|---:|---:|
| master | 5,217,487 | n/a |
| session, chain without Covenant | 5,589,910 | baseline |
| session, Covenant deployed, unbound | 5,648,910 | +59,000 (+1%) |
| session bound to a trivial policy | 9,216,130 | +3.6M (mechanism) |
| session bound to `foo20guard` (library: kill switch, allowlist, arg cap, no-send, drawdown) | 18,718,900 | +13.1M |

The mechanism costs two forked machine evaluations. The remainder is the
policy's own logic, which policy authors control.

## Policy library

`gno.land/p/demo/covenant/v0` composes hooks from small auditable parts.
`Policy.Markdown()` renders the policy for the realm's `Render`, so a human
or agent can read on gno.land exactly what an agent is allowed to do.

- **Rules (pre):** `Allow`, `Deny`, `ArgMaxInt`, `ArgOneOf`, `NoSend`,
  `HoursUTC`, `Until`, `Switch`, `Custom`. `vm/run` is denied unless
  `AllowRun()`.
- **Guards (post):** `MaxDrawdownBps`, `MaxLoss` (over any
  `func(address) int64`), `Invariant`.
- `gno.land/r/demo/covenant/killswitch` is a per-account pause button that
  only the master key can flip, read with `Switch`.

## Consequences

**Positive**

- Users can bound **any** realm-held asset for **any** realm, with no
  cooperation from realm authors.
- Policies are readable Gno source on-chain, pure, deterministic and
  fail-closed.
- The change is small and reviewable:
  - handler hooks (~30 lines),
  - `keeper_covenant.go` (~250 lines),
  - one sys realm.

  There are no changes to tx format, accounts, AnteHandler, amino/proto, or
  any existing message.
- Opt-in and near-free for everyone who does not use it.

**Negative / open questions**

- `vm/run` scripts are opaque to `Before`. They are denied by default and
  checked by `After` when allowed.
- The sys realm path is a constant. It should become a VM param
  (`syscovenant_pkgpath`, like `syscla_pkgpath`) so governance can relocate
  or disable it. That requires a proto/pb3 regeneration, which was left out
  of the prototype to keep the diff small.
- Rejections use `UnauthorizedUserError`. A dedicated
  `CovenantRejectedError` needs amino registration and pb3 regeneration
  (same reason).
- Pure policies cannot keep their own counters (rate limits such as "20
  swaps per day"). The proposed extension is for the keeper to pass
  per-(session, target) usage counters into `Before`, maintained natively
  in the VM store.
- Policy realms are immutable once deployed. That is a feature (a binding
  cannot be silently weakened), but a policy change means rebinding to a
  new path.

## Alternatives considered

- **Declarative policy in session fields** (extend `AllowPaths` with
  function and argument predicates). It cannot express post-conditions on
  realm state, and it grows tm2/gno.land wire formats with every new
  predicate.
- **Running policies in the AnteHandler.** Rejected for the ADR-002 reasons
  above, and it cannot run post-conditions anyway.
- **Policy as a crossing realm call with real writes**. This allows
  rate-limit state, but then anyone can call the hooks and tamper with that
  state, and the policy becomes an attack surface. Purity with
  keeper-provided counters is the safer extension.

## Files

| file | change |
|---|---|
| `gno.land/pkg/sdk/vm/handler.go` | call `covenantBefore`/`covenantAfter` around `Call`/`Run` |
| `gno.land/pkg/sdk/vm/keeper_covenant.go` | binding lookup, hook evaluation on forks, errors |
| `examples/gno.land/r/sys/covenant` | Bind / Unbind / PolicyOf / Render, param mirror |
| `examples/gno.land/p/demo/covenant/v0` | policy library |
| `examples/gno.land/r/demo/covenant/{foo20guard,killswitch}` | example policy, kill switch |
| `examples/gno.land/r/tests/vm/covenant/{evilwrite,echo}` | test-only policies: one tries to write state, one echoes its `Before` input |
| `gno.land/pkg/gnoclient/covenant*_test.go` | the vulnerability repro and end-to-end tests on an in-memory node |
| `tm2/pkg/errors/errors.go` | independent fix: `Wrapf` no longer formats its message twice (a `%` in a tx log printed as `%!(MISSING)` in gnokey) |
