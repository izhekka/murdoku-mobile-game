# 0017. Victim-room pin analyzer in the clue pool

**Status:** accepted
**Date:** 2026-12-02

## Context
The victim's room holds exactly one guest, the murderer (ADR 0014). ADR 0015
bans some card kinds on the victim's row/column, but a row lying fully inside
the victim's room, or a cell-level card reachable only there, still names the
killer.

## Decision
`pinsToVictimRoom` (`lib/domain/generator/victim_room_pin.dart`) is kind-agnostic.
For a positive card it evaluates the clue on every grid cell with only that
guest placed, and flags it when the true cells are non-empty and all lie in the
victim's room (victim cell excluded). `_cluePool` drops flagged candidates
after `_positiveCandidates` and before the shuffle/take, so no rng call moves.
Cards needing another guest's position (guest-target SameRow, SameCol, Beside,
DirectionClue, SameRoomAs) are skipped; negated cards are out of scope. The
per-kind checks of ADR 0015 stay. The pool tag bumps to 11 and the golden
digests re-pin.

## Alternatives considered
- Final-set gate - rejected: wastes attempts and starves seeds.
- Test-only audit - rejected: does not prevent the leak.

## Consequences
- New card kinds are covered without a new rule.
- Only 3 of 26 golden digests moved; no seed starves.
