# 0016. Murderer-ambiguity gate on standard and hard

**Status:** accepted; thresholds superseded in part by 0021 (reach 2 -> 3, murderer unplaced on both levels, cap on row/column cards)
**Date:** 2026-12-02

## Context
ADR 0014 made the victim's room hold exactly one guest, the murderer. The
victim's cell is visible, so a guest who is the only one able to reach that
room gives the answer away (a 17 s hard record). Rules on pinned guests
(issue 119, ADR 0015) did not close this.

## Decision
`_attempt` runs the deducer's singles-only pass (`Deducer.singlesPass()`, no
probes) on the built clues and rejects the attempt (returns null) when:
- standard or hard: fewer than 2 guests keep a candidate cell in the
  victim's room;
- hard: additionally the pass has placed the murderer.
Easy is unchanged. Standard and hard draw 200 attempts per widen window
instead of 40 because the gate rejects about 90% of attempts. The pool tag
bumps to 10 and the golden digests re-pin.

## Measured rates
Seeds 0..59, 40-attempt budget, attempts that reached the gate:
- standard: 540 of 599 rejected (90.2%).
- hard strict: 1110 of 1165 rejected (95.3%).
- hard-only clause (murderer placed by singles): 0 extra rejections on
  either difficulty, so no fallback to the standard rule is needed.
- Seeds exhausting the budget with the gate at 40 attempts: standard 1/60,
  hard 5/60; at 200 attempts: 0/60 on both.

## Alternatives considered
- Hard falls back to the standard rule - not needed: the hard-only clause
  rejects nothing extra. If the murderer is placed by singles, the room has
  one possible guest, so the standard rule already rejected it. Hard
  therefore equals standard in practice; the clause stays as a guard.
- Keep the 40-attempt budget - rejected: 1 of 60 standard and 5 of 60 hard
  seeds exhausted the whole widened budget.

## Consequences
- Every shipped standard/hard case has at least 2 guests able to reach the
  victim's room after singles.
- Generation costs about 5x more attempts on standard and hard.
- Hiding the victim's cell stays a separate rework if fast records persist.
