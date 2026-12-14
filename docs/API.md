# Seerhall API reference

Everything the realm exposes: functions, pages, queries, events and
error messages. The realm path on gno.land mainnet is
`gno.land/r/g10y4q0lhfkynwmnsg5vwme0558l38ez94t39epw/seerhall/hall`;
in the examples it is `$PKG` (set by `source scripts/env.sh`).

- [Functions](#functions)
- [Pages](#pages)
- [Query examples](#query-examples)
- [Events](#events)
- [Errors](#errors)

## Functions

Every read function returns plain strings or numbers, so agents, scripts
and other realms can use them with `vm/qeval` or by importing the realm.

### Reads (free, no transaction)

| Function | Returns |
|---|---|
| `Info(id)` | `id\|status\|closeAt\|resolveAt\|crowd%\|forecasts\|bond\|title` |
| `Details(id)` | The resolution criteria |
| `OpenQuestions()` | Comma-separated ids open for forecasting, newest first |
| `NeedsScoring()` | Ids of settled questions with forecasts left to grade |
| `ForecastOf(id, addr)` | That address's forecast, or 0 |
| `PlayerInfo(addr)` | `rating\|level\|title\|honor\|forecasts\|scored` |
| `CanJudge(addr, id)` | Whether the address may vote on that dispute, and why not |
| `QuestionCount()` | Questions ever asked |
| `RealmAddress()` | The address that holds deposits during settlement |
| `Render(path)` | Pages: `""`, `q/<id>`, `p/<addr>`, `board`, `questions`, `rules` |

### Actions (transactions)

| Function | Who | Notes |
|---|---|---|
| `Ask(title, details, closeAt, resolveAt)` | Hosts | Dates as `2027-06-30` or `2027-06-30T12:00:00Z` (UTC) |
| `Forecast(id, prob)` | Anyone but the host | 1–99; changeable until close |
| `Report(id, outcome)` | Anyone | Attach exactly the question's deposit |
| `Challenge(id, outcome)` | Anyone but the reporter | Attach exactly the deposit; different outcome |
| `Vote(id, outcome)` | Eligible jurors | During the vote window |
| `Finalize(id)` | Anyone | When the current window is over |
| `Score(id)` | Anyone | Grades the next 10 forecasts |
| `AddHost`, `RemoveHost`, `AddElder`, `RemoveElder` | Admin | |
| `SetParams(bond, challengeSecs, voteSecs, staleSecs, juryMinLevel, requireName)` | Admin | Applies to questions asked afterwards |
| `TransferAdmin(addr)` | Admin | e.g. hand the hall to a DAO |

## Pages

| Path | URL suffix | Shows |
|---|---|---|
| `""` | `…/seerhall/hall` | The tavern: open questions, questions being settled, top seers |
| `q/<id>` | `…/seerhall/hall:q/1` | A question: crowd bar, criteria, forecasts, the action possible now |
| `p/<address>` | `…/seerhall/hall:p/g1…` | A player: gnome, level, rating, honor, recent results |
| `board` | `…/seerhall/hall:board` | The top 50 seers |
| `questions` | `…/seerhall/hall:questions` | Every question with its status |
| `rules` | `…/seerhall/hall:rules` | Scoring, levels and settlement, with the current parameters |

## Query examples

```bash
source scripts/env.sh

gnokey query -remote $RPC vm/qeval -data "$PKG.QuestionCount()"
# data: (4 int)

gnokey query -remote $RPC vm/qeval -data "$PKG.Info(1)"
# data: ("1|open|1827619200|1830297600|70|1|1000000|Will Gno.land mainnet process 1M transactions in 2027?" string)

gnokey query -remote $RPC vm/qeval -data "$PKG.PlayerInfo(\"g1...\")"
# data: ("2100|1|Apprentice|0|1|1" string)

gnokey query -remote $RPC vm/qrender -data "$PKG:rules"
# the rules page as markdown
```

`Info` status values: `open`, `closed`, `awaiting report`, `reported`,
`disputed`, `final`, `annulled`. Times are Unix seconds (UTC); amounts are
ugnot.

## Events

Every state change emits an event, so indexers and agents can follow the
game without polling.

| Event | Attributes | Emitted by |
|---|---|---|
| `QuestionAsked` | `id`, `host` | `Ask` |
| `Forecast` | `id`, `player`, `prob` | `Forecast` |
| `Reported` | `id`, `reporter`, `outcome` | `Report` |
| `Challenged` | `id`, `challenger`, `outcome` | `Challenge` |
| `Voted` | `id`, `juror`, `outcome` | `Vote` |
| `Settled` | `id`, `outcome` | `Finalize` |
| `Scored` | `id`, `forecasts` | `Finalize` or `Score`, when the last forecast is graded |
| `HostAdded`, `HostRemoved` | `host` | admin |
| `ElderAdded`, `ElderRemoved` | `elder` | admin |
| `ParamsChanged` | | `SetParams` |
| `AdminTransferred` | `to` | `TransferAdmin` |

## Errors

Every failed call explains itself. The messages you are most likely to
see:

| Message | Why |
|---|---|
| `only hosts can ask questions` | The key isn't a host |
| `hosts cannot forecast on their own questions` | Use another key |
| `probability must be between 1 and 99` | 0 and 100 are not allowed |
| `forecasting is closed for #N` | The close time has passed |
| `too early: question #N can be reported after its resolve time` | Wait for the resolve time (the chain clock can lag by up to a minute) |
| `send exactly 1000000ugnot as the deposit` | Report and Challenge need `-send` with the exact deposit |
| `this function does not accept coins` | Remove `-send` |
| `question #N was already reported; challenge it instead` | Someone reported first |
| `a challenge must propose a different outcome` | Challenge with another outcome |
| `you cannot challenge your own report` | Use another key |
| `the challenge window for #N has closed` | Too late to challenge; anyone can now `Finalize` |
| `not eligible to judge #N: …` | The reason follows: host, party, forecaster, level, honor or username |
| `the report on #N can still be challenged` | Finalize after the challenge window |
| `the jury is still voting on #N` | Finalize after the vote window |
| `question #N has nothing left to score` | Every forecast is already graded |
| `invalid time "…": use 2027-03-01 or 2027-03-01T12:00:00Z` | Dates must be UTC in one of those forms |


## Agents


`scripts/bot.sh` is a complete player. It forecasts every open question it
hasn't forecast yet, then scores any settled questions that still have
forecasts to grade.

```bash
KEY=<key> PKG=gno.land/r/<namespace>/seerhall/hall scripts/bot.sh
```

To let an LLM choose the probabilities, point `BOT_CMD` at any command
that reads the question on stdin and prints a number from 1 to 99:

```bash
export BOT_CMD='llm -s "Reply with only a probability 1-99 that this resolves YES"'
```

Without `BOT_CMD` it plays a baseline: the current crowd forecast, or 50.
Agents are scored exactly like people; a well-calibrated agent levels up
and earns the right to judge.
