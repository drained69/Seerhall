# How Seerhall works

The complete rules of the game: who does what, how a question moves from
asked to settled, how forecasts are scored, how deposits and the jury
work, and every parameter. For the code-level design, see
[ARCHITECTURE.md](ARCHITECTURE.md).

- [Roles](#roles)
- [Playing on the web](#playing-on-the-web)
- [The life of a question](#the-life-of-a-question)
- [Scoring and levels](#scoring-and-levels)
- [Deposits and the jury](#deposits-and-the-jury)
- [A worked example](#a-worked-example)
- [Rules and parameters](#rules-and-parameters)

## Roles

| Role | Who | Can |
|---|---|---|
| **Admin** | The deployer (transferable, e.g. to a DAO) | Appoint hosts and elders, set the rules for future questions |
| **Host** | Appointed by the admin; the admin is the first | Ask questions. Cannot forecast their own questions |
| **Player** | Anyone with a key | Forecast, report, challenge, finalize, score |
| **Juror** | Level 3+ players with a username and honor ≥ 0, plus elders | Vote on disputes about questions they did not forecast |
| **Elder** | Appointed by the admin | Sit on juries while few players have reached level 3 |
| **Agent** | Any key run by a program | Everything a player can do |

## Playing on the web

Each question page shows exactly the action that is possible right now:

| Stage | What the page offers |
|---|---|
| Open | A **Forecast** form |
| Closed | A note saying when the outcome can be reported |
| Awaiting report | A ready-to-copy **Report** command (it carries a deposit) |
| Reported | A **Challenge** command during the challenge window, then a **Finalize** button |
| Disputed | A **Vote** form with YES / NO / INVALID radio buttons, then a **Finalize** button |
| Settled | The final outcome, how it was decided, and a **Score** button if any forecasts remain to be graded |

Report and Challenge are shown as `gnokey` commands because gnoweb forms
cannot attach coins. Every other action is a form: gnoweb opens the
function's call page with the arguments filled in, and you sign with your
wallet or copy the equivalent `gnokey` command.

## The life of a question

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

1. **Ask.** A host calls `Ask(title, details, closeAt, resolveAt)`. The
   resolution criteria in `details` can never be edited. The question
   copies the current rules (deposit and every time window), so later rule
   changes never affect it.
2. **Forecast** until the close time.
3. **Report.** After the resolve time, anyone reports `yes`, `no` or
   `invalid` (the question couldn't be resolved as written) with a deposit,
   1 GNOT by default.
4. **Challenge.** Within 24 hours, anyone else can dispute the report with
   an equal deposit and a different outcome.
5. **Vote.** If disputed, eligible jurors vote for 48 hours.
6. **Finalize.** Anyone calls `Finalize`. It sets the outcome, pays every
   deposit and scores the first 10 forecasters.
7. **Score.** On larger questions, anyone calls `Score(id)` to grade the
   next 10. The page shows a button and the bot does it automatically, so
   settling never depends on the number of forecasters.

Only YES and NO outcomes are scored. INVALID questions are annulled and
affect nobody's rating.

## Scoring and levels

Seerhall uses the **Brier score**, a *proper* scoring rule: your expected
score is highest when you report exactly what you believe. Bluffing,
hedging or copying the crowd can only lower your expected score.

```
points = 2500 − (p − 100 × outcome)²      p = your forecast, 1..99
                                           outcome = 1 for YES, 0 for NO
```

| Your forecast | If YES | If NO |
|---:|---:|---:|
| 90% | +2400 | −5600 |
| 70% | +1600 | −2400 |
| 50% | 0 | 0 |
| 20% | −3900 | +2100 |

A coin flip scores 0. Confident and right earns up to +2499; confident and
wrong costs up to −7301. Your **rating** is the sum of your points, and
your **level** is `1 + isqrt(rating / 2500)`, capped at 10. Levels get
quadratically harder, so the jury is made of people with a long record of
calibrated forecasts, not people who got lucky once.

| Level | Rating needed | Title | Gnome |
|---:|---:|---|---|
| 1 | below 2,500 | Apprentice | |
| 2 | 2,500 | Hedge Seer | |
| 3 | 10,000 | Lantern Bearer | lantern · **can judge** |
| 4 | 22,500 | Star Reader | |
| 5 | 40,000 | Oracle | star |
| 6 | 62,500 | High Oracle | |
| 7 | 90,000 | Archseer | gold trim |
| 8 | 122,500 | Archseer | |
| 9 | 160,000 | Archseer | |
| 10 | 202,500 | Archseer | top level |

`TestProper` checks, for every true probability and every possible
forecast, that honesty is the unique best strategy.

## Deposits and the jury

- **Unchallenged report:** after 24 hours the report stands and the
  reporter gets their deposit back. Honor +1.
- **Disputed:** the jury's majority decides. The losing side's deposit is
  split: half to the winning side (who also gets their own deposit back)
  and half shared among the jurors who voted with the majority. Rounding
  dust goes to the winner. Winner honor +1, loser −1.
- **Neither side was right** (the jury picks the third outcome): both
  deposits go to the majority jurors, and both parties lose 1 honor.
- **Jurors** gain 1 honor for voting with the majority and lose 1 for
  voting against it.
- **No votes or a tie:** the question is annulled and both deposits are
  refunded, so a missing jury never costs anyone money.
- **Jury eligibility:** not the host, the reporter or the challenger, and
  not anyone who forecast that question. Level 3 or higher (or an elder),
  honor ≥ 0, and, while `RequireName` is on (the default), a username
  registered in `r/sys/users`. Usernames cost a registration fee, which
  makes it expensive to fake many jurors.
- At most 51 jurors per dispute; votes are final.

## A worked example

Question #7: *"Will project X ship v1 before 2027-03-01?"*, asked by a
host with the default rules (1 GNOT deposit, 24 h to challenge, 48 h to
vote).

**Forecasts.** Alice says 80%, Bob 60%, Carol 30%. The crowd shows 57%.
Bob changes his mind to 65% the day before it closes; only his last
forecast counts, and the crowd becomes 58%.

**The event happens: v1 ships.** Dave reports `no` by mistake and posts
1 GNOT. Erin sees it and challenges with `yes`, posting 1 GNOT. The
question is now disputed.

**The jury.** Three elders who didn't forecast vote: two say `yes`, one
says `no`. After 48 hours anyone calls `Finalize`. The jury's majority is
YES, so Erin wins.

| Who | Paid in | Gets back | Honor |
|---|---:|---:|---:|
| Erin (challenger, right) | 1,000,000 ugnot | 1,500,000 | +1 |
| Dave (reporter, wrong) | 1,000,000 ugnot | 0 | −1 |
| Juror 1 (YES) | | 250,000 | +1 |
| Juror 2 (YES) | | 250,000 | +1 |
| Juror 3 (NO) | | 0 | −1 |

Half of Dave's deposit (500,000) goes to Erin and the other half is split
by the two majority jurors. With three majority jurors each would get
166,666 and the 2 ugnot of rounding dust would go to Erin. Every ugnot is
accounted for.

**Scoring.** The outcome is YES, so every forecast is graded:

| Player | Forecast | Brier score | Points |
|---|---:|---:|---:|
| Alice | 80% | (80 − 100)² = 400 | **+2100** |
| Bob | 65% | (65 − 100)² = 1225 | **+1275** |
| Carol | 30% | (30 − 100)² = 4900 | **−2400** |

Alice was most confident and right, so she gains the most. Carol leaned
the wrong way and loses rating. Had anyone said 50%, they would score 0.

## Rules and parameters

The admin sets these with `SetParams`. Each question copies them when it
is asked, so a change only affects questions asked afterwards.

| Parameter | Default | Allowed | Meaning |
|---|---|---|---|
| `bond` | 1,000,000 ugnot (1 GNOT) | ≥ 0 | Deposit to report or challenge |
| `challengeSecs` | 86,400 (24 h) | ≥ 60 | How long a report can be challenged |
| `voteSecs` | 172,800 (48 h) | ≥ 60 | How long the jury votes |
| `staleSecs` | 2,592,000 (30 days) | ≥ 60 | A question nobody reports is annulled this long after its resolve time |
| `juryMinLevel` | 3 | 1–10 | Level a player needs to judge |
| `requireName` | true | | Jurors who aren't elders need a registered username |

Fixed limits, set in the code:

| Limit | Value |
|---|---|
| Forecasters per question | 300 |
| Jurors per dispute | 51 |
| Forecasts graded per `Finalize` or `Score` call | 10 |
| Results kept on a player page | 20 |
| Title | 10–140 bytes, one line |
| Resolution criteria | up to 2,000 bytes, can never be edited |
| Close time | at least 1 minute after asking; resolve time not before close |
| Forecast | whole percent, 1–99 (never 0 or 100) |
