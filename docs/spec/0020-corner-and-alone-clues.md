# 0020. Corner and alone-in-room clues, harder hard mix

**Status:** accepted
**Date:** 2026-12-03

## Context
Cases leaned on room and row/column cards, so players crossed out rooms
instead of deducing. Other Murdoku generators also ship "in a corner of the
room" and "alone in the room" cards and weight hard toward negated and
guest-with-guest cards.

## Decision
- `InCorner` (guest stands on a room corner) and `AloneInRoom` (no other
  guest in his room), each with a negated form. Corner = a room cell where a
  vertical and a horizontal room-boundary side meet; a side is a boundary on
  the grid edge or next to another room (`isRoomCorner`). The victim is not a
  guest, so it never counts for "alone".
- Both live in the `Clue` hierarchy and JSON registry (`inCorner`,
  `aloneInRoom`; old saves load unchanged), `clue_eval`, the deducer (corner
  is a unary mask; alone is arc-consistent over the other guests) and the
  solver. `AloneInRoom` names no other guest, so like `SoleNearObject` the
  solver evaluates it only on a complete placement.
- Generator: positive corner cards for guests on a corner; positive alone
  cards for a guest alone outside the victim's room (the victim's room holds
  one guest by rule, so the card would restate it); negated forms for the
  rest. Card names, en and ru, go through the arb files.
- Map-visible entailments (ADR 0012 rule): `entailedByRoomShape` skips a card
  when every room the guest can still be in (ADR 0013 closure) settles it:
  negated corner with no free corner, positive corner with only corner cells
  free, positive alone with at most one free cell.
- Hard mix: the `inRoom` candidates go to the back of the pool, so the
  minimize walk prefers other kinds, and `maxNegatedClues` for hard rises
  3 -> 5. Easy keeps 0 negations and its order.
- `casePoolGeneratorTag` is 15; golden digests, seed tables and pinned seeds
  re-pin.

## Alternatives considered
- Weighted sampling of kinds - rejected: the walk is a deterministic greedy
  pass; reordering the pool is the smallest lever.
- Corner and alone on every level as separate quotas - rejected: the kinds
  join the shared pool, the existing window and chain gate bound them.

## Consequences
Measured on seeds 0..100 per level (bare `generateCase`, 0 failures):

| Hard clue mix | before | after |
|---|---|---|
| plain in-room | 160 / 1232 (13.0%) | 94 / 1395 (6.7%) |
| negated | 231 (18.8%) | 389 (27.9%) |
| same-room-as | 138 | 272 |
| corner / alone | 0 / 0 | 134 / 31 |

Standard ships 134 corner and 26 alone cards; easy ships 31 corner and no
alone cards (a lone guest outside the victim's room is rare on 5x5). Every
case keeps a unique solution and passes the chain gate.
