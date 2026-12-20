# Deploying Seerhall

A step-by-step guide to running your own hall on gno.land mainnet. Run the
commands on your own computer, in bash or zsh (the macOS default). Each
step says how to check that it worked.

| | Mainnet (default) | Onyx testnet |
|---|---|---|
| Chain ID | `gnoland-1` | `onyx-1` |
| RPC | `https://rpc.gno.land:443` | `https://rpc.onyx.testnets.gno.land:443` |
| Web | `https://gno.land` | `https://onyx.testnets.gno.land` |
| GNOT | real; there is no faucet | free from [faucet.gno.land](https://faucet.gno.land) |

Both networks run gnolang/gno v1.8.1 (commit `296f29ac3`) and both park new
code until the gpao approval oracle enables it, so the same code and
scripts work on either. Everything below targets mainnet. To practise on
Onyx first, put `REMOTE=https://rpc.onyx.testnets.gno.land:443
CHAINID=onyx-1` in front of `scripts/deploy.sh` and `NETWORK=onyx` in front
of `source scripts/env.sh`.

You need git, Go 1.21 or newer and a C compiler (on macOS:
`xcode-select --install`).

## 1. Get the code and build the tools

```bash
git clone https://github.com/drained69/Seerhall.git seerhall
```

```bash
cd seerhall
```

Build gno, gnokey, gnoland, gnoweb and gpao at mainnet's exact commit (a
minute or two):

```bash
scripts/setup.sh
```

It ends with `== ready`. Put the tools on your PATH for this terminal:

```bash
export PATH="$PWD/.work/bin:$PATH"
```

Optionally, run the tests. Both must end with "passed".

```bash
tests/unit.sh
```

```bash
tests/e2e.sh
```

## 2. Create the admin key

This key deploys the realm and becomes its admin and first host.

```bash
gnokey add seerhall-admin
```

gnokey asks for a passphrase, then prints 24 recovery words. **Write them
on paper and never paste them anywhere or show them on screen.** Run
`clear` afterwards if you will share your screen.

Print the key's address (it starts with `g1`):

```bash
gnokey list
```

## 3. Fund it

Send GNOT on mainnet to that address (there is no faucet). You need about
10 GNOT to deploy and more to seed questions (each question costs about
0.5 GNOT in storage plus a small fee). Check the balance:

```bash
gnokey query -remote https://rpc.gno.land:443 bank/balances/<your g1 address>
```

## 4. Deploy

Your g1 address is your namespace; the chain always accepts it (username
namespaces are not open on mainnet yet). gnokey asks for the key's
passphrase once per package. The script then waits for the network's
approval oracle to enable each package, usually within a minute.

```bash
NS=<your g1 address> KEY=seerhall-admin scripts/deploy.sh
```

It ends with `Seerhall is live: gno.land/r/<your g1 address>/seerhall/hall`.

- If it stops at "not live after 3 minutes", run the same command again.
  It skips what is already live.
- If a transaction is refused for an insufficient fee, put
  `GAS_FEE=1000000ugnot` in front.
- "invalid account password" means the passphrase was mistyped. Run it
  again; nothing was sent.

Open your hall:
`https://gno.land/r/<your g1 address>/seerhall/hall`

## 5. Set up each terminal

Every new terminal needs the tools and two shortcuts. From the repository
root:

```bash
NS=<your g1 address> source scripts/env.sh
```

This sets `PKG` (your realm path) and `NET` (the mainnet flags). Use `NET`
as `"${NET[@]}"`, exactly as in the commands below; that form works in
both bash and zsh.

Every transaction asks for the key's passphrase and prints `OK!` when it
worked. `HEIGHT: 0` with an error means it failed in simulation and was
not sent, so it cost nothing.

## 6. Seed the tavern

**The quick way.** `scripts/seed.sh` waits until the realm is live, asks
for your passphrase once, then adds an elder and asks three starter
questions about gno.land (edit them in the script first if you like):

```bash
KEY=seerhall-admin ELDER=<elder address> NS=<your g1 address> scripts/seed.sh
```

Or do it by hand:

**Ask questions.** Arguments: title, resolution criteria, when
forecasting closes, and from when the outcome can be reported (UTC dates or
times):

```bash
gnokey maketx call -pkgpath $PKG -func Ask -args "Will Gno.land mainnet process 1M transactions in 2027?" -args "YES if the public explorer shows 1,000,000 total transactions before 2028-01-01 UTC." -args 2027-12-01 -args 2028-01-01 "${NET[@]}" seerhall-admin
```

**Make a player key.** Hosts can't forecast on their own questions, so
use a second key to play:

```bash
gnokey add seerhall-player
```

Send it 5 GNOT:

```bash
gnokey maketx send -send 5000000ugnot -to <player address> "${NET[@]}" seerhall-admin
```

Forecast 70% on question 1:

```bash
gnokey maketx call -pkgpath $PKG -func Forecast -args 1 -args 70 "${NET[@]}" seerhall-player
```

**Add elders,** who judge disputes until players reach level 3. Use people
you trust, or another key of your own:

```bash
gnokey add seerhall-elder
```

```bash
gnokey maketx send -send 3000000ugnot -to <elder address> "${NET[@]}" seerhall-admin
```

```bash
gnokey maketx call -pkgpath $PKG -func AddElder -args <elder address> "${NET[@]}" seerhall-admin
```

You can also call any function from the realm's page in a wallet such as
Adena.

## 7. Let an agent play

```bash
KEY=seerhall-player PKG=$PKG scripts/bot.sh
```

Add `BOT_CMD='<your LLM command>'` to have a model choose probabilities
(see [API.md](API.md#agents)).

## 8. A question that settles in minutes (for a demo)

Each question copies the rules when it is asked, so you can shorten the
windows, ask one question, and restore the defaults. Nothing else changes.

**Shorten** the challenge and vote windows to 5 minutes (enough time to
type a passphrase and refresh the page; 2 minutes is too tight on camera):

```bash
gnokey maketx call -pkgpath $PKG -func SetParams -args 1000000 -args 300 -args 300 -args 2592000 -args 3 -args true "${NET[@]}" seerhall-admin
```

**Ask** a question that closes in 5 minutes and resolves in 6. The `date`
form below is for macOS; on Linux use `date -u -d '+5 min' +%Y-%m-%dT%H:%M:%SZ`.

```bash
CLOSE=$(date -u -v+5M +%Y-%m-%dT%H:%M:%SZ); RESOLVE=$(date -u -v+6M +%Y-%m-%dT%H:%M:%SZ); echo $CLOSE $RESOLVE
```

```bash
gnokey maketx call -pkgpath $PKG -func Ask -args "Demo: is gno.land mainnet past block 2,500,000?" -args "YES if the gnoland-1 block height is above 2,500,000 when this question resolves." -args $CLOSE -args $RESOLVE "${NET[@]}" seerhall-admin
```

Note the id it prints, for example `(3 int)`. **Restore** the defaults
(24 hours to challenge, 48 hours to vote):

```bash
gnokey maketx call -pkgpath $PKG -func SetParams -args 1000000 -args 86400 -args 172800 -args 2592000 -args 3 -args true "${NET[@]}" seerhall-admin
```

**Play it out**, replacing `3` with your question's id and refreshing its
page (`…/seerhall/hall:q/3`) after each step:

1. Before it closes, the player forecasts:
   ```bash
   gnokey maketx call -pkgpath $PKG -func Forecast -args 3 -args 85 "${NET[@]}" seerhall-player
   ```
2. A minute after the resolve time, the admin reports (here deliberately
   wrong):
   ```bash
   gnokey maketx call -pkgpath $PKG -func Report -args 3 -args no -send 1000000ugnot "${NET[@]}" seerhall-admin
   ```
3. Within 5 minutes, the player challenges:
   ```bash
   gnokey maketx call -pkgpath $PKG -func Challenge -args 3 -args yes -send 1000000ugnot "${NET[@]}" seerhall-player
   ```
4. Within 5 minutes of the challenge, the elder votes (or uses the vote
   form on the page):
   ```bash
   gnokey maketx call -pkgpath $PKG -func Vote -args 3 -args yes "${NET[@]}" seerhall-elder
   ```
5. Once 5 minutes have passed since the challenge, anyone finalizes:
   ```bash
   gnokey maketx call -pkgpath $PKG -func Finalize -args 3 "${NET[@]}" seerhall-player
   ```

The page then shows **final: YES, decided by the jury**, and the player
page shows the new points.

If a step reports "too early", "can still be challenged" or "the jury is
still voting", the chain's clock hasn't reached that point yet (it can lag
your computer by up to a minute). Wait and run the same command again.

## 9. Hand over (optional)

To hand the hall to a DAO or another key:

```bash
gnokey maketx call -pkgpath $PKG -func TransferAdmin -args <new admin address> "${NET[@]}" seerhall-admin
```

## 10. Host the website

`site/` is a static website (HTML, CSS and one script, no build step). It
reads the realm straight from the mainnet RPC and lets players forecast with
the Adena wallet. To host it on [Vercel](https://vercel.com):

1. **Add New → Project**, and import this repository from GitHub.
2. **Deploy.** Leave every setting as it is: `vercel.json` at the
   repository root tells Vercel there is nothing to build and to serve
   `site/`, with security and cache headers. Vercel gives you a
   `*.vercel.app` address, and every push to `main` redeploys it.
3. Optional: **Settings → Domains** to add your own domain.

From the command line instead: `npx vercel` from the repository root (and
`--prod` for production).

The site uses the live deployment by default. For your own hall, change
`PKG` at the top of `site/app.js` (and the realm links in
`site/index.html`). To try it locally against a node, serve the folder and
open `http://localhost:<port>/?rpc=http://127.0.0.1:26657&pkg=<realm>&chain=dev`;
these overrides only work on localhost.

## Costs

Measured on the Onyx deployment; mainnet runs the same code at the same
gas and storage prices (1 ugnot per 1000 gas, 100 ugnot per byte):

| Action | Gas used | Storage deposit | Notes |
|---|---:|---:|---|
| Deploy `score` | 9.0M | | one-off |
| Deploy `hall` | 54.5M | | one-off |
| `Ask` | 9.2–9.5M | 0.40–0.50 GNOT | grows with the length of the text |
| `Forecast` (first on a question) | 7.8M | 0.1–0.45 GNOT | updating a forecast stores almost nothing new |
| `Report` / `Challenge` | 5–8M | < 0.01 GNOT | plus the 1 GNOT deposit, returned if you were right |
| `Finalize` (dispute, 1 forecaster) | 11.3M | 0.86 GNOT | pays out deposits and scores the first 10 forecasts |

On top of this, every transaction pays the fee set with `-gas-fee`. The
commands in this guide (through `NET`) pay 0.1 GNOT for 50M gas, twice the
current minimum, so they keep working if the gas price rises. Check the
current price with `gnokey query -remote https://rpc.gno.land:443 auth/gasprice`.

## Troubleshooting

| Message | Meaning | Fix |
|---|---|---|
| `command not found: gnokey` | New terminal | `source scripts/env.sh` |
| `flag provided but not defined: -gas-fee …` | `$NET` used as a string in zsh | Use `"${NET[@]}"` after `source scripts/env.sh` |
| `invalid account password` | Mistyped passphrase | Run it again |
| `no such host` | Network or DNS hiccup | Check your connection or VPN and retry |
| `insufficient fee` | Gas price went up | Use a higher `-gas-fee`, e.g. `-gas-fee 500000ugnot` |
| `too early …` / `still voting` | The window hasn't ended on chain | Wait a minute and retry |
| `only hosts can ask questions` | Wrong key | Ask with the admin or a host key |
| `hosts cannot forecast …` | The host tried to forecast | Forecast from another key |
