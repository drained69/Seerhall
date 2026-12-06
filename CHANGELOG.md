# Changelog

All notable changes to this project are documented here. The format
follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the
project uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- **Website** (`site/`): a static site that reads questions and stats live
  from the Onyx RPC with `vm/qeval`, draws the same gnomes as the realm,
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

[1.0.0]: https://github.com/drained69/Seerhall/commits/main
