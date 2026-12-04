# 0023. On-demand daily case with a (date, case) cache

**Status:** accepted
**Date:** 2026-12-05

## Context
The daily case was a pure function of the UTC date: `dailySeedFor(date)`
derived the seed, so every player got the same case per date — no reroll,
nothing stored. Nothing in the app consumed that shared-case property
(the game is fully offline, stats are local, no sharing or leaderboard),
while its price was the year-horizon verification: every landing that
changed generation re-proved the daily corridor over a multi-year UTC-date
sweep (issues 60, 71, 93, 98 — bounded to 2019–2036 by amendment), backed
by `tool/scan_daily_corridors.dart` and its sweep tests. Record 0008
codified a side condition of that design: "daily cases stay
seed-deterministic and outside the pool".

## Decision
Reverse ONLY record 0008's daily-determinism clause; the pool decision
stands as accepted. The daily case is generated on demand: the first
daily start of a UTC day draws one random seed, generates through the
unchanged pipeline (`generateCaseWithRecovery`, so an exhaust self-heals
by retry), and stores the (date, case) pair in prefs under a
generator-tagged envelope (the 0008 invalidation protocol). Later starts
that day replay the stored pair; a new date re-keys and replaces it, so
at most the current day's pair exists; device-clock moves backward or
forward are handled by the date key alone. The seed rides on the stored
case (`CaseData.seed`). The date-derived seed, the corridor walk and the
sweep tool/tests are retired — no year-range corridor proof is needed
again. Disclosed tradeoffs (owner, issue 136): players no longer share a
daily case per date; reinstalling mid-day yields a different case than
the already-played one.

## Alternatives considered
- Keep the deterministic daily and keep re-proving the corridor — the
  verification cost recurs on every generation change while no feature
  consumes the shared-case property. Rejected (issue 136 owner decision,
  2026-12-04).
- Cache a map of date → case keeping several days — the acceptance rule
  is "at most the current day's pair remains"; extra entries are dead
  state. Rejected.
- Serve the daily from the #108 pool — pools hold unstarted cases of
  every difficulty with no date identity; daily completion/streak
  bookkeeping needs a date-keyed case and the pool must stay available
  for new cases. Rejected.

## Consequences
Daily stats stay per-device, as they already were. `resetProgress` keeps
the cached pair (anonymous content, like the pool): a post-reset daily
tap replays the same case — which the deterministic design also did. The
generator tag now guards two stores (pools + daily cache); a pipeline
bump discards both. 0008's Status line marks the clause superseded; 0022
stays reserved for issue 135's spec.
