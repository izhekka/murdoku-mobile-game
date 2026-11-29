# 0012. No card entailed by picked cards plus the visible map

**Status:** accepted
**Date:** 2026-11-29

## Context
ADR 0011 stopped cards entailed by the guest's own cards, checking
same-guest pairs in isolation. Play-testing found the map-aware level:
"a guest is near the Lamp" plus "not in the Pantry", where the Pantry
holds no lamp — the room card is forced by the item card plus the
visible map. Measured on 74436c3: 19% of standard and 56% of hard cases
shipped such a card (three shapes: own item-anchored card with the kind
absent from the room; own item-exclusion card with the kind present;
another guest holding the room's card).

## Decision
A negated InRoom candidate is skipped whenever the picked set plus the
visible map already force it: the guest holds an item-anchored positive
card whose kind has no instance in that room, or a negated BesideObject
whose kind has an instance in it, or another guest holds a positive
InRoom for it. The strongest visible fact wins — per the owner's ruling
the item clue beats the derived room card — which the selection order
already guarantees: positives are added before negated candidates at
every add site, so the winner is always in the picked set and the
derived card is simply never added.

## Alternatives considered
- Swapping a picked negated room card out for a later item card —
  rejected: no reachable flow orders the negated card first (positives
  precede negated at every site), and removing a picked card risks the
  deduction chain for no reachable benefit.
- Pruning pairs after the top-up — rejected for the same reason as in
  ADR 0011: the count would fall below minClues and fail the window.
- Extending to multi-step derivations (two cards plus the map implying
  a third) — rejected: unbounded closure, no measured occurrence; the
  rules cover the one-step shapes that actually ship.

## Consequences
- The three entailed-pair classes ship 0; the informative negated
  room cards (rooms not yet excluded by any visible fact) keep
  shipping.
- Future clue kinds must state their map-visible entailments so the
  skip rules can extend.
