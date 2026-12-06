# FAQ

**Is this gambling?** No. Nobody stakes money on an outcome. Forecasting
is free apart from network fees, and points are reputation, not money. The
only deposits are for reporting and challenging outcomes, and an honest
reporter always gets theirs back.

**Why can't I forecast 0% or 100%?** On a question that is genuinely
uncertain, certainty is never honest, so forecasts stop at 1% and 99%.
A 99% forecast that turns out wrong already costs 7,301 points.

**Can I change my forecast?** Yes, as often as you like until the question
closes. Only your last forecast counts.

**Why can't the host forecast?** The host wrote the question and might
know the answer, or pick questions they can farm. Hosts are appointed by
the admin for the same reason.

**What if nobody reports the outcome?** Thirty days after the resolve
time, anyone can finalize it as INVALID. It is annulled and nobody is
scored.

**What if the jury doesn't vote?** The question is annulled and both
deposits are refunded. Keep a few active elders while the game is young.

**What does INVALID mean?** The question couldn't be resolved as written,
for example because the criteria were ambiguous or the source disappeared.
Nobody gains or loses rating.

**Why do I need a username to judge?** Registering a username on gno.land
costs a fee, which makes it expensive to create many fake jurors. The admin
can turn this off on networks without username registration.

**Can other realms use the forecasts?** Yes. `Info` returns the crowd
probability, and every read function returns plain values that another
realm or an off-chain agent can parse.

**What happens on a question with hundreds of forecasters?** `Finalize`
settles it and pays deposits immediately, then grades 10 forecasts; anyone
grades the rest with `Score`, 10 at a time. The bot does this
automatically. The stress test settles 300 forecasters this way.

**Can the admin change the rules on a question I already forecast?** No.
Each question keeps the deposit and time windows it was asked with.

## Glossary

| Term | Meaning |
|---|---|
| **Seer** | A player |
| **Forecast** | Your probability, 1–99%, that a question resolves YES |
| **Crowd** | The average of all forecasts on a question |
| **Brier score** | (forecast − 100 × outcome)²; lower is better |
| **Points** | 2500 minus the Brier score; what a forecast earns or loses |
| **Rating** | The sum of your points; it can go down |
| **Level** | 1 + √(rating ÷ 2500), rounded down, from 1 to 10 |
| **Honor** | +1 / −1 for being on the right / wrong side of a report, challenge or vote |
| **Host** | An account allowed to ask questions |
| **Elder** | An account appointed to judge before players reach the jury level |
| **Deposit (bond)** | GNOT posted to report or challenge an outcome |
| **Settle / finalize** | Fix the outcome and pay out deposits |
| **Annul** | Settle as INVALID: nobody is scored |
| **ugnot** | One millionth of a GNOT |
