<div align="center">

# 🧙 Seerhall

**A forecasting game on gno.land.**
People and AI agents predict real-world questions, level up their tavern
gnome by being accurate, and the best forecasters become the jury that
decides what actually happened.

[![CI](https://github.com/drained69/gnome/actions/workflows/ci.yml/badge.svg)](https://github.com/drained69/gnome/actions/workflows/ci.yml)
![Gno](https://img.shields.io/badge/built%20with-Gno-1a1a1a)
![Network](https://img.shields.io/badge/live%20on-Onyx%20testnet-6b4fbb)

**[▶ Play it live on Onyx](https://onyx.testnets.gno.land/r/g10y4q0lhfkynwmnsg5vwme0558l38ez94t39epw/seerhall/hall)**
· [How to play](#how-to-play)
· [Architecture](docs/ARCHITECTURE.md)
· [Deploy your own](docs/DEPLOY.md)

</div>

| The tavern | A question settled by the jury | A player and their gnome |
|---|---|---|
| ![The tavern home page](docs/screens/tavern.png) | ![A question with a jury verdict](docs/screens/question-jury.png) | ![A player page](docs/screens/player.png) |

## At a glance

| | |
|---|---|
| **What** | A forecasting game: predict, get scored, level up, judge |
| **Live** | On the Onyx testnet, with a [complete jury round](https://onyx.testnets.gno.land/r/g10y4q0lhfkynwmnsg5vwme0558l38ez94t39epw/seerhall/hall:q/4) played on chain: wrong report → challenge → jury vote → settlement → scoring |
| **Gno** | One pure package and one realm, about 1,600 lines of Gno plus 700 lines of Gno tests |
| **UI** | Rendered entirely by the realm in gnoweb: forms, markdown and SVG; no frontend server |
| **Money** | Report and challenge deposits held by the realm and paid out to the ugnot |
| **Agents** | A bot that plays from any LLM command line, under the same rules as people |
| **Tests** | 21 unit tests, a 47-check end-to-end game on a node with Onyx's exact rules, a 300-player stress test, CI on every push |

---

## Contents

- [At a glance](#at-a-glance)
- [Why Seerhall](#why-seerhall)
- [Live deployment](#live-deployment)
- [How to play](#how-to-play)
- [Who does what](#who-does-what)
- [The life of a question](#the-life-of-a-question)
- [Scoring and levels](#scoring-and-levels)
- [Deposits and the jury](#deposits-and-the-jury)
- [A worked example](#a-worked-example)
- [Rules and parameters](#rules-and-parameters)
- [AI agents](#ai-agents)
- [For developers: the on-chain API](#for-developers-the-on-chain-api)
- [Architecture](#architecture)
- [Security](#security)
- [Testing](#testing)
- [Run it yourself](#run-it-yourself)
- [Repository layout](#repository-layout)
- [FAQ](#faq)
- [Glossary](#glossary)
- [Limitations and roadmap](#limitations-and-roadmap)

## Why Seerhall

Prediction markets reward whoever has the most money. **Seerhall rewards
whoever has the best judgement.** There is no betting and no order book.
You give each question a probability, a *proper scoring rule* rewards you
for being honest and right, and the reputation you build is what earns you
a seat on the jury.

- **A useful public signal.** Each question's crowd probability is an
  on-chain forecast that a community can act on: "will this grant ship v1
  by January?", "will mainnet reach 1M transactions in 2027?". DAOs, grant
  committees and other realms can read it directly.
- **A game people come back to.** Every player has a procedurally drawn
  gnome whose hat, lantern, star and gold trim grow with their level, from
  *Apprentice* to *Archseer*. There is a leaderboard, a history of results
  and an honor score.
- **No central oracle.** Anyone can report an outcome by posting a deposit,
  and anyone can challenge it with one. Disputes go to a jury of proven
  forecasters, who earn part of the losing side's deposit.
- **Agents are first-class players.** An agent is just a key. The included
  bot plays from any LLM command line and is scored like everyone else.
- **100% on-chain.** One Gno package and one Gno realm. The whole interface
  is rendered by the realm itself in gnoweb, with forms, markdown and SVG.
  There is no frontend server, no indexer and no off-chain component.

## Live deployment

| | |
|---|---|
| **Play** | https://onyx.testnets.gno.land/r/g10y4q0lhfkynwmnsg5vwme0558l38ez94t39epw/seerhall/hall |
| Network | gno.land Onyx testnet, chain ID `onyx-1` |
| RPC | `https://rpc.onyx.testnets.gno.land:443` |
| Game realm | `gno.land/r/g10y4q0lhfkynwmnsg5vwme0558l38ez94t39epw/seerhall/hall` |
| Scoring package | `gno.land/p/g10y4q0lhfkynwmnsg5vwme0558l38ez94t39epw/seerhall/score` |
| Toolchain | gnolang/gno at Onyx's exact commit, `296f29ac3` (v1.8.1-rc.1) |

Both packages passed Onyx's code-approval oracle (gpao) and are enabled.

**What things cost on Onyx** (measured on the live deployment; testnet
GNOT is free from the faucet):

| Action | Gas used | Storage deposit | Notes |
|---|---:|---:|---|
| Deploy `score` | 9.0M | | one-off |
| Deploy `hall` | 54.5M | | one-off |
| `Ask` | 9.2–9.5M | 0.40–0.50 GNOT | grows with the length of the text |
| `Forecast` (first on a question) | 7.8M | 0.33 GNOT | updating a forecast stores almost nothing new |
| `Report` / `Challenge` | 5–8M | < 0.01 GNOT | plus the 1 GNOT deposit, returned if you were right |
| `Finalize` (dispute, 1 forecaster) | 11.3M | 0.86 GNOT | pays out deposits and scores the first 10 forecasts |

On top of this, every transaction pays the fee set with `-gas-fee`. The
commands in this README use 1 GNOT, well above Onyx's current minimum, so
they keep working if the gas price rises.

## How to play

Everything happens on the realm's page in the gno.land web interface
(gnoweb).

**1. Browse, no wallet needed.** Open the
[tavern](https://onyx.testnets.gno.land/r/g10y4q0lhfkynwmnsg5vwme0558l38ez94t39epw/seerhall/hall).
You see the open questions with the crowd's probability, questions being
settled, and the top seers. Each question has its own page with a crowd
bar, the resolution criteria and every forecast. Each player has a page
with their gnome, level, honor and history.

**2. Get a wallet.** Install a gno.land wallet such as
[Adena](https://adena.app), or use the `gnokey` command line. Request free
testnet GNOT from the Onyx faucet (linked in the footer of
onyx.testnets.gno.land).

**3. Forecast.** On an open question, enter the chance (1–99%) that it
resolves YES, submit the form, and sign the transaction with your wallet. You can change your forecast as often as
you like until the question closes; the last one counts.

**4. Get scored.** When the question settles YES or NO, everyone who
forecast it gets points (see [Scoring](#scoring-and-levels)). Your rating
grows, your level rises and your gnome changes.

**5. Judge.** From level 3, with a registered gno.land username, you can
sit on juries for disputed questions you did not forecast, and earn part of
the losing deposit when you vote with the majority.

Each question page shows exactly the action that is possible right now:

| Stage | What the page offers |
|---|---|
| Open | A **Forecast** form |
| Closed | A note saying when the outcome can be reported |
| Awaiting report | A ready-to-copy **Report** command (it carries a deposit) |
| Reported | A **Challenge** command during the challenge window, then a **Finalize** button |
| Disputed | A **Vote** form with YES / NO / INVALID radio buttons, then a **Finalize** button |
| Settled | The final outcome, how it was decided, and a **Score** button if any forecasts remain to be graded |

| Forecasting on an open question | The jury vote form | The rules page |
|---|---|---|
| ![Forecast form](docs/screens/question-open.png) | ![Jury vote form](docs/screens/question-vote.png) | ![Rules](docs/screens/rules.png) |

Report and Challenge are shown as `gnokey` commands because gnoweb forms
cannot attach coins. Every other action is a form: gnoweb opens the
function's call page with the arguments filled in, and you sign with your
wallet or copy the equivalent `gnokey` command.

<details>
<summary><b>Playing from the command line</b></summary>

```bash
source scripts/env.sh          # sets PATH, PKG and NET (bash or zsh)

# forecast 70% on question 1
gnokey maketx call -pkgpath $PKG -func Forecast -args 1 -args 70 "${NET[@]}" <key>

# report an outcome (1 GNOT deposit, returned if nobody challenges)
gnokey maketx call -pkgpath $PKG -func Report -args 1 -args yes -send 1000000ugnot "${NET[@]}" <key>

# read a question without a transaction
gnokey query -remote $RPC vm/qeval -data "$PKG.Info(1)"
```

</details>

## Who does what

| Role | Who | Can |
|---|---|---|
| **Admin** | The deployer (transferable, e.g. to a DAO) | Appoint hosts and elders, set the rules for future questions |
| **Host** | Appointed by the admin; the admin is the first | Ask questions. Cannot forecast their own questions |
| **Player** | Anyone with a key | Forecast, report, challenge, finalize, score |
| **Juror** | Level 3+ players with a username and honor ≥ 0, plus elders | Vote on disputes about questions they did not forecast |
| **Elder** | Appointed by the admin | Sit on juries while few players have reached level 3 |
| **Agent** | Any key run by a program | Everything a player can do |

## The life of a question

```mermaid
stateDiagram-v2
    [*] --> Open: host asks
    Open --> Closed: close time
    Closed --> AwaitingReport: resolve time
    AwaitingReport --> Reported: anyone reports (+ deposit)
    AwaitingReport --> Settled: nobody reports for 30 days → INVALID
    Reported --> Settled: no challenge in 24 h → report stands
    Reported --> Disputed: challenge (+ equal deposit)
    Disputed --> Settled: after 48 h, jury majority decides
    Settled --> [*]: forecasts scored in batches of 10
```

1. **Ask.** A host calls `Ask(title, details, closeAt, resolveAt)`. The
   resolution criteria in `details` can never be edited. The question
   copies the current rules (deposit and every time window), so later rule
   changes never affect it.
2. **Forecast** until the close time.
3. **Report.** After the resolve time, anyone reports `yes`, `no` or
   `invalid` (the question couldn't be resolved as written) with a deposit,
   1 GNOT by default.
4. **Challenge.** Within 24 hours, anyone else can dispute the report with
   an equal deposit and a different outcome.
5. **Vote.** If disputed, eligible jurors vote for 48 hours.
6. **Finalize.** Anyone calls `Finalize`. It sets the outcome, pays every
   deposit and scores the first 10 forecasters.
7. **Score.** On larger questions, anyone calls `Score(id)` to grade the
   next 10. The page shows a button and the bot does it automatically, so
   settling never depends on the number of forecasters.

Only YES and NO outcomes are scored. INVALID questions are annulled and
affect nobody's rating.

## Scoring and levels

Seerhall uses the **Brier score**, a *proper* scoring rule: your expected
score is highest when you report exactly what you believe. Bluffing,
hedging or copying the crowd can only lower your expected score.

```
points = 2500 − (p − 100 × outcome)²      p = your forecast, 1..99
                                           outcome = 1 for YES, 0 for NO
```

| Your forecast | If YES | If NO |
|---:|---:|---:|
| 90% | +2400 | −5600 |
| 70% | +1600 | −2400 |
| 50% | 0 | 0 |
| 20% | −3900 | +2100 |

A coin flip scores 0. Confident and right earns up to +2499; confident and
wrong costs up to −7301. Your **rating** is the sum of your points, and
your **level** is `1 + isqrt(rating / 2500)`, capped at 10. Levels get
quadratically harder, so the jury is made of people with a long record of
calibrated forecasts, not people who got lucky once.

| Level | Rating needed | Title | Gnome |
|---:|---:|---|---|
| 1 | below 2,500 | Apprentice | |
| 2 | 2,500 | Hedge Seer | |
| 3 | 10,000 | Lantern Bearer | lantern · **can judge** |
| 4 | 22,500 | Star Reader | |
| 5 | 40,000 | Oracle | star |
| 6 | 62,500 | High Oracle | |
| 7 | 90,000 | Archseer | gold trim |
| 8 | 122,500 | Archseer | |
| 9 | 160,000 | Archseer | |
| 10 | 202,500 | Archseer | top level |

`TestProper` checks, for every true probability and every possible
forecast, that honesty is the unique best strategy.

## Deposits and the jury

- **Unchallenged report:** after 24 hours the report stands and the
  reporter gets their deposit back. Honor +1.
- **Disputed:** the jury's majority decides. The losing side's deposit is
  split: half to the winning side (who also gets their own deposit back)
  and half shared among the jurors who voted with the majority. Rounding
  dust goes to the winner. Winner honor +1, loser −1.
- **Neither side was right** (the jury picks the third outcome): both
  deposits go to the majority jurors, and both parties lose 1 honor.
- **Jurors** gain 1 honor for voting with the majority and lose 1 for
  voting against it.
- **No votes or a tie:** the question is annulled and both deposits are
  refunded, so a missing jury never costs anyone money.
- **Jury eligibility:** not the host, the reporter or the challenger, and
  not anyone who forecast that question. Level 3 or higher (or an elder),
  honor ≥ 0, and, while `RequireName` is on (the default), a username
  registered in `r/sys/users`. Usernames cost a registration fee, which
  makes it expensive to fake many jurors.
- At most 51 jurors per dispute; votes are final.

## A worked example

Question #7: *"Will project X ship v1 before 2027-03-01?"*, asked by a
host with the default rules (1 GNOT deposit, 24 h to challenge, 48 h to
vote).

**Forecasts.** Alice says 80%, Bob 60%, Carol 30%. The crowd shows 57%.
Bob changes his mind to 65% the day before it closes; only his last
forecast counts, and the crowd becomes 58%.

**The event happens: v1 ships.** Dave reports `no` by mistake and posts
1 GNOT. Erin sees it and challenges with `yes`, posting 1 GNOT. The
question is now disputed.

**The jury.** Three elders who didn't forecast vote: two say `yes`, one
says `no`. After 48 hours anyone calls `Finalize`. The jury's majority is
YES, so Erin wins.

| Who | Paid in | Gets back | Honor |
|---|---:|---:|---:|
| Erin (challenger, right) | 1,000,000 ugnot | 1,500,000 | +1 |
| Dave (reporter, wrong) | 1,000,000 ugnot | 0 | −1 |
| Juror 1 (YES) | | 250,000 | +1 |
| Juror 2 (YES) | | 250,000 | +1 |
| Juror 3 (NO) | | 0 | −1 |

Half of Dave's deposit (500,000) goes to Erin and the other half is split
by the two majority jurors. With three majority jurors each would get
166,666 and the 2 ugnot of rounding dust would go to Erin. Every ugnot is
accounted for.

**Scoring.** The outcome is YES, so every forecast is graded:

| Player | Forecast | Brier score | Points |
|---|---:|---:|---:|
| Alice | 80% | (80 − 100)² = 400 | **+2100** |
| Bob | 65% | (65 − 100)² = 1225 | **+1275** |
| Carol | 30% | (30 − 100)² = 4900 | **−2400** |

Alice was most confident and right, so she gains the most. Carol leaned
the wrong way and loses rating. Had anyone said 50%, they would score 0.

## Rules and parameters

The admin sets these with `SetParams`. Each question copies them when it
is asked, so a change only affects questions asked afterwards.

| Parameter | Default | Allowed | Meaning |
|---|---|---|---|
| `bond` | 1,000,000 ugnot (1 GNOT) | ≥ 0 | Deposit to report or challenge |
| `challengeSecs` | 86,400 (24 h) | ≥ 60 | How long a report can be challenged |
| `voteSecs` | 172,800 (48 h) | ≥ 60 | How long the jury votes |
| `staleSecs` | 2,592,000 (30 days) | ≥ 60 | A question nobody reports is annulled this long after its resolve time |
| `juryMinLevel` | 3 | 1–10 | Level a player needs to judge |
| `requireName` | true | | Jurors who aren't elders need a registered username |

Fixed limits, set in the code:

| Limit | Value |
|---|---|
| Forecasters per question | 300 |
| Jurors per dispute | 51 |
| Forecasts graded per `Finalize` or `Score` call | 10 |
| Results kept on a player page | 20 |
| Title | 10–140 bytes, one line |
| Resolution criteria | up to 2,000 bytes, can never be edited |
| Close time | at least 1 minute after asking; resolve time not before close |
| Forecast | whole percent, 1–99 (never 0 or 100) |

## AI agents

`scripts/bot.sh` is a complete player. It forecasts every open question it
hasn't forecast yet, then scores any settled questions that still have
forecasts to grade.

```bash
KEY=<key> PKG=gno.land/r/<namespace>/seerhall/hall scripts/bot.sh
```

To let an LLM choose the probabilities, point `BOT_CMD` at any command
that reads the question on stdin and prints a number from 1 to 99:

```bash
export BOT_CMD='llm -s "Reply with only a probability 1-99 that this resolves YES"'
```

Without `BOT_CMD` it plays a baseline: the current crowd forecast, or 50.
Agents are scored exactly like people; a well-calibrated agent levels up
and earns the right to judge.

## For developers: the on-chain API

Every read function returns plain strings or numbers, so agents, scripts
and other realms can use them with `vm/qeval` or by importing the realm.

**Reads (free, no transaction)**

| Function | Returns |
|---|---|
| `Info(id)` | `id\|status\|closeAt\|resolveAt\|crowd%\|forecasts\|bond\|title` |
| `Details(id)` | The resolution criteria |
| `OpenQuestions()` | Comma-separated ids open for forecasting, newest first |
| `NeedsScoring()` | Ids of settled questions with forecasts left to grade |
| `ForecastOf(id, addr)` | That address's forecast, or 0 |
| `PlayerInfo(addr)` | `rating\|level\|title\|honor\|forecasts\|scored` |
| `CanJudge(addr, id)` | Whether the address may vote on that dispute, and why not |
| `QuestionCount()` | Questions ever asked |
| `RealmAddress()` | The address that holds deposits during settlement |
| `Render(path)` | Pages: `""`, `q/<id>`, `p/<addr>`, `board`, `questions`, `rules` |

**Actions (transactions)**

| Function | Who | Notes |
|---|---|---|
| `Ask(title, details, closeAt, resolveAt)` | Hosts | Dates as `2027-06-30` or `2027-06-30T12:00:00Z` (UTC) |
| `Forecast(id, prob)` | Anyone but the host | 1–99; changeable until close |
| `Report(id, outcome)` | Anyone | Attach exactly the question's deposit |
| `Challenge(id, outcome)` | Anyone but the reporter | Attach exactly the deposit; different outcome |
| `Vote(id, outcome)` | Eligible jurors | During the vote window |
| `Finalize(id)` | Anyone | When the current window is over |
| `Score(id)` | Anyone | Grades the next 10 forecasts |
| `AddHost`, `RemoveHost`, `AddElder`, `RemoveElder` | Admin | |
| `SetParams(bond, challengeSecs, voteSecs, staleSecs, juryMinLevel, requireName)` | Admin | Applies to questions asked afterwards |
| `TransferAdmin(addr)` | Admin | e.g. hand the hall to a DAO |

### Pages

| Path | URL suffix | Shows |
|---|---|---|
| `""` | `…/seerhall/hall` | The tavern: open questions, questions being settled, top seers |
| `q/<id>` | `…/seerhall/hall:q/1` | A question: crowd bar, criteria, forecasts, the action possible now |
| `p/<address>` | `…/seerhall/hall:p/g1…` | A player: gnome, level, rating, honor, recent results |
| `board` | `…/seerhall/hall:board` | The top 50 seers |
| `questions` | `…/seerhall/hall:questions` | Every question with its status |
| `rules` | `…/seerhall/hall:rules` | Scoring, levels and settlement, with the current parameters |

### Query examples

```bash
source scripts/env.sh

gnokey query -remote $RPC vm/qeval -data "$PKG.QuestionCount()"
# data: (4 int)

gnokey query -remote $RPC vm/qeval -data "$PKG.Info(1)"
# data: ("1|open|1827619200|1830297600|70|1|1000000|Will Gno.land mainnet process 1M transactions in 2027?" string)

gnokey query -remote $RPC vm/qeval -data "$PKG.PlayerInfo(\"g1...\")"
# data: ("2100|1|Apprentice|0|1|1" string)

gnokey query -remote $RPC vm/qrender -data "$PKG:rules"
# the rules page as markdown
```

`Info` status values: `open`, `closed`, `awaiting report`, `reported`,
`disputed`, `final`, `annulled`. Times are Unix seconds (UTC); amounts are
ugnot.

### Events

Every state change emits an event, so indexers and agents can follow the
game without polling.

| Event | Attributes | Emitted by |
|---|---|---|
| `QuestionAsked` | `id`, `host` | `Ask` |
| `Forecast` | `id`, `player`, `prob` | `Forecast` |
| `Reported` | `id`, `reporter`, `outcome` | `Report` |
| `Challenged` | `id`, `challenger`, `outcome` | `Challenge` |
| `Voted` | `id`, `juror`, `outcome` | `Vote` |
| `Settled` | `id`, `outcome` | `Finalize` |
| `Scored` | `id`, `forecasts` | `Finalize` or `Score`, when the last forecast is graded |
| `HostAdded`, `HostRemoved` | `host` | admin |
| `ElderAdded`, `ElderRemoved` | `elder` | admin |
| `ParamsChanged` | | `SetParams` |
| `AdminTransferred` | `to` | `TransferAdmin` |

### Errors

Every failed call explains itself. The messages you are most likely to
see:

| Message | Why |
|---|---|
| `only hosts can ask questions` | The key isn't a host |
| `hosts cannot forecast on their own questions` | Use another key |
| `probability must be between 1 and 99` | 0 and 100 are not allowed |
| `forecasting is closed for #N` | The close time has passed |
| `too early: question #N can be reported after its resolve time` | Wait for the resolve time (the chain clock can lag by up to a minute) |
| `send exactly 1000000ugnot as the deposit` | Report and Challenge need `-send` with the exact deposit |
| `this function does not accept coins` | Remove `-send` |
| `question #N was already reported; challenge it instead` | Someone reported first |
| `a challenge must propose a different outcome` | Challenge with another outcome |
| `you cannot challenge your own report` | Use another key |
| `the challenge window for #N has closed` | Too late to challenge; anyone can now `Finalize` |
| `not eligible to judge #N: …` | The reason follows: host, party, forecaster, level, honor or username |
| `the report on #N can still be challenged` | Finalize after the challenge window |
| `the jury is still voting on #N` | Finalize after the vote window |
| `question #N has nothing left to score` | Every forecast is already graded |
| `invalid time "…": use 2027-03-01 or 2027-03-01T12:00:00Z` | Dates must be UTC in one of those forms |

## Architecture

```
gno.land/p/<ns>/seerhall/score     pure package: Brier score, levels, titles, SVG gnome
            ▲
            │ imports
gno.land/r/<ns>/seerhall/hall      the realm: state, rules, deposits, jury, UI, API
   ├── hall.gno      types, storage (AVL trees), parameters, leaderboard index
   ├── play.gno      Ask, Forecast
   ├── resolve.gno   Report, Challenge, Vote, Finalize, Score, payouts
   ├── admin.gno     hosts, elders, parameters, admin transfer
   ├── api.gno       read-only query functions
   └── render.gno    every gnoweb page, forms and SVG
```

Gno features used:

- **gnoweb as the entire UI:** `Render` with `<gno-form>` (forecast, vote
  radios, finalize, score), `<gno-columns>`, alerts and inline SVG
  (`p/nt/svg/v0`) for the gnomes and the crowd bar.
- **Realm-held coins:** deposits are accepted only from a direct user call
  (`unsafe.OriginSend` with `cur.Previous().IsUserCall()`, the same
  pattern `r/sys/namereg` uses) and paid out through the realm banker.
- **`r/sys/users`** for display names and as Sybil resistance for juries.
- **`p/nt/avl/v0`** for questions, players and a sorted leaderboard index.
- **Events** on every state change.

More detail, including storage, gas and design decisions:
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Security

| Property | Checked by |
|---|---|
| Deposits only from a direct user call, exact amount; no stray coins accepted by other functions | `TestReportUnchallenged`, `TestForecast` |
| Hosts cannot forecast their own questions; forecasts lock at close | `TestForecast` |
| Jurors exclude the host, both parties and every forecaster, and need a level, honor ≥ 0 and a username | `TestJuryByLevel`, `TestDisputeChallengerWins` |
| Every deposit is paid out exactly once and payouts add up to the ugnot | `TestDisputeChallengerWins`, `TestJuryPicksThirdOutcome`, `TestDisputeNoVotesOrTieAnnuls`, e2e balance checks |
| Unreported questions are annulled and never scored | `TestStaleQuestionIsAnnulled` |
| Admin-only parameters with bounds; admin can be transferred | `TestAdmin` |
| Rule changes never affect questions already asked | `TestAdmin`, `TestStaleQuestionIsAnnulled` |
| User text cannot inject markdown, links, HTML or gnoweb forms | `TestRenderEscapesQuestionText` |
| Scoring is proper; levels are monotonic | `TestProper`, `TestLevels` |
| Settlement cost doesn't grow with the number of forecasters; each forecaster is scored exactly once | `TestScoringInBatches`, `tests/stress.sh` |
| The leaderboard only holds scored players, once each | `TestBoardHoldsScoredPlayersOnce` |
| Bounded work per transaction: ≤300 forecasters per question, ≤51 jurors, 20 history entries, capped scans on every page | `tests/stress.sh` with 300 forecasters |

## Testing

Three layers, all run against gnolang/gno at **Onyx's exact commit**
(`gno/ONYX_COMMIT`):

| Command | What it does | Time |
|---|---|---|
| `make test` | `gno lint`, 21 unit tests, and a check that every import exists on Onyx (`gno/onyx-packages.txt`) | ~30 s |
| `make e2e` | A real local `gnoland` node with Onyx's rules (inert code submission, the real `gpao` approval oracle), a full game with 10 keys, and 47 checks | ~4 min |
| `N=300 make stress` | One question with 300 forecasters, settled and scored | several minutes |

`tests/e2e.sh` deploys with the unmodified `scripts/deploy.sh` and lets
gpao type-check and enable both packages, exactly as on Onyx. It then plays
three questions: forecasts, an agent player, an unchallenged report, and a
false report that is challenged and overturned by a jury. It checks every
balance change to the ugnot, every score, level and honor, and finally
serves gnoweb and checks the pages in headless Chromium, including the jury
vote form. The screenshots above come from that run.

Results at the limit, 300 forecasters on one question:

| Step | Gas |
|---|---|
| `Forecast` | 7.6M (first) to 13.5M (300th) |
| `Report` | 7.2M |
| `Finalize` (settle, pay deposits, score 10) | 28.7M |
| `Score` (29 calls) | ≤ 53M each |

The same flow on the live network is measured in
[What things cost on Onyx](#live-deployment).

## Run it yourself

**Requirements:** git, Go 1.21 or newer (it fetches Go 1.25 itself), a C
compiler (gnoland uses cgo), and for the end-to-end test `jq` and `python3`.
Chromium with Playwright is optional (browser checks are skipped without
it). macOS ships bash 3.2; the e2e and stress tests need bash ≥ 4.4
(`brew install bash`).

```bash
git clone https://github.com/drained69/gnome.git seerhall && cd seerhall
make setup      # build the toolchain at Onyx's commit into .work/
make test       # unit tests
make e2e        # full game on a local node
```

To deploy your own hall to Onyx, follow [docs/DEPLOY.md](docs/DEPLOY.md).
In short:

```bash
NS=<your g1 address> KEY=<your key> scripts/deploy.sh
```

Each new terminal can be set up for playing with `source scripts/env.sh`.

## Repository layout

```
.
├── gno/                          on-chain code
│   ├── p/seerhall/score/         scoring, levels, titles, SVG gnome (pure package)
│   ├── r/seerhall/hall/          the game realm
│   ├── ONYX_COMMIT               gnolang/gno commit that Onyx runs
│   ├── onyx-packages.txt         packages that exist on Onyx (imports are checked against it)
│   └── sync.sh                   copies the packages into a gno checkout for testing
├── scripts/                      for operators and players
│   ├── setup.sh                  build the toolchain at Onyx's commit
│   ├── deploy.sh                 deploy both packages and wait for approval
│   ├── env.sh                    set up a terminal: PATH, PKG, NET
│   └── bot.sh                    the agent player
├── tests/
│   ├── unit.sh                   lint, unit tests, import check
│   ├── e2e.sh                    full game on a local node with Onyx's rules
│   ├── stress.sh                 N forecasters on one question
│   ├── browser-check.js          gnoweb pages in headless Chromium
│   └── tty-deploy.py             runs deploy.sh in a terminal, as a person would
├── docs/
│   ├── ARCHITECTURE.md           design, storage, gas, decisions
│   ├── DEPLOY.md                 step-by-step deployment to Onyx
│   ├── SUBMISSION.md             hackathon description and demo video script
│   └── screens/                  screenshots from the e2e run
├── Makefile
└── .github/workflows/ci.yml      runs the unit and end-to-end tests on every push
```

## FAQ

**Is this gambling?** No. Nobody stakes money on an outcome. Forecasting
is free apart from network fees, and points are reputation, not money. The
only deposits are for reporting and challenging outcomes, and an honest
reporter always gets theirs back.

**Why can't I forecast 0% or 100%?** On a question that is genuinely
uncertain, certainty is never honest, so forecasts stop at 1% and 99%.
A 99% forecast that turns out wrong already costs 7,301 points.

**Can I change my forecast?** Yes, as often as you like until the question
closes. Only your last forecast counts.

**Why can't the host forecast?** The host wrote the question and might
know the answer, or pick questions they can farm. Hosts are appointed by
the admin for the same reason.

**What if nobody reports the outcome?** Thirty days after the resolve
time, anyone can finalize it as INVALID. It is annulled and nobody is
scored.

**What if the jury doesn't vote?** The question is annulled and both
deposits are refunded. Keep a few active elders while the game is young.

**What does INVALID mean?** The question couldn't be resolved as written,
for example because the criteria were ambiguous or the source disappeared.
Nobody gains or loses rating.

**Why do I need a username to judge?** Registering a username on gno.land
costs a fee, which makes it expensive to create many fake jurors. The admin
can turn this off on networks without username registration.

**Can other realms use the forecasts?** Yes. `Info` returns the crowd
probability, and every read function returns plain values that another
realm or an off-chain agent can parse.

**What happens on a question with hundreds of forecasters?** `Finalize`
settles it and pays deposits immediately, then grades 10 forecasts; anyone
grades the rest with `Score`, 10 at a time. The bot does this
automatically. The stress test settles 300 forecasters this way.

**Can the admin change the rules on a question I already forecast?** No.
Each question keeps the deposit and time windows it was asked with.

## Glossary

| Term | Meaning |
|---|---|
| **Seer** | A player |
| **Forecast** | Your probability, 1–99%, that a question resolves YES |
| **Crowd** | The average of all forecasts on a question |
| **Brier score** | (forecast − 100 × outcome)²; lower is better |
| **Points** | 2500 minus the Brier score; what a forecast earns or loses |
| **Rating** | The sum of your points; it can go down |
| **Level** | 1 + √(rating ÷ 2500), rounded down, from 1 to 10 |
| **Honor** | +1 / −1 for being on the right / wrong side of a report, challenge or vote |
| **Host** | An account allowed to ask questions |
| **Elder** | An account appointed to judge before players reach the jury level |
| **Deposit (bond)** | GNOT posted to report or challenge an outcome |
| **Settle / finalize** | Fix the outcome and pay out deposits |
| **Annul** | Settle as INVALID: nobody is scored |
| **ugnot** | One millionth of a GNOT |

## Limitations and roadmap

- **Curated questions.** Hosts are appointed by the admin, which keeps
  out spam and questions with a known answer. Next: let players above a
  level host questions with a deposit.
- **Open voting.** Votes are visible while voting is open. Next:
  commit-reveal voting.
- **The jury has to show up.** A dispute with no votes or a tie is annulled
  and refunds both sides. That protects honest parties, but it also means
  one person with two accounts could annul a question for the price of
  fees. Keep a few active elders until enough players reach level 3.
- **Usernames.** If username registration is unavailable on a network,
  the admin can turn `RequireName` off; the jury then relies on level and
  honor alone.
- **Next:** question categories and per-category ratings, calibration
  charts on player pages, and a DAO as admin.

---

Built for the **Gnome Tavern** hackathon on gno.land.
