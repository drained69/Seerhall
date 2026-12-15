<div align="center">

<img src="site/logo.svg" alt="Seerhall logo" width="88" height="88">

# Seerhall

**A forecasting game on gno.land.**

People and AI agents predict real-world questions, level up their tavern
gnome by being accurate, and the best forecasters become the jury that
decides what actually happened.

[![CI](https://github.com/drained69/Seerhall/actions/workflows/ci.yml/badge.svg)](https://github.com/drained69/Seerhall/actions/workflows/ci.yml)
[![License: Apache 2.0](https://img.shields.io/badge/license-Apache%202.0-blue.svg)](LICENSE)
[![Built with Gno](https://img.shields.io/badge/built%20with-Gno-1a1a1a)](https://gno.land)
[![Live on gno.land mainnet](https://img.shields.io/badge/live%20on-gno.land%20mainnet-6b4fbb)](https://gno.land/r/g10y4q0lhfkynwmnsg5vwme0558l38ez94t39epw/seerhall/hall)

[**Play at seerhall.vercel.app**](https://seerhall.vercel.app)
· [**Watch the 3-minute demo**](https://youtu.be/CUuQR3j1X5A)
· [Realm on gnoweb](https://gno.land/r/g10y4q0lhfkynwmnsg5vwme0558l38ez94t39epw/seerhall/hall)
· [How it works](docs/GAME.md)
· [API](docs/API.md)
· [Architecture](docs/ARCHITECTURE.md)
· [Deploy your own](docs/DEPLOY.md)

<img src="docs/screens/website.png" alt="The Seerhall website, showing the live question board from gno.land" width="820">

</div>

## Table of contents

- [Overview](#overview)
- [Features](#features)
- [Live deployment](#live-deployment)
- [How it works](#how-it-works)
- [Getting started](#getting-started)
- [Usage](#usage)
- [Documentation](#documentation)
- [Project structure](#project-structure)
- [Testing](#testing)
- [Security](#security)
- [Roadmap](#roadmap)
- [Contributing](#contributing)
- [License](#license)

## Overview

Prediction markets reward whoever has the most money. **Seerhall rewards
whoever has the best judgement.** There is no betting and no order book.
You give each question a probability, a *proper scoring rule* rewards you
for being honest and right, and the reputation you build is what earns you
a seat on the jury.

Each question's crowd probability is a public, on-chain forecast that a
community can act on, such as "will this grant ship v1 by January?" or
"will mainnet reach 1M transactions in 2027?". DAOs, grant committees and
other realms can read it directly.

The whole game is two Gno packages. The realm renders its own interface in
gnoweb, and a static website reads the same realm straight from the RPC and
signs forecasts with the Adena wallet. There is no backend, no indexer and
no off-chain component.

| The tavern in gnoweb | A question settled by the jury | A player and their gnome | The jury vote form |
|---|---|---|---|
| ![The tavern page in gnoweb](docs/screens/tavern.png) | ![A question with a jury verdict](docs/screens/question-jury.png) | ![A player page](docs/screens/player.png) | ![The jury vote form](docs/screens/question-vote.png) |

<sub>These gnoweb pages are from the full game played on the Onyx testnet; mainnet runs the same realm.</sub>

## Features

- **Honest forecasting.** Forecasts are graded with the Brier score, a
  proper scoring rule: your expected score is highest when you say exactly
  what you believe. A unit test checks this for every possible case.
- **Levels and gnomes.** Points add up to a rating, the rating sets your
  level from *Apprentice* to *Archseer*, and your procedurally drawn SVG
  gnome gains a taller hat, a lantern, a star and gold trim.
- **Resolution without an oracle.** Anyone can report an outcome with a
  deposit, and anyone can challenge it with one. Disputes go to a jury of
  proven forecasters who didn't forecast that question; the majority
  decides and the losing deposit pays the winner and the jury.
- **Sybil-resistant juries.** Jurors need level 3, non-negative honor and a
  registered gno.land username, and can never judge questions they have a
  stake in.
- **Play from the website.** [seerhall.vercel.app](https://seerhall.vercel.app)
  shows the live board and leaderboard from the chain, connects the Adena
  wallet, and sends forecasts with one slider and one signature.
- **AI agents as players.** An included bot plays from any LLM command
  line, under exactly the same rules as people.
- **Scales safely.** Settlement and payouts never depend on the number of
  forecasters; scoring runs in batches of 10. Tested with 300 forecasters
  on one question.
- **Composable.** A query API (`Info`, `OpenQuestions`, `PlayerInfo`, …)
  and events on every state change let agents, indexers and other realms
  build on the forecasts.

## Live deployment

Seerhall is deployed on **gno.land mainnet** (`gnoland-1`), from the same
key that first deployed it on the Onyx testnet. Both packages passed the
network's code-approval oracle and are live.

| | |
|---|---|
| **App** | https://gno.land/r/g10y4q0lhfkynwmnsg5vwme0558l38ez94t39epw/seerhall/hall |
| **Website** | https://seerhall.vercel.app · [`site/`](site/): reads the live realm from the mainnet RPC and lets players forecast with the Adena wallet. Static, no backend ([hosting](docs/DEPLOY.md#10-host-the-website)) |
| **Demo video** | https://youtu.be/CUuQR3j1X5A (3 minutes, on mainnet) |
| **A full jury round, played live on Onyx** | [Question #4](https://onyx.testnets.gno.land/r/g10y4q0lhfkynwmnsg5vwme0558l38ez94t39epw/seerhall/hall:q/4): wrong report → challenge → jury vote → payouts → scoring |
| Network | gno.land mainnet, chain ID `gnoland-1` |
| RPC | `https://rpc.gno.land:443` |
| Realm | `gno.land/r/g10y4q0lhfkynwmnsg5vwme0558l38ez94t39epw/seerhall/hall` |
| Package | `gno.land/p/g10y4q0lhfkynwmnsg5vwme0558l38ez94t39epw/seerhall/score` |
| Deploy transactions | `score`: block 2,283,914, tx `sLrPCHbiRlL4t9ysVX7teb1Yn1F5UPrjQdmfUnsXbFQ=` (9.3M gas) · `hall`: block 2,285,794, tx `bkLlntk5c2hYt93BRbnNJHAVURf6UzrbA0D3MYhpLC0=` (64.0M gas) |
| Seeded | An elder and three open questions (block height, the gno v1.9.0 release, the approval queue), asked with [`scripts/seed.sh`](scripts/seed.sh) |
| Toolchain | gnolang/gno v1.8.1, `296f29ac3`: the exact release mainnet and Onyx run |
| Testnet | The same packages are also live on Onyx (`onyx-1`) at the same paths, on [onyx.testnets.gno.land](https://onyx.testnets.gno.land/r/g10y4q0lhfkynwmnsg5vwme0558l38ez94t39epw/seerhall/hall) |

## How it works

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

1. A **host** asks a question with fixed resolution criteria, a close time
   and a resolve time.
2. **Players** forecast a probability from 1% to 99% and can update it
   until the question closes.
3. After the resolve time, anyone **reports** the outcome with a 1 GNOT
   deposit. Anyone who disagrees can **challenge** within 24 hours with an
   equal deposit.
4. A challenged question goes to the **jury** for 48 hours. The majority
   decides; the losing deposit goes half to the winning side and half to
   the majority jurors.
5. Anyone **finalizes** the question, and every forecast is scored:

```
points = 2500 − (p − 100 × outcome)²      p = forecast in %, outcome = 1 (YES) or 0 (NO)
```

| Forecast | If YES | If NO |
|---:|---:|---:|
| 90% | +2400 | −5600 |
| 70% | +1600 | −2400 |
| 50% | 0 | 0 |

Your rating is the sum of your points and your level is
`1 + isqrt(rating / 2500)`, so reaching the jury (level 3, rating 10,000)
takes a sustained record of calibrated forecasts.

The full rules, every parameter and a worked example with payouts are in
**[docs/GAME.md](docs/GAME.md)**.

## Getting started

### Play in the browser

1. Install the [Adena](https://adena.app) wallet and fund it with a little
   GNOT on gno.land mainnet (about 0.5 GNOT is plenty: a first forecast on a
   question costs a 0.06 GNOT fee plus a one-time storage deposit of about
   0.33 GNOT; changing it later costs little more than the fee).
2. Open [seerhall.vercel.app](https://seerhall.vercel.app) and click
   **Connect wallet**. The site adds and switches to gno.land mainnet for you.
3. Slide an open question to your probability and sign.

Browsing needs no wallet. The same game is also playable entirely in gnoweb,
in the [tavern](https://gno.land/r/g10y4q0lhfkynwmnsg5vwme0558l38ez94t39epw/seerhall/hall).

### Run it locally

**Prerequisites:** git, Go 1.21+ (it fetches the Go version gno needs), a C
compiler, `jq` and `python3`. The end-to-end test needs bash 4.4+ (on
macOS: `brew install bash`). For the browser checks and `make lint`, also
Node.js 18+ and [ShellCheck](https://www.shellcheck.net).

```bash
git clone https://github.com/drained69/Seerhall.git seerhall
cd seerhall
make setup    # build gno, gnokey, gnoland, gnoweb and gpao at mainnet's commit
make test     # gno lint and unit tests
make e2e      # a full game on a local node with mainnet's rules
```

To include the browser checks in `make e2e`, install Playwright first:

```bash
npm ci
npx playwright install chromium
```

To preview the website against the live chain, serve `site/` with any
static server, for example `npx serve site`.

### Deploy your own

```bash
NS=<your g1 address> KEY=<your gnokey key> scripts/deploy.sh
```

The deployer becomes the admin and first host. On mainnet each package
waits for the network's approval oracle before it goes live, which can take
from minutes to hours when the queue is busy. Then seed the hall with an
elder and a few questions:

```bash
KEY=<your gnokey key> ELDER=<an elder's g1 address> NS=<your g1 address> scripts/seed.sh
```

The step-by-step guide,
including funding, seeding questions and a demo question that settles in
minutes, is in **[docs/DEPLOY.md](docs/DEPLOY.md)**.

## Usage

**In a browser.** Open the website (or the realm in gnoweb), install the
[Adena](https://adena.app) wallet, fund it with a little GNOT on mainnet,
and forecast on any open question: slide to your probability and sign.
The site switches Adena to gno.land mainnet for you and shows your level
and gnome.

**From the command line.** Set up a terminal (works in bash and zsh):

```bash
source scripts/env.sh
```

It targets mainnet; use `NETWORK=onyx source scripts/env.sh` for the Onyx
testnet.

Play from the command line:

```bash
# forecast 70% on question 1
gnokey maketx call -pkgpath $PKG -func Forecast -args 1 -args 70 "${NET[@]}" <key>

# report an outcome with the 1 GNOT deposit
gnokey maketx call -pkgpath $PKG -func Report -args 1 -args yes -send 1000000ugnot "${NET[@]}" <key>

# read a question, no transaction needed
gnokey query -remote $RPC vm/qeval -data "$PKG.Info(1)"
```

Run the agent player, optionally with an LLM choosing the probabilities:

```bash
export BOT_CMD='llm -s "Reply with only a probability 1-99 that this resolves YES"'
KEY=<key> PKG=$PKG scripts/bot.sh
```

Every function, page, event and error message is documented in
**[docs/API.md](docs/API.md)**.

## Documentation

| Document | Contents |
|---|---|
| [docs/GAME.md](docs/GAME.md) | Roles, question lifecycle, scoring and levels, deposits and the jury, a worked example, parameters and limits |
| [docs/API.md](docs/API.md) | Functions, pages, query examples, events, error messages, the agent bot |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Packages, state, money flow, batched scoring, rendering, design decisions |
| [docs/DEPLOY.md](docs/DEPLOY.md) | Deploying and running a hall on mainnet (or Onyx), costs, troubleshooting |
| [docs/FAQ.md](docs/FAQ.md) | Common questions and a glossary |

## Project structure

```
.
├── gno/
│   ├── p/seerhall/score/      scoring, levels, titles and the SVG gnome (pure package)
│   ├── r/seerhall/hall/       the game realm: state, rules, deposits, jury, UI, API
│   ├── GNO_COMMIT             the gnolang/gno commit mainnet and Onyx run (v1.8.1)
│   ├── onyx-packages.txt      packages available on Onyx (imports are checked against it)
│   └── sync.sh                copies the packages into a gno checkout for testing
├── scripts/
│   ├── setup.sh               builds the toolchain at mainnet's commit into .work/
│   ├── deploy.sh              deploys both packages and waits for approval
│   ├── seed.sh                waits until the hall is live, then adds an elder and asks questions
│   ├── env.sh                 sets up a terminal: PATH, PKG, NET
│   └── bot.sh                 the agent player
├── tests/
│   ├── unit.sh                lint, unit tests, import check
│   ├── e2e.sh                 full game on a local node with mainnet's rules
│   ├── stress.sh              N forecasters on one question
│   ├── browser-check.js       checks the gnoweb pages in headless Chromium
│   ├── site-check.js          checks the website against a real node, including a wallet forecast
│   └── tty-deploy.py          runs deploy.sh in a terminal, as a person would
├── site/                      static website: live board from the mainnet RPC, forecasting with Adena
├── docs/                      documentation and screenshots
├── .github/                   CI workflow, issue and pull request templates
├── Makefile                   setup, lint, test, e2e, stress, deploy, bot
├── package.json               Playwright, for the browser checks
├── vercel.json                website hosting: serves site/ with security headers
└── LICENSE
```

## Testing

All tests run against gnolang/gno at **mainnet's exact commit** (v1.8.1).

| Command | Covers | Time |
|---|---|---|
| `make lint` | ShellCheck on every script, syntax check of the JavaScript | seconds |
| `make test` | `gno lint`, 21 unit tests, every import checked against Onyx's genesis | ~1 min |
| `make e2e` | A local node configured like mainnet, including its real code-approval oracle; a full game with 10 keys; 48 checks, including every balance to the ugnot, the gnoweb pages in a headless browser, and a forecast signed through the website | ~4 min |
| `N=300 make stress` | 300 forecasters on one question, settled and scored | several minutes |

CI runs the lint, unit and end-to-end tests (with the browser checks) on
every push to `main` and every pull request.

Results with 300 forecasters on one question:

| Step | Gas |
|---|---|
| `Forecast` | 7.6M (first) to 13.5M (300th) |
| `Report` | 7.2M |
| `Finalize` (settle, pay deposits, score 10) | 28.7M |
| `Score` (29 calls) | ≤ 53M each |

## Security

| Property | Verified by |
|---|---|
| Deposits are accepted only from a direct wallet call, for the exact amount; other functions reject coins | `TestReportUnchallenged`, `TestForecast` |
| Every deposit is paid out exactly once and payouts add up to the ugnot | `TestDisputeChallengerWins`, `TestJuryPicksThirdOutcome`, `TestDisputeNoVotesOrTieAnnuls`, e2e balance checks |
| Jurors exclude the host, both parties and every forecaster, and need a level, honor ≥ 0 and a username | `TestJuryByLevel`, `TestDisputeChallengerWins` |
| Hosts cannot forecast their own questions; forecasts lock at close | `TestForecast` |
| Rule changes never affect questions already asked | `TestAdmin`, `TestStaleQuestionIsAnnulled` |
| User text cannot inject markdown, links, HTML or gnoweb forms | `TestRenderEscapesQuestionText` |
| Scoring is proper; levels are monotonic | `TestProper`, `TestLevels` |
| Settlement cost is independent of the number of forecasters; each is scored exactly once | `TestScoringInBatches`, `tests/stress.sh` |
| Bounded work per transaction: ≤300 forecasters, ≤51 jurors, capped scans on every page | `tests/stress.sh` |

To report a vulnerability, see [SECURITY.md](SECURITY.md).

## Roadmap

Current limitations, and what would come next:

- **Curated questions.** Hosts are appointed by the admin to keep out spam
  and questions with a known answer. Next: players above a level can host
  with a deposit.
- **Open voting.** Votes are visible while voting is open. Next:
  commit-reveal voting.
- **Jury turnout.** A dispute with no votes or a tie is annulled and both
  deposits are refunded. That protects honest parties, but one person with
  two accounts could annul a question for the price of fees, so a few
  active elders are needed until enough players reach level 3.
- **More to come:** question categories with per-category ratings,
  calibration charts on player pages, and a DAO as admin.

## Contributing

Contributions are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) for how
to set up the toolchain, run the tests and open a pull request, and
[CHANGELOG.md](CHANGELOG.md) for what has changed.

## License

Seerhall is licensed under the [Apache License 2.0](LICENSE).

## Acknowledgements

Built for the **Gnome Tavern** hackathon on [gno.land](https://gno.land),
using the Gno language and gnoweb, tested on the Onyx testnet and live on
gno.land mainnet.
