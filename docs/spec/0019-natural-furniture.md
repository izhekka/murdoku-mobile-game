# 0019. Natural furniture placement

**Status:** accepted
**Date:** 2026-12-03

## Context
Furniture sat on random free cells (issues 119, 125), so the mansion looked
unnatural. Room shapes and grid size stay as in ADR 0018.

## Decision
`buildFurniture` (`lib/domain/generator/furniture.dart`) places items:
- Blocking items stand on a room-edge or grid-edge cell, or beside an item of
  their own kind; best cell wins (own kind beside +2, edge +1).
- Tables are placed first; each seat (chair/sofa) then goes next to a table
  with fewer than 2 seats while one has a free neighbour.
- Each kind prefers rooms whose name has it in `roomThemes` (piano in the
  Ballroom, bookshelf in the Library...); names without a pool take any kind.
  Kinds still spread over 2-3 rooms; groupable blocking kinds sit in one room
  when it fits.
- A blocking item is refused when it leaves a row or column with fewer than 3
  free cells, splits a room's free cells, or pushes the room past 65% fill.
- Unchanged: none on the victim cell, one item per cell, blocking items never
  on guest cells, a kind must stand outside the victim's room (#93).

`casePoolGeneratorTag` is 14; golden digests, seed tables and the pinned
seeds of the library-clue and exonerating-card tests re-pin.

## Alternatives considered
- Hard 35% minimum fill per room - rejected: the item count is fixed by the
  difficulty (about a third of the map), so some rooms stay near-empty; a
  floor would reject most boards.

## Consequences
- Measured on seeds 0..300 per level: room fill ranges 0%-64% (never above the
  65% cap; the 35% lower bound is not enforced, reason above).
- The `buildFurniture` unit sweep (903 boards on generated rooms, fixed
  guests) rejected 0 attempts (asserted). The in-pipeline rejection rate
  (with the real victim and guest layout) was not measured separately; bare
  `generateCase` on hard still succeeds on 0..300.
  Amended (issue #98): hard 9×9 re-pins the sweep at 0..150 — a 9×9 case
  takes ~0.8 s; the 0..300 measurement above is the 7×7-era record.
