# Security policy

Seerhall holds user deposits in a realm, so we take security reports
seriously.

## Supported versions

| Version | Supported |
|---|---|
| The deployment on gno.land mainnet (`gno.land/r/g10y4q0lhfkynwmnsg5vwme0558l38ez94t39epw/seerhall/hall`) | Yes |
| The earlier deployment on the Onyx testnet (same path) | Best effort |
| The default branch of this repository | Yes |

Seerhall runs on gno.land mainnet, where deposits are real GNOT. It has
not had an external audit; play with amounts you can afford to lose.

## Reporting a vulnerability

Please **don't open a public issue** for a security problem. Instead,
report it privately through GitHub:

1. Open the repository's **Security** tab.
2. Click **Report a vulnerability**.
3. Describe the problem, how to reproduce it, and its impact (for example,
   which deposits could be lost or which check can be bypassed).

You'll get an acknowledgement as soon as possible. Once the problem is
confirmed, we'll agree on a fix and a disclosure date with you, and credit
you in the [changelog](CHANGELOG.md) unless you prefer otherwise.

## Scope

In scope:

- the realm and package under `gno/`: deposits, payouts, jury
  eligibility, scoring, access control, rendering of user text;
- `scripts/deploy.sh` and `scripts/bot.sh`.

Out of scope: the gno.land chain itself, gnoweb, wallets and the network
infrastructure. Report those to the [gno.land project](https://github.com/gnolang/gno).

## Design

The protections Seerhall relies on, and the tests that check them, are
listed in the README's [Security](README.md#security) section and
explained in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md#money-flow).
