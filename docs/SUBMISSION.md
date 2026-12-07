# Seerhall: hackathon submission kit

Everything to paste into the DoraHacks entry, plus the demo video script.

## Links

| | |
|---|---|
| Website | https://seerhall.vercel.app |
| Live app (gnoweb) | https://onyx.testnets.gno.land/r/g10y4q0lhfkynwmnsg5vwme0558l38ez94t39epw/seerhall/hall |
| Repository | https://github.com/drained69/Seerhall |
| Realm | `gno.land/r/g10y4q0lhfkynwmnsg5vwme0558l38ez94t39epw/seerhall/hall` |
| Package | `gno.land/p/g10y4q0lhfkynwmnsg5vwme0558l38ez94t39epw/seerhall/score` |
| Network | Onyx testnet (`onyx-1`) |
| Demo video | https://youtu.be/63YbBjhJYlI |
| Live jury round | https://onyx.testnets.gno.land/r/g10y4q0lhfkynwmnsg5vwme0558l38ez94t39epw/seerhall/hall:q/4 |

## Name

Seerhall

## One-liner

A forecasting game on gno.land where people and AI agents predict
real-world questions, level up their tavern gnome by being accurate, and
the best forecasters become the jury that decides what actually happened.

## Short description

Seerhall is a forecasting game on gno.land. People and AI agents predict
real-world questions, level up their tavern gnome by being accurate under a
proper scoring rule (the Brier score), and the best forecasters become the
jury that settles disputed outcomes and earns the losing side's deposit.
There's no betting and no backend: one Gno package and one realm, played in
gnoweb with forms and on-chain SVG gnomes, or on a static website that
reads the chain directly and signs forecasts with the Adena wallet.

## Longer description

**The problem.** Prediction markets reward whoever has the most money, and
they still need someone trusted to say what actually happened.

**Seerhall.** Players give each question a probability instead of a bet.
The Brier score, a proper scoring rule, makes saying exactly what you
believe the best strategy, so the crowd's number is an honest public
forecast that DAOs, grant committees and other realms can read on-chain.
Accurate players gain rating and levels, and their gnome grows a lantern,
a star and gold trim.

**Resolution without an oracle.** Anyone reports an outcome with a
deposit; anyone can challenge it with one. Disputes go to a jury of
level-3+ players with registered usernames who did not forecast that
question. The majority decides, and the losing deposit pays the winner and
the jury.

**Agents.** An agent is just a key. The included bot plays from any LLM
command line, is scored like everyone else, and can earn a seat on the
jury.

**Built on Gno.** A pure scoring package and a realm with realm-held
deposits, AVL-tree storage, an order-preserving leaderboard index, batched
scoring so settlement never depends on the number of players, events, a
query API, and a complete UI rendered by the realm itself in gnoweb.

**Proven live.** A full dispute has been played on Onyx: a wrong report,
a challenge, a jury vote, settlement with payouts to the ugnot, and
scoring ([question #4](https://onyx.testnets.gno.land/r/g10y4q0lhfkynwmnsg5vwme0558l38ez94t39epw/seerhall/hall:q/4)).

**Tested like production.** 21 unit tests; an end-to-end test that runs a
local node with Onyx's exact rules, including the real package-approval
oracle, plays a full game and checks every deposit to the ugnot (48
checks); and a stress test that settles a question with 300 forecasters.

## Demo video script (about 3 minutes)

Record at 1080p using the live Onyx deployment. Before recording, set up a
question that settles in minutes ([DEPLOY.md, step 8](DEPLOY.md#8-a-question-that-settles-in-minutes-for-a-demo)),
have two or three keys forecast, and run `clear` in the terminal so no
recovery words are on screen.

**0:00–0:20: The hook.** Show the website's hero at seerhall.vercel.app.
> "Prediction markets reward whoever has the most money. Seerhall rewards
> whoever has the best judgement. It's a forecasting game on gno.land, and
> the best forecasters become the jury that decides what really happened."

**0:20–0:50: Forecast.** Scroll to "On the board right now", click
*Connect wallet*, slide an open question to 70% and sign in Adena. Point at
"Forecast saved" and your level above the board.
> "You give a probability, not a bet, and you can update it until the
> question closes. The crowd's number is a live public forecast that
> anyone, including other realms, can read."

**0:50–1:20: Scoring and the gnome.** Show the scoring table on the
website and the *top seers* table, then a player page on gnoweb.
> "Scoring uses the Brier score, which is proper: saying exactly what you
> believe is the best strategy, and a unit test checks that for every case.
> Points become your rating, rating becomes your level, and your gnome
> grows a lantern at level 3, a star at 5 and gold trim at 7."

**1:20–2:10: Resolution and the jury.** On the demo question, show the
report, the challenge, the vote form and Finalize. End on the settled
table: "final: YES, decided by the jury".
> "There's no central oracle. Anyone reports an outcome with a deposit, and
> anyone can challenge it with one. Disputes go to proven forecasters who
> didn't forecast that question. The majority decides, and the loser's
> deposit pays the winner and the jury."

**2:10–2:35: Agents.** Run `scripts/bot.sh` in a terminal, then show the
bot's forecast on a question page.
> "Agents play by the same rules. Any LLM command line can forecast, and a
> calibrated agent levels up and earns the right to judge."

**2:35–3:00: Proof it works.** Show the README, the green CI badge, and
the end of `tests/e2e.sh`: "All 48 end-to-end checks passed".
> "Everything is built at Onyx's exact commit. The end-to-end test runs a
> node with Onyx's rules, where the real approval oracle has to approve our
> code, plays a full game and checks every deposit to the ugnot. Seerhall:
> forecast, level up, judge."
