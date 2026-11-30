# 0013. Possible-room closure replaces shape-chasing

**Status:** accepted
**Date:** 2026-11-30

## Context
ADR 0012 drew the line at one-step derivations ("multi-step rejected").
Issue #115's duplicated furniture made the deferred shapes ship anyway:
with 2–4 instances of a kind concentrated in one room, a single item
card pins the guest's possible room and every other room-level card on
his list (positive or negated InRoom, BesideObject of either polarity)
becomes a restatement. Measured on b89b429: 36–75% of cases ship at
least one forced room-level card, up to 84 forced positive item-room
cards per 100 hard cases.

## Decision
The generator selects room-level cards through a per-guest
possible-room closure: the set of rooms the guest's picked cards and
the map's item placement still allow. A room-level candidate that the
possible set already settles is skipped
at every add site; an arriving item-anchored card that settles a picked
room-level card displaces it (count-window-neutral swap — the net card
count may only decrease, and each site's window and cap checks still
apply to the mutated list; the final chain-verification gate re-checks
the shipped set). Item cards win
over the room cards they force, per the owner's standing ruling. Cell-
level cards (On/Near/Sole) are never settled by room-level facts and
keep shipping; #114's sole-over-near rule stays.

## Alternatives considered
- More pairwise rules per observed shape — rejected: the family keeps
  growing with every furniture change; the closure is the same cost
  and is closed-form.
- A prune pass after the additions — rejected: below minClues the
  window check fails the attempt.
- Keeping the room card when the item card forces it (room card is the
  most readable) — rejected: the owner's standing ruling is the item
  clue wins, and dropping the FORCED card loses nothing (the item card
  carries strictly more information: room membership plus, for
  On/Near/Sole, the cell).

## Consequences
- All four forced shapes ship 0; information-dense sets stay within the
  clue windows without restatements.
- Future room-level clue kinds must participate in the closure (state
  which rooms they allow or exclude).
