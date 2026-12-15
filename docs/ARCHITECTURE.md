# Seerhall architecture

Seerhall is two Gno packages and nothing else on the back end: no server, no
indexer, no database. An optional static website (`site/`) talks to the
chain directly. This page explains how they fit together and why they are
built the way they are.

## Packages

| Package | Kind | Responsibility |
|---|---|---|
| `gno.land/p/<ns>/seerhall/score` | Pure package (no state) | Brier score, points, levels, titles, the SVG gnome |
| `gno.land/r/<ns>/seerhall/hall` | Realm (stateful) | Questions, forecasts, deposits, jury, payouts, the web UI, the query API |

Keeping the maths in a pure package means it can be unit-tested in
isolation (`TestProper` checks every probability against every forecast)
and reused by other realms that want the same scoring.

### Files in the realm

| File | Contents |
|---|---|
| `hall.gno` | Types (`Question`, `Player`, `Result`, `Params`), state, limits, the leaderboard index |
| `play.gno` | `Ask`, `Forecast`, input parsing, deposit intake |
| `resolve.gno` | `Report`, `Challenge`, `Vote`, `CanJudge`, `Finalize`, `Score`, payouts and honor |
| `admin.gno` | Hosts, elders, `SetParams`, `TransferAdmin` |
| `api.gno` | Read-only query functions for agents and other realms |
| `render.gno` | Every gnoweb page, the forms and the SVG crowd bar |
| `*_test.gno` | 16 realm tests plus shared helpers (5 more in `score`) |

## State

All collections are AVL trees from `p/nt/avl/v0`, so every lookup and
update is O(log n) and nothing is ever loaded in full.

| Tree | Key | Value |
|---|---|---|
| `questions` | id zero-padded to 10 digits | `*Question` |
| `players` | address | `*Player` |
| `board` | rating as an order-preserving 20-digit key, then address | address |
| `hosts`, `elders` | address | `true` |
| `Question.forecasts` | address | probability (1–99) |
| `Question.votes` | address | outcome |

- **Zero-padded ids** make `questions` iterate in numeric order, so pages
  can walk newest-first with `ReverseIterate`.
- **The leaderboard** is a second index over players. A signed rating is
  mapped to an unsigned, fixed-width string (`ratingKey` flips the sign
  bit) so that string order equals numeric order. Only scored players are
  in it, so creating accounts cannot bloat it. When a rating changes, the
  old key is removed and the new one inserted.
- **Each question copies the rules** (deposit and all time windows) when it
  is asked. `SetParams` therefore never changes a question in flight.
- **Player history** keeps the last 20 scored results.

## Question lifecycle

```
Open ──close──▶ Closed ──resolve──▶ Awaiting report ──Report──▶ Reported ──Challenge──▶ Disputed
                                         │                          │                      │
                                  30 days, no report         24 h, no challenge      48 h of voting
                                         ▼                          ▼                      ▼
                                   Settled INVALID          Settled (report)       Settled (jury)
```

`status(t)` derives the phase from timestamps, so there is no background
process: whoever calls `Finalize` after a window ends moves the question
forward.

## Money flow

Deposits are the only coins the realm ever holds.

- **Intake.** `Report` and `Challenge` require the exact deposit, sent with
  the call. They accept coins only from a direct user call
  (`cur.Previous().IsUserCall()` with `unsafe.OriginSend`), the same
  pattern as `r/sys/namereg`, so another realm cannot trick the hall into
  counting coins it didn't receive. Every other function rejects attached
  coins (`noCoins`), so nobody can lose coins by mistake.
- **Payout.** Through the realm's banker, once, in `Finalize`.
  - Report unchallenged: reporter refunded.
  - Jury agrees with one side: winner gets their deposit plus half the
    loser's; the other half is shared by the majority jurors; rounding
    dust goes to the winner.
  - Jury picks the third outcome: both deposits are shared by the majority
    jurors.
  - No votes or a tie: both deposits refunded.
- The e2e test checks every balance to the ugnot after each case, and
  checks that the realm holds nothing once all questions are settled.

## Scoring in batches

Scoring touches every forecaster's player record and the leaderboard, so
its cost grows with the number of forecasters. To keep settlement
independent of that:

1. `Finalize` sets the outcome, pays every deposit, and scores the first
   `ScoreBatch = 10` forecasters.
2. `Score(id)` scores the next 10, resuming after the last address scored
   (`scoreAfter`). Anyone can call it; the question page shows a button and
   `scripts/bot.sh` calls it automatically.
3. `NeedsScoring()` lists questions with forecasts left to score.

Each forecaster is scored exactly once. With 300 forecasters (the maximum),
`Finalize` uses 28.7M gas and each `Score` call at most 53M, well within a
block.

## The jury

`CanJudge(addr, id)` is the single eligibility check, used by `Vote` and
readable by anyone:

1. Not the host, the reporter or the challenger.
2. Did not forecast this question (forecasters have a stake in the
   outcome).
3. Honor not negative.
4. An elder, or else a player at `JuryMinLevel` (3) or above with, while
   `RequireName` is on, a username registered in `r/sys/users`.

Levels are quadratic in rating, so reaching level 3 takes a sustained
record of calibrated forecasts. Usernames cost a registration fee, which
puts a price on running many juror accounts. Elders bootstrap the jury
before any players have reached level 3.

## Rendering

`Render(path)` returns markdown that gnoweb displays. Pages: the tavern
(`""`), `q/<id>`, `p/<address>`, `board`, `questions`, `rules`.

- Forms use gnoweb's `<gno-form exec="...">`, which take the player to
  the function's call page with the arguments filled in, where they sign
  with a wallet or copy a gnokey command. Calls that need coins (Report,
  Challenge) are shown as gnokey commands, since forms cannot attach coins.
- Gnomes and the crowd bar are inline SVG built with `p/nt/svg/v0`. A
  gnome's colours come from a hash of the player's address; its hat,
  lantern (level 3), star (level 5) and gold trim (level 7) come from the
  level.
- All user-supplied text (titles, criteria) goes through
  `p/nt/markdown/sanitize/v0` (inline text and table cells), so it cannot
  inject links, HTML or forms. `TestRenderEscapesQuestionText` checks this.
- Every page does bounded work: lists stop after a fixed number of items
  and scans are capped.

## The website

`site/` is plain HTML, CSS and one script, with no build step, hosted on
Vercel (`vercel.json`). It holds no state of its own:

| It shows | Read with |
|---|---|
| Question cards, stats and the hero | `vm/qeval`: `QuestionCount()`, `Info(id)` |
| The connected player's record and forecasts | `vm/qeval`: `PlayerInfo(addr)`, `ForecastOf(id, addr)` |
| The top seers table | `vm/qrender` of the realm's `board` page |
| Gnomes | a JavaScript port of `score.Gnome`, checked against the realm's SVG |

Queries are JSON-RPC `abci_query` calls to the public gno.land mainnet RPC, sent as
simple CORS requests. Forecasts are an ordinary `/vm.m_call` of
`Forecast(id, prob)` signed in the Adena wallet, which the page first
switches (or adds) to gno.land mainnet (`gnoland-1`). `tests/site-check.js` runs the
page against a real node and compares everything it shows with the realm.

## Limits

| Limit | Value | Why |
|---|---|---|
| Forecasters per question | 300 | Bounds total scoring work |
| Jurors per dispute | 51 | Bounds `Finalize`; odd to make ties rarer |
| Score batch | 10 | Keeps each call well under wallet gas limits |
| History per player | 20 | Bounds player pages |
| Title | 10–140 bytes, one line | Readable tables |
| Resolution criteria | ≤ 2000 bytes | Bounds storage |
| Any time window | ≥ 60 seconds | Prevents unusable questions |

## Network compatibility

Seerhall runs on gno.land mainnet (`gnoland-1`) and was first deployed on
the Onyx testnet (`onyx-1`). Both run gnolang/gno v1.8.1.

- Built and tested at that exact gnolang/gno commit (`gno/GNO_COMMIT`).
- Imports only packages in Onyx's genesis (`gno/onyx-packages.txt`), which
  `tests/unit.sh` enforces; `scripts/deploy.sh` checks each one is live on
  the target chain before deploying. All four are on mainnet.
- Both networks store new code inert until the approval oracle (gpao)
  type-checks and enables it. `scripts/deploy.sh` waits for that; `tests/e2e.sh` runs
  the real gpao against a local node to rehearse it. Enabling used about
  9M gas for `score` and 24M for `hall`, against gpao's 100M budget.

## Design decisions

- **Probabilities, not bets.** A proper scoring rule makes honesty optimal
  without anyone needing to stake money, so the game is open to anyone and
  the crowd number is a clean signal.
- **Reputation gates the jury.** The people deciding outcomes are those
  with the best forecasting record, and they can't judge questions they
  have a stake in.
- **Deposits only for reporting.** Reporting and challenging cost a
  refundable deposit to discourage false reports; forecasting is free
  apart from fees.
- **Everything on-chain.** gnoweb renders the realm directly, so the game
  works with no hosted frontend and can't be taken down by one.
