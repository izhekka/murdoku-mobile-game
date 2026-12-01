# 0015. No victim-row cards; cap direct room pins; add row, column and same-room cards

**Status:** accepted
**Date:** 2026-12-01

## Context
Players could name the accused without full deduction. The generator
shipped `SameRow(victim)` cards, and chain-solvable sets pinned every guest
but the murderer to a room, leaving one obvious accused. Any rule on the
number of guests pinned by deduction (`possibleRoomsFor` size 1) starved
seeds, because the chain needs a pinning card for nearly every guest.

## Decision
The generator never emits `SameRow` with the victim as target. Three clue
kinds are added: `SameRoomAs` (both polarities), `Seated` (negated only)
and `InLine` (positive only); none narrows possible rooms. An attempt is
rejected when more than 2 guests are DIRECTLY pinned: a positive `InRoom`
card, or a positive item card on a kind that exists in one room only.
Boards use at most 6 item kinds on standard and hard, each kind spread over
2-3 rooms and never present in every room.

## Alternatives considered
- Reject when `>= guests - 1` guests are pinned by deduction - rejected:
  starves seeds in three measured variants.
- Cap pinned guests at selection time - rejected: starves seeds too.
- More items in the victim room - rejected: only negated cards could use
  them and #93 stays.
- `AloneInRoom` card - rejected: never ships, rooms hold several guests.
- Ship only the `SameRow(victim)` removal - rejected: leaves the pinning
  shortcut open.

## Consequences
- No shipped case carries a victim-row card or more than 2 direct pins.
- The pool tag bumps, so stored pools regenerate; golden digests re-pin.
- Three new card kinds need solver, deducer and UI support, in both locales.
- Any future card kind that names the victim's row or column must be
  checked against this rule.
