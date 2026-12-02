# 0018. Compact rooms and clearer blocked cells

**Status:** accepted
**Date:** 2026-12-02

## Context
Frontier-grown rooms (ADR 0014) were often 1-wide halls and ragged shapes.
The blocked row/column overlay (alpha 0.10) was too faint to read.

## Decision
Shape rule ("2x2 rule with one bump"): every cell of a room lies in a 2x2
block fully inside that room, except at most one cell per room; each room has
at least one block. `generateRooms` splits the grid guillotine-style into
rectangles (each at least 2x2, per-room area within 2x between parts), then
moves single cells between neighbours (corner notches) while both rooms stay
connected and keep the rule, until the largest room is at most 2x the
smallest. Pure L/T and other non-rectangle-plus-bump layouts are discouraged,
not banned: such a layout is accepted with probability 0.5 per attempt
(drawn from `rng`) over a 40-attempt reseeded retry; the sweeps never reach the last-resort plain layout.

Blocked cells: cartoon skins overlay black at 0.28; light classic overlays
`onSurface` at 0.30; dark classic overlays black at 0.45 (a light overlay
would brighten the cell toward its light sprite ink). Every skin reaches
1.5:1 against the unblocked cell of its room. Sprite ink on the overlay keeps
3:1, which deepened `spriteInk` for candy (black), sticker (#0B1626) and
comic (black). `casePoolGeneratorTag` is 12; golden digests and seed tables
re-pin.

## Alternatives considered
- Hard ban on L/T - rejected: starves boards.
- Rectangle split with one L merge (older design doc) - rejected by the
  owner's later answer; cannot meet the 2x ratio on 5x5 with 4 rooms.

## Consequences
- Bare `generateCase` on hard exhausts rarely (about 1 of 300 seeds measured); `generateCaseWithRecovery` resolves it.
