# Contributing to Seerhall

Thanks for your interest in improving Seerhall. This guide explains how to
set up the project, make a change and get it merged.

Everyone taking part is expected to follow the
[code of conduct](CODE_OF_CONDUCT.md).

## Getting set up

You need git, Go 1.21 or newer, a C compiler, `jq` and `python3`. The
end-to-end test also needs bash 4.4 or newer (on macOS:
`brew install bash`). For linting and the browser checks, install Node.js
18+ and [ShellCheck](https://www.shellcheck.net), then run
`npm ci && npx playwright install chromium`.

```bash
git clone https://github.com/drained69/Seerhall.git seerhall
cd seerhall
make setup
```

`make setup` clones gnolang/gno at the exact commit gno.land mainnet and
the Onyx testnet run (`gno/GNO_COMMIT`) and builds `gno`, `gnokey`, `gnoland`, `gnoweb` and
`gpao` into `.work/`. Nothing is installed globally.

## Where things are

| Path | What it is |
|---|---|
| `gno/p/seerhall/score/` | The pure scoring package: Brier score, levels, titles, the SVG gnome |
| `gno/r/seerhall/hall/` | The game realm. Start with the package comment in `hall.gno` |
| `scripts/` | Setup, deployment, terminal setup and the agent bot |
| `site/` | The static website (HTML, CSS and one script, no build step) |
| `tests/` | Unit, end-to-end, stress and browser tests |
| `docs/` | Rules, API, architecture and deployment guides |

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how the pieces fit
together.

## Making a change

1. Create a branch from the default branch.
2. Make your change. Keep functions small and give every function a doc
   comment, as the existing code does.
3. Add or update tests:
   - realm behaviour: `gno/r/seerhall/hall/hall_test.gno`
   - pages: `gno/r/seerhall/hall/render_test.gno`
   - scoring: `gno/p/seerhall/score/score_test.gno`
4. Run the checks:

   ```bash
   make lint    # ShellCheck and JavaScript syntax (seconds)
   make test    # gno lint, unit tests, import check (~1 min)
   make e2e     # full game on a local node with mainnet's rules (~4 min)
   ```

   All must pass. Website changes are checked by `make e2e` when Playwright
   is installed. For changes to scoring or settlement, also run
   `N=300 make stress`.
5. Update the documentation if behaviour, parameters, events or error
   messages change (`docs/GAME.md`, `docs/API.md`), and add a line to
   [CHANGELOG.md](CHANGELOG.md).
6. Open a pull request describing what changed and why.

## Rules for realm code

- **Only import packages that exist on chain.** `make test` checks every
  import against `gno/onyx-packages.txt`, and `scripts/deploy.sh` checks
  them on the target network.
- **Bound every loop.** No transaction or page may do work that grows
  without limit with the number of questions, players or forecasts.
- **Never trust user text in pages.** Pass titles and criteria through the
  sanitizer, as `render.gno` does.
- **Coins only where intended.** Functions that don't take a deposit must
  call `noCoins`; deposits go through `takeBond`.
- **Keep question rules frozen.** Anything that affects settlement must be
  copied into the question when it is asked.
- **Deployed realms can't be changed.** A change to the realm takes effect
  only in a new deployment, so keep the public API backwards compatible
  where you can.

## Reporting bugs and ideas

Open an issue using the bug report or feature request template. For
security problems, follow [SECURITY.md](SECURITY.md) instead.

## License

By contributing, you agree that your contributions are licensed under the
[Apache License 2.0](LICENSE).
