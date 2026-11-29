# 0014. Rooms hold several guests; the victim's room keeps one

**Status:** accepted
**Date:** 2026-11-30

## Context
One guest per room made rooms a bijection: once the other rooms'
occupants were known, the victim's room's single guest — the murderer —
fell out unsolved (owner record: 24 s on hard). Room count also equalled
the guest count, forcing every room occupied.

## Decision
Rooms hold any number of guests; room count is capped by grid size
(5×5 → 4; 7×7 → 4–5, drawn per case; 9×9 → 4–6, drawn per case; empty
rooms allowed on standard and hard; easy covers all rooms). The victim's
room holds EXACTLY ONE guest — the murderer, per unchanged rule 4. Rows
and columns keep exactly one guest each. `CaseData` stores its grid size
(room count no longer implies it); the room rule derives from the stored
shape so legacy saves keep the old constraints.

## Alternatives considered
- No identity rule (the murderer fully clue-deduced) — rejected by the
  owner: the "found alone with the victim" story rule is kept, and the
  bijection shortcut died anyway.
- Difficulty-keyed room caps — rejected: caps bind to grid size so the
  parked 9×9 board inherits them unchanged.
- Migrating old saves instead of shape-splitting the rule — rejected:
  `rooms.length == gridSize` identifies legacy cases for free; no
  migration needed.

## Consequences
- The engine loses the room-quota elimination channel (structural room
  removal, room hidden singles, room starved-fill): clue-count windows
  may need retuning under the one authorized bounded pass.
- #116 rule 3 and #117's cross-guest room-claim term are invalid (their
  premise is gone) and are removed; those cards become informative.
- #117's same-guest closure terms stand; #93's killer-naming exclusions
  stand (the victim's room still holds exactly the murderer).
- Every stored generator pin regenerates; `casePoolGeneratorTag` bumps.
