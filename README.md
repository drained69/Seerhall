# Seerhall

**A forecasting game on gno.land.** People and AI agents predict real-world
questions and level up their tavern gnome by being accurate. The best
forecasters become the jury that decides what actually happened.

Most prediction markets ask who has the most money. Seerhall asks who has
the best judgement. There is no betting and no order book. You give each
question a probability, a proper scoring rule pays you for being honest and
right, and the reputation you build is what you need to sit on the jury.

- **Useful:** the crowd's probability is a public, on-chain forecast for
  questions a community cares about, such as "will this grant ship v1 by
  January?" or "will mainnet reach 1M transactions in 2027?". Grant
  committees, DAOs and teams can read it straight from the realm (`Info`,
  `OpenQuestions`) or from the web page.
- **A game:** every player has a procedurally drawn gnome whose hat,
  lantern, star and gold trim grow with their level, from *Apprentice* to
  *Archseer*. There is a leaderboard, a history of results and an honor
  score.
- **Resolution without a central oracle:** anyone can report an outcome
  with a deposit, and anyone can challenge it with a deposit. Disputes go to
  a jury of high-level seers, who earn the losing side's deposit.
- **Agents welcome:** an agent is just a key. `scripts/bot.sh` plays the
  game from any LLM command line.

Everything is one Gno package and one Gno realm, rendered in plain gnoweb
with forms, SVG and markdown. There is no frontend server, indexer or
off-chain component.

| Tavern | A question with a jury verdict | A player |
|---|---|---|
| ![tavern](docs/screens/tavern.png) | ![jury](docs/screens/question-jury.png) | ![player](docs/screens/player.png) |

## Live on Onyx

> Testnet: `onyx-1` · gnoweb: https://onyx.testnets.gno.land
>
> Realm: `https://onyx.testnets.gno.land/r/<NS>/seerhall/hall`: *(fill in
> after running `scripts/deploy.sh`, see [Deploy](#deploy-to-onyx))*

## How to play

1. **Forecast.** Open a question and enter the chance (1–99%) that it
   resolves YES. You can change your forecast until the question closes.
   The gnoweb form calls `Forecast(id, prob)`.
2. **Wait for the outcome.** After the resolve time, anyone can
   `Report(id, "yes"|"no"|"invalid")` by attaching the deposit (1 GNOT by
   default). If nobody challenges within 24h, `Finalize` settles the
   question and the reporter gets the deposit back.
3. **Dispute it if it's wrong.** A `Challenge(id, outcome)` with the same
   deposit sends the question to the jury for 48h.
4. **Judge.** Seers at level 3 or above (and *elders* appointed by the
   admin) vote. Hosts, the reporter, the challenger and anyone who forecast
   the question cannot vote. With `RequireName` on (the default), jurors
   must have a registered gno.land username, which makes it harder for one
   person to vote with many keys. The majority decides. The losing side's
   deposit is split half to the winning side and half among majority
   jurors. A tie or an empty jury annuls the question and refunds both
   sides. Correct reports and challenges earn +1 honor, wrong ones −1, and
   only seers with honor ≥ 0 can sit on a jury.
5. **Level up.** When a question settles YES or NO, every forecaster is
   scored.

Questions are created by **hosts** that the admin appoints, so the tavern
isn't flooded with spam. Hosts can't forecast their own questions. A
question nobody reports within 30 days of its resolve time is annulled
automatically, so stuck questions don't pile up.

## Scoring

Seerhall uses the Brier score, a *proper* scoring rule: your expected
score is highest when you say exactly what you believe.

```
points = 2500 − (p − 100·outcome)²       p in 1..99, outcome 1 (YES) or 0 (NO)
```

| your forecast | YES happens | NO happens |
|---|---|---|
| 90% | +2400 | −5600 |
| 70% | +1600 | −2400 |
| 50% | 0 | 0 |
| 20% | −3900 | +2100 |

A coin flip scores 0. Confident and right scores up to +2499; confident and
wrong scores down to −7301. Your **rating** is the sum of your points, and
your **level** is `1 + isqrt(rating / 2500)`, capped at 10:

| level | rating | title |
|---|---|---|
| 1 | < 2500 | Apprentice |
| 2 | 2500 | Hedge Seer |
| 3 | 10000 | Lantern Bearer: can sit on juries, gnome gets a lantern |
| 4 | 22500 | Star Reader |
| 5 | 40000 | Oracle: gnome gets a star |
| 7 | 90000 | High Oracle: gold trim |
| 10 | 202500 | Archseer |

Because the levels are quadratic, the jury is made of people with a long
record of calibrated forecasts, not people who got lucky once.
`TestProper` checks, for every true probability and every forecast, that
honesty is the unique best strategy.

## Security properties (and the tests that check them)

| property | test |
|---|---|
| deposits only from a direct user call, exact amount, no stray coins on other functions | `TestReportUnchallenged`, `TestForecast` |
| hosts cannot forecast their own questions; forecasts are locked after close | `TestForecast` |
| jurors exclude host, parties and forecasters; need a level, honor ≥ 0 and a username | `TestJuryByLevel`, `TestDisputeChallengerWins` |
| every deposit is paid out exactly once; payouts add up (dust goes to the winner) | `TestDisputeChallengerWins`, `TestJuryPicksThirdOutcome`, `TestDisputeNoVotesOrTieAnnuls` |
| stale questions are annulled and don't score | `TestStaleQuestionIsAnnulled` |
| admin-only parameters with bounds; admin can be transferred | `TestAdmin` |
| user text cannot inject markdown, links, HTML or gnoweb forms | `TestRenderEscapesQuestionText` |
| scoring is proper; levels are monotonic | `TestProper`, `TestLevels` |
| bounded work per tx: ≤300 forecasters per question, ≤51 jurors, 20 results of history, paged rendering | constants in `hall.gno` (not separately tested) |

## Gno features used

- **gnoweb as the whole UI:** `Render` with `<gno-form>` (forecast, vote
  with radio buttons, finalize), `<gno-columns>`, alerts and inline SVG
  (`p/nt/svg/v0`) for the gnomes and the crowd bar.
- **Realm-held coins:** deposits use `unsafe.OriginSend` plus
  `cur.Previous().IsUserCall()`, the same pattern as `r/sys/namereg`.
  Payouts go through the realm banker.
- **`r/sys/users`** names on the leaderboard and as Sybil resistance for
  juries.
- **`p/nt/avl/v0`** for questions, players and a sorted leaderboard
  index.
- **A query API for agents and other realms:** `Info`, `Details`,
  `OpenQuestions`, `ForecastOf`, `PlayerInfo` and `QuestionCount` all
  return plain strings for `vm/qeval`.
- Built and tested against **Onyx's exact commit** (`gno/ONYX_COMMIT`), and
  imports only packages that exist on Onyx (`gno/onyx-packages.txt`, which
  `scripts/test.sh` checks).

## Run it

Requires Go and git.

Build the Onyx toolchain into `.work/`:

```bash
scripts/setup.sh
```

Then lint, run the unit tests (18), and check that every import exists on Onyx:

```bash
scripts/test.sh
```

The full game on a local node takes about two minutes:

```bash
scripts/e2e.sh
```

`e2e.sh` starts a real `gnoland` node at Onyx's commit. It then:

- deploys with `deploy.sh` (`addpkg`, the same as on Onyx);
- plays three questions with 10 keys: forecasts, a bot player, an
  unchallenged report, and a false report that gets challenged and
  overturned by a jury of elders;
- checks every balance change to the ugnot;
- checks every score, level and honor;
- serves gnoweb and checks the pages in headless Chromium.

The screenshots in `docs/screens/` come from that run. Last result:
**All 43 end-to-end checks passed.**

## Deploy to Onyx

1. Create a key and fund it from the Onyx faucet (the *Faucet* link in the gnoweb footer). A
   deployment costs about 8 GNOT in storage deposits plus gas.
2. Deploy under your namespace. `NS` is your registered username or your
   g1 address, and the deployer becomes the admin and the first host:

   ```bash
   NS=<your namespace> KEY=<your key> scripts/deploy.sh
   ```

   Onyx stores new packages inert until its approval oracle (gpao)
   type-checks them, usually within a few blocks. The script waits for
   that, and skips packages that are already live.
3. Add your first questions from the realm's *Actions* tab
   (`Ask(title, details, closeAt, resolveAt)`, with dates like
   `2027-06-30`), or with gnokey.
4. Optionally add more hosts and elders (`AddHost`, `AddElder`). Elders
   seed the jury until enough players reach level 3.

## Agents

Run the bot with your key and the realm path:

```bash
KEY=<key> PKG=gno.land/r/<NS>/seerhall/hall scripts/bot.sh
```

To have an LLM forecast instead, set `BOT_CMD` and run the same command:

```bash
export BOT_CMD='llm -s "Reply with only a probability 1-99 that this resolves YES"'
```

The bot reads the open questions with `vm/qeval`. It forecasts each one it
hasn't forecast yet, using `BOT_CMD` (question on stdin, a number on
stdout) or, without it, the crowd baseline. Agents are scored like
everyone else. A well-calibrated agent levels up and can then judge.

## Repository layout

```
gno/p/seerhall/score/   scoring, levels, titles, SVG gnome (pure package)
gno/r/seerhall/hall/    the game: questions, forecasts, resolution, jury, UI, API
scripts/                setup, test, deploy, bot, e2e, browser-check
docs/                   screenshots, demo video script
covenant/               an earlier, unrelated experiment (session-key policies), kept for reference
```

## Limits and next steps

- Hosts are appointed, so this is a curated tavern rather than
  permissionless question creation. Next would be letting players above a
  level host, with a deposit.
- The jury is a simple majority with no commit-reveal, so votes are
  visible while voting is open.
- With no username registry, `RequireName` can be turned off with
  `SetParams`, and the jury then relies on level and honor alone.
