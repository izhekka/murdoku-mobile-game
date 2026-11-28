# 0011. No card entailed by the guest's own cards

**Status:** accepted
**Date:** 2026-11-29

## Context
ADR 0010 stopped cards that restate the base rules. Play-testing found
the next level up: a guest held "in the Den" together with "same room as
the Table", "not in the Pantry" and "not in the same room as the Lamp" —
each derivable from his room card plus the visible map. The same class
shipped in up to 87% of cases (measured on 8d5d0ba), plus a second shape:
"stays near the X" alongside "the only guest near the X" for the same
guest and kind. The minimizer and prune are self-cleaning for these (an
entailed card never changes the deducer's candidate sets, so it
cannot be the tipping clue and prune drops it); the fill and negated
top-up steps added them blindly.

## Decision
A clue card may never restate what the guest's own cards already force.
When a candidate is entailed by the current pick, the stronger card
stays: a guest holding his own-room card ships no other room-level card
(no negated InRoom, no BesideObject of either polarity); a (guest, kind)
pair ships at most one of NearObject / SoleNearObject (the sole wins).
The fill and top-up selection steps enforce the rules at add time.
Near/on/sole, row, column, victim-row and direction cards are unaffected
— none is entailed by the room card.

## Alternatives considered
- A second prune pass after the top-up — rejected: the count would fall
  below minClues and fail the window check, cratering generation
  acceptance for no player benefit.
- Emit-side filtering in the pool builders — rejected: redundancy
  depends on what gets picked, unknown at pool-build time.
- Swapping near out when a sole is added — rejected: extra complexity
  for a rare pair; the symmetric skip loses nothing the player can see.

## Consequences
- Cases ship slightly fewer cards (6.5–14% were redundant).
- Fill and top-up candidates are the only affected selection steps;
  chain solvability, uniqueness, coverage, the direction cap and the
  #113 defect counters are untouched (skips only remove entailed
  additions, which never changed the candidate sets).
- Future clue kinds must state their per-guest entailments so the skip
  rules can extend.
