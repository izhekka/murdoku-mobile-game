# 0021. Candidate gate thresholds and the positional-clue cap

**Status:** accepted
**Date:** 2026-12-03

## Context
Players cross out wrong guests and name the murderer without placing
everyone. ADR 0016 only asked for 2 guests able to reach the victim's room
after the singles pass, and left easy ungated. Row/column cards
(`InLine`, `SameRow`, `SameCol`) were uncapped; printed Murdoku books ship
0-1 per map. Furniture (ADR 0019) and the new clue kinds (ADR 0020) changed
how many guests can reach the room, so the thresholds were measured after
both landed.

## Decision
- `murdererAmbiguityOk` needs at least `minVictimRoomReach` guests with a
  candidate cell in the victim's room after the singles pass, and the
  murderer unplaced: standard 3, hard 3 (raised from 2). Easy stays
  ungated.
- At most one `InLine`/`SameRow`/`SameCol` card per case on every level:
  the add sites (`addWithClosure`, the coverage step) refuse a second one,
  and `_overPinned` rejects the attempt as a final guard.
- Budgets stay as they were (40 attempts easy, 600 gated, 4 widenings).
- `casePoolGeneratorTag` is 16; golden digests, seed tables and pins
  re-pin.
- This supersedes the thresholds of ADR 0016 (2 reachers); its gate
  mechanism and 200/600-attempt budgets stand.

## Measured (seeds 0..300 unless noted, bare `generateCase`)
| Setting | Result |
|---|---|
| hard reach 5 (issue target) | infeasible: 7 of 10 seeds exhaust the whole widened budget, ~9 s each |
| hard reach 4 | 22 of 301 seeds exhaust (7.3%), ~9 s per exhaust |
| standard reach 4 | 19 of 301 seeds exhaust (6.3%) |
| standard reach 3 | 0 failures |
| hard reach 3 | 0 failures |
| easy reach 2 or more | infeasible: 10 of 10 seeds exhaust (easy sets are singles-solvable, so the pass places every guest) |

At reach 3 on seeds 0..100 the gate rejected 464 of 565 standard attempts
that reached it (82%) and 780 of 881 hard attempts (89%). Generation time
per seed: standard ~0.2 s average, 1.1 s worst; hard ~0.17 s average, 1.2 s
worst (0..300, one core, debug-free `dart run`). Without the add-site cap,
the cap alone rejected so many finished sets that standard reach 2 failed
8 of 10 seeds; keeping the cap in the add sites removed that.

Easy claim, pinned: `candidate_gate_sweep_test.dart` asserts that on seeds
0..300 every shipped easy case has exactly 1 guest able to reach the
victim's room after the singles pass (the murderer), so reach >= 2 cannot
be met without a different easy design.

Owner decision (2026-12-03): thresholds accepted as built - easy ungated,
standard 3, hard 3 - instead of the issue's 3/4/5.

## Alternatives considered
- Hard 5 / standard 4 / easy 3 (the issue's targets) - rejected on the
  measurements above; 3 is the highest value with 0 bare failures on
  standard and hard. Recorded as the issue allows ("lower to the highest
  feasible value").
- Gate easy - rejected: no reach above 1 is reachable; easy needs only
  singles to solve, which is its definition.
- Cap only as a final reject - rejected: it starved standard (8 of 10
  seeds exhausted); refusing the card at the add sites keeps attempts alive.
- Larger attempt budget to keep reach 4 - rejected: exhausts take ~9 s
  already; a longer search only makes the hang longer.

## Consequences
- Every shipped standard/hard case has at least 3 guests able to reach the
  victim's room after singles, and at most one row/column card.
- Bare `generateCase` succeeds on standard and hard seeds 0..300;
  recovery is not needed there.
  Amended (issue #98): hard 9×9 re-pins the sweep at 0..150 — a 9×9 case
  takes ~0.8 s, so the 301-seed hard leg no longer fits the gate budget;
  the 0..300 statement is the 7×7-era record.
- Reach 4 or 5 needs a stronger generator (not a bigger budget); a future
  record can raise `minVictimRoomReach`.
- Hard now equals standard (3). ADR 0016 already flagged this weakness; the
  real fix for hard is the bigger board (#98), not a higher threshold.
