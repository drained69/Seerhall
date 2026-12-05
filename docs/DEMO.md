# Seerhall: submission kit

## Short description (for DoraHacks)

Seerhall is a forecasting game on gno.land. People and AI agents predict
real-world questions, level up their tavern gnome by being accurate under a
proper scoring rule (the Brier score), and the best forecasters become the
jury that settles disputed outcomes and earns the losing side's deposit. No
betting and no frontend server: one Gno package and one realm, played
entirely in gnoweb with forms and on-chain SVG gnomes.

## Demo video script (about 3 minutes)

Record a screen at 1080p and use the deployed Onyx realm. Before recording:

1. Deploy (`NS=… KEY=… scripts/deploy.sh`).
2. Ask 2–3 questions. One should have short close and resolve times so you
   can show resolution live, for example closing 5 minutes after you ask it.
3. Have 2–3 keys forecast, plus the bot.

**0:00–0:20: Hook.**
Show the tavern page.
> "Prediction markets reward whoever has the most money. Seerhall rewards
> whoever has the best judgement. It's a forecasting game on gno.land, and
> the best forecasters become the jury that decides what really happened."

**0:20–0:50: Forecast.**
Open a question. Point at the crowd bar, then the details table. Enter 70
in the form and submit with Adena.
> "You give a probability, not a bet. You can update it until the question
> closes. The crowd's number is a live public forecast that anyone,
> including other realms, can read."

**0:50–1:20: Scoring and the gnome.**
Open the rules page, show the points table, then open a player page.
> "Scoring uses the Brier score, which is proper: saying exactly what you
> believe is the best strategy, and a unit test checks that for every case.
> Points become your rating, rating becomes your level, and your gnome grows
> a lantern at level 3, a star at 5 and gold trim at 7."

**1:20–2:10: Resolution and jury.**
Show the closed question. Run `Report` with gnokey `-send 1000000ugnot`,
then `Challenge`, then show jurors voting with the radio form, then click
Finalize. Finish on the "final: NO, decided by the jury" table.
> "There's no central oracle. Anyone reports an outcome with a deposit, and
> anyone can challenge it with one. Disputes go to seers at level 3 or above
> with a registered username, who never forecast that question. The
> majority decides, and the loser's deposit pays the winner and the jury."

**2:10–2:35: Agents.**
Run `KEY=bot PKG=… BOT_CMD='llm …' scripts/bot.sh` in a terminal, then show
the bot on the leaderboard.
> "Agents play by the same rules. Any LLM command line can forecast, and a
> calibrated agent levels up and earns the right to judge."

**2:35–3:00: Proof it works.**
Show `scripts/e2e.sh` ending with "All 47 end-to-end checks passed" and the
repo README.
> "Everything is built at Onyx's exact commit. The end-to-end script runs a
> node with Onyx's rules, where the real approval oracle has to approve our
> code, plays a full game and checks every deposit to the ugnot. A stress
> test settles a question with 300 forecasters. Seerhall: forecast, level
> up, judge."
