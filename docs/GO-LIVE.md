# Going live on Onyx

Run these on your own computer. You need git, Go 1.21 or newer and a C
compiler. Each step says how to check it worked.

Onyx: chain ID `onyx-1`, RPC `https://rpc.onyx.testnets.gno.land:443`, web
`https://onyx.testnets.gno.land`. If the network has moved, its gnoweb footer
links the current faucet and status pages.

## 1. Get the code and the tools

Clone the repository and check out this branch:

```bash
git clone https://github.com/drained69/gnome.git
```

```bash
cd gnome && git checkout claude/keen-ptolemy-j856sr
```

Build gno, gnokey, gnoland, gnoweb and gpao at Onyx's exact commit (about a
minute):

```bash
scripts/setup.sh
```

Use those tools in this shell:

```bash
export PATH="$PWD/.work/bin:$PATH"
```

Optionally, rerun the checks (unit tests, then the full game on a local
node with Onyx's rules, about 4 minutes):

```bash
scripts/test.sh
```

```bash
scripts/e2e.sh
```

Both must end with "passed".

## 2. Make the admin key

This key deploys the realm and becomes its admin and first host. Write the
mnemonic down and keep it private.

```bash
gnokey add seerhall-admin
```

Print its address (starts with `g1`):

```bash
gnokey list
```

## 3. Fund it

Open the Onyx faucet (the *Faucet* link at the bottom of
https://onyx.testnets.gno.land) and request GNOT for that address. You need
about 10 GNOT. Check the balance:

```bash
gnokey query -remote https://rpc.onyx.testnets.gno.land:443 bank/balances/<your g1 address>
```

## 4. Deploy

Your g1 address is the namespace (Onyx always allows it). gnokey asks for
the key password once per package. The script then waits for Onyx's
approval oracle to enable each package, usually within a minute:

```bash
NS=<your g1 address> KEY=seerhall-admin scripts/deploy.sh
```

It ends with `Seerhall is live: gno.land/r/<your g1 address>/seerhall/hall`.
If it stops at "not live after 3 minutes", run the same command again: it
skips what is already live and waits again. If a transaction is refused for
an insufficient fee, add `GAS_FEE=2000000ugnot` in front.

Open the page:

`https://onyx.testnets.gno.land/r/<your g1 address>/seerhall/hall`

## 5. Seed the tavern

The commands below use these two shell variables (they work in both bash
and zsh, the macOS default):

```bash
export PKG=gno.land/r/<your g1 address>/seerhall/hall
```

```bash
NET=(-gas-fee 1000000ugnot -gas-wanted 50000000 -broadcast -chainid onyx-1 -remote https://rpc.onyx.testnets.gno.land:443)
```

Ask a question: title, how it resolves, when forecasting closes, and from
when the outcome can be reported (dates are UTC):

```bash
gnokey maketx call -pkgpath $PKG -func Ask -args "Will Gno.land mainnet process 1M transactions in 2027?" -args "YES if the public explorer shows 1,000,000 total transactions before 2028-01-01 UTC." -args 2027-12-01 -args 2028-01-01 "${NET[@]}" seerhall-admin
```

Add two or three elders: people (or your own second and third keys) who will
check disputes until players reach level 3:

```bash
gnokey maketx call -pkgpath $PKG -func AddElder -args <elder g1 address> "${NET[@]}" seerhall-admin
```

Every call prints `OK!` when it worked. You can do the same from the realm's
*Actions* tab on the website with a wallet such as Adena.

As the admin you are a host, and hosts cannot forecast on their own
questions. Forecast from a second key, or from Adena on the question page.

## 6. Let an agent play

```bash
KEY=<a second key> PASSWORD=<its password> PKG=$PKG scripts/bot.sh
```

## 7. For the demo video: a question that resolves in minutes

Rules are copied into each question when it is asked, so you can shorten
the windows, ask a demo question, and put the rules back. Shorten the
challenge and vote windows to 2 minutes:

```bash
gnokey maketx call -pkgpath $PKG -func SetParams -args 1000000 -args 120 -args 120 -args 2592000 -args 3 -args true "${NET[@]}" seerhall-admin
```

Ask the demo question with close and resolve times a few minutes ahead, in
the form `2026-12-10T15:05:00Z`. Then restore the defaults (24 hours to
challenge, 48 hours to vote):

```bash
gnokey maketx call -pkgpath $PKG -func SetParams -args 1000000 -args 86400 -args 172800 -args 2592000 -args 3 -args true "${NET[@]}" seerhall-admin
```

## 8. Finish the submission

Put the live link in the README's "Live on Onyx" section, commit and push.
Then add the link, the repository, the demo video and the short
description (in `docs/DEMO.md`) to the DoraHacks entry.
