# Changelog

All notable changes to this project are documented here. The format
follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the
project uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Changed

- **Moved to gno.land mainnet** (`gnoland-1`, `https://rpc.gno.land:443`).
  Mainnet runs the same gno v1.8.1 as Onyx, so the packages are unchanged
  and keep the same paths under the deployer's address. The website,
  `scripts/deploy.sh`, `scripts/env.sh` and `scripts/bot.sh` now default
  to mainnet; Onyx stays available through `NETWORK=onyx` or
  `REMOTE`/`CHAINID`. Default fees are lowered to a small multiple of the
  minimum gas price, since mainnet GNOT is real (a website forecast pays
  0.06 GNOT instead of 0.3).
- `gno/ONYX_COMMIT` is renamed `gno/GNO_COMMIT`.
- While the realm waits for the network's code approval, the website says
  so ("opening soon") instead of reporting the RPC as unreachable.
- The website waits up to 15 seconds for the RPC and retries after 10
  seconds if the first load fails; a question with no forecasts no longer
  reads "crowd says YES".
- Website screenshots retaken from the mainnet board.
- The website and README give the full cost of a first forecast (the fee plus
  the chain's storage deposit), and the site's status table no longer says the
  300-player stress test runs in CI (it runs with `make stress`).

## [1.1.0] - 2026-12-07

### Added

- `scripts/seed.sh`: waits until a freshly deployed hall is live, then
  adds an elder and asks starter questions with one passphrase prompt.
- **Website** (`site/`): a static site that reads questions and stats live
  from the chain's RPC with `vm/qeval`, draws the same gnomes as the realm,
  and lets players connect the Adena wallet and forecast from the page.
  It shows the connected player's level, rating and current forecasts,
  and falls back to a link when the RPC is unreachable. Ready for Vercel
  (`vercel.json`).
- A logo (a gnome's hat over a seer's eye), a social-share card and a
  home-screen icon; the website's live *top seers* table, read from the
  realm's leaderboard page.
- `tests/site-check.js`, run by `make e2e`: checks every number, question
  and gnome on the site against a real node, and signs a forecast through
  the page.
- `make lint`: ShellCheck on every script and a syntax check of the
  JavaScript, run in CI as its own job.
- `package.json` pinning Playwright, so CI runs the browser checks.

### Changed

- CI installs Playwright and Chromium, so `make e2e` in CI now includes the
  gnoweb and website browser checks (48 end-to-end checks), and uploads the
  screenshots. CI runs on pushes to `main`, pull requests and on demand.
- The README's getting-started guide leads with the website.

### Fixed

- ShellCheck warnings in the test scripts (unquoted array element, pattern
  in a parameter expansion) and in `scripts/env.sh`.

## [1.0.0] - 2026-12-06

First release, deployed on the gno.land Onyx testnet.

### Added

- **Scoring package** (`p/seerhall/score`): Brier-score points, levels 1–10
  with titles, and a procedurally drawn SVG gnome that grows with level.
- **Game realm** (`r/seerhall/hall`):
  - questions asked by appointed hosts, with immutable resolution criteria;
  - forecasts from 1% to 99%, changeable until a question closes;
  - outcome reports and challenges backed by deposits held by the realm;
  - a jury of level-3+ players with usernames, plus elders, who never
    judge questions they took part in;
  - payouts to the winning side and the majority jurors, and honor scores;
  - automatic annulment of questions nobody reports;
  - scoring in batches of 10, so settlement doesn't depend on the number
    of forecasters;
  - a gnoweb interface with forms, a leaderboard, player pages and a rules
    page;
  - a read-only query API and events on every state change.
- **Agent bot** (`scripts/bot.sh`) that forecasts from any LLM command line
  and scores settled questions.
- **Deployment script** that waits for Onyx's code-approval oracle.
- **Tests**: 21 unit tests, a 47-check end-to-end game on a local node with
  Onyx's rules, and a 300-forecaster stress test, run in CI.
- **Documentation**: rules, API reference, architecture, deployment guide
  and FAQ.

[Unreleased]: https://github.com/drained69/Seerhall/compare/c3e531d...HEAD
[1.1.0]: https://github.com/drained69/Seerhall/compare/ae2e490...c3e531d
[1.0.0]: https://github.com/drained69/Seerhall/tree/ae2e490
