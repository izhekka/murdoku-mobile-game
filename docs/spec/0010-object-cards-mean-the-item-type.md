# 0010. Object cards mean the item type

**Status:** accepted
**Date:** 2026-11-28

## Context
Issue #111 added item-anchored cards keyed to one object instance, and
kept the legacy negated suspect-pair cards. Play-testing found three
defects. (1) "Near" included the item's own cell and counted cells
behind room walls, so a guest sitting ON the sofa shipped "the only
guest near the sofa" (measured: ~10% of cases). (2) "Not beside {guest}"
and "not in the same row/column as {guest}" are true of every valid
placement — the base rules (one guest per row, column, room) already
force it — so they carry no information (measured: ~60% of negated
cards on standard/hard). (3) Seats are placed by cycling two kinds, so
every case carries several chairs and sofas; two guests could both hold
"the only guest near the Sofa" for two different sofas (measured: up to
15% of cases) — the card text cannot say which instance it means.

## Decision
Item cards anchor on the item TYPE, not the instance: "near the sofa"
means near an instance of the sofa type; "the only guest near the sofa"
means no other guest is near ANY sofa on the map, even in another room;
maps keep several tables, plants, sofas — no new art, no distinct-kind
placement constraint. Near means strictly the next cell in the SAME room
(behind a wall is not near; the item's own cell is not near). A kind
with any instance in the victim's room ships no positive object card
(the issue #93 rule at type level). A clue card may never restate what
the base rules already force: the generator emits no negated
Beside(suspect, suspect), no suspect-targeted negated SameRow/SameCol,
and no positive suspect-pair Beside/SameRow/SameCol (dead code). The
model classes, predicates and glossary lines for those legacy kinds
stay for old saves. `BesideObject` keeps its same-room meaning (ADR
0004), generalized to the type.

## Alternatives considered
- Distinct seat kinds (armchair, bench, stool…) so every item is unique
  — rejected by the owner: adds art; type semantics are the real fix.
- Card only unique kinds — rejected: seats are duplicated in every
  case, so the new card types would rarely ship.
- Room-qualified wording ("the Sofa in the Library") — rejected: pairs
  of the same kind in one room still collide (20–38% of cases) and the
  text gets long.

## Consequences
- Two same-kind "only guest near" cards are structurally impossible;
  the tautology and on-item sole classes ship 0 by construction.
- Type-anchored keep-masks are unions over instances (weaker filters),
  so the chain gate re-verifies per attempt; the executor re-measures
  attempt rates and publishes them on the issue.
- Old in-progress saves may hold a sole-near card that reads false under
  the type-wide rule; players discard in-progress cases once
  (pre-release). `casePoolGeneratorTag` bumps so stored pools
  regenerate.
- Future clue kinds are bound by the no-tautology rule: a card may
  never restate what the base rules already force.
