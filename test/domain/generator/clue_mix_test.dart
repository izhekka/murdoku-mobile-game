import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/clue_eval.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/models.dart';
import 'package:murdoku/domain/solver.dart';

/// Issue #111 clue-mix acceptance sweep: 100 seeds per difficulty must ship
/// at most two direction cards of any polarity, only solution-true cards,
/// exactly one solution, every suspect covered, no positive item card for a
/// victim's-room item, no negated direction card — and each new object-cell
/// kind must appear at least once in every difficulty's sweep.
///
/// Extended for issue #113 (type-anchored item cards, no tautology cards):
/// the three defect counters stay at 0 (sole-on-item cards, tautology
/// classes, same-kind sole pairs), every positive object card's KIND is
/// clear of the victim's room, and the rebuilt pool carries no negated
/// Beside, no suspect-targeted negated row/col, no positive suspect-pair
/// row/col/beside, and at most one candidate per (suspect, kind).
void main() {
  /// The kind of an object id in case [c] (issue 113: cards render kinds).
  ObjectKind kindOf(CaseData c, String objectId) =>
      c.objects.firstWhere((o) => o.id == objectId).kind;

  for (final difficulty in Difficulty.values) {
    test('clue mix obeys the direction cap and the card rules '
        '($difficulty, issue #111)', () {
      final seenKinds = <String>{};
      // Issue 113 review: the negated classes that must KEEP shipping are
      // counted, not only the forbidden ones — a silent emit-site removal
      // of a kept class must fail the sweep. Key 'sameRow:V' is the
      // victim-targeted negated SameRow; easy never ships a negated card
      // (its cap is 0), so the counter pins standard/hard only.
      final seenNegated = <String>{};
      for (var seed = 1; seed <= 100; seed++) {
        final c = generateCase(difficulty: difficulty, seed: seed);
        final victimRoom = roomOf(c.rooms, c.victimPos)!;
        final victimRoomObjectIds = {
          for (final o in c.objects)
            if (roomOf(c.rooms, o.pos) == victimRoom) o.id,
        };
        var directionCards = 0;
        for (final clue in c.clues) {
          seenKinds.add(clue.typeName);
          if (clue.negated) {
            seenNegated.add(
              clue is SameRow && clue.targetId == victimId
                  ? 'sameRow:V'
                  : clue.typeName,
            );
          }
          final reason =
              '$difficulty seed $seed ships bad card: ${clue.toJson()}';
          if (clue is DirectionClue) {
            directionCards++;
            expect(clue.negated, isFalse, reason: reason);
          }
          // Every shipped card is true of the solution.
          expect(
            evaluateClue(
              clue,
              placement: c.solution,
              victimPos: c.victimPos,
              rooms: c.rooms,
              objects: c.objects,
            ),
            isTrue,
            reason: reason,
          );
          // No positive item card for an item in the victim's room — and
          // none for a KIND with any instance there (issue 113, the
          // type-level killer guard).
          final objectId = switch (clue) {
            BesideObject(:final objectId) => objectId,
            OnObject(:final objectId) => objectId,
            NearObject(:final objectId) => objectId,
            SoleNearObject(:final objectId) => objectId,
            _ => null,
          };
          if (objectId != null && !clue.negated) {
            expect(
              victimRoomObjectIds.contains(objectId),
              isFalse,
              reason: reason,
            );
            final kind = kindOf(c, objectId);
            expect(
              c.objects.any(
                (o) => o.kind == kind && victimRoomObjectIds.contains(o.id),
              ),
              isFalse,
              reason: reason,
            );
          }
          // Issue 113 defect 1: no sole card whose guest sits ON an
          // instance of the kind.
          if (clue is SoleNearObject) {
            final kind = kindOf(c, clue.objectId);
            expect(
              c.objects.any(
                (o) => o.kind == kind && c.solution[clue.suspectId] == o.pos,
              ),
              isFalse,
              reason: reason,
            );
          }
          // Issue 113: every positive NearObject card is a same-room
          // Manhattan-1 neighbour of some instance of its kind.
          if (clue is NearObject && !clue.negated) {
            final kind = kindOf(c, clue.objectId);
            final guest = c.solution[clue.suspectId]!;
            expect(
              c.objects.any(
                (o) =>
                    o.kind == kind &&
                    (guest.row - o.pos.row).abs() +
                            (guest.col - o.pos.col).abs() ==
                        1 &&
                    roomOf(c.rooms, guest) == roomOf(c.rooms, o.pos),
              ),
              isTrue,
              reason: reason,
            );
          }
        }
        expect(
          directionCards,
          lessThanOrEqualTo(2),
          reason:
              '$difficulty seed $seed ships $directionCards direction cards',
        );
        // Issue 113 defect 3: at most ONE sole-near card per kind, and it
        // holds map-wide — no OTHER guest same-room adjacent to or sitting
        // on any instance of the kind.
        final soleKinds = <ObjectKind>{};
        for (final clue in c.clues.whereType<SoleNearObject>()) {
          final kind = kindOf(c, clue.objectId);
          expect(
            soleKinds.add(kind),
            isTrue,
            reason:
                '$difficulty seed $seed ships two sole-near cards of '
                'one kind ($kind)',
          );
          final instances = c.objects.where((o) => o.kind == kind);
          for (final entry in c.solution.entries) {
            if (entry.key == clue.suspectId) continue;
            final g = entry.value;
            final blocked = instances.any(
              (o) =>
                  o.pos == g ||
                  ((g.row - o.pos.row).abs() + (g.col - o.pos.col).abs() == 1 &&
                      roomOf(c.rooms, g) == roomOf(c.rooms, o.pos)),
            );
            expect(
              blocked,
              isFalse,
              reason:
                  '$difficulty seed $seed: ${entry.key} sits near/on a '
                  '${kind.name} against ${clue.toJson()}',
            );
          }
        }
        // Issue 114 / ADR 0011: no shipped card may restate what the
        // guest's OWN cards already force. Three counters, each expected 0:
        // negated InRoom beside an own-room card; BesideObject (either
        // polarity) beside an own-room card; NearObject + SoleNearObject on
        // the same (guest, kind). The room card forces the room-level
        // statements (one guest per room, room contents visible on the
        // map); the sole card contains the near card.
        final roomCardGuests = {
          for (final cl in c.clues)
            if (cl is InRoom && !cl.negated) cl.suspectId,
        };
        final nearPairs = <String>{};
        final solePairs = <String>{};
        for (final clue in c.clues) {
          final reason =
              '$difficulty seed $seed ships an entailed card: '
              '${clue.toJson()}';
          if (clue is InRoom && clue.negated) {
            expect(
              roomCardGuests.contains(clue.suspectId),
              isFalse,
              reason: reason,
            );
          }
          if (clue is BesideObject) {
            expect(
              roomCardGuests.contains(clue.suspectId),
              isFalse,
              reason: reason,
            );
          }
          if (clue is NearObject && !clue.negated) {
            nearPairs.add('${clue.suspectId}/${kindOf(c, clue.objectId)}');
          }
          if (clue is SoleNearObject) {
            solePairs.add('${clue.suspectId}/${kindOf(c, clue.objectId)}');
          }
        }
        expect(
          nearPairs.intersection(solePairs),
          isEmpty,
          reason:
              '$difficulty seed $seed ships near and sole-near cards for '
              'the same (guest, kind)',
        );
        // Issue 113 pool rules: the rebuilt pool carries no tautology or
        // dead classes, and the kind-level dedup holds.
        final pool = cluePoolFor(c);
        final seenCandidates = <String>{};
        final poolSoleKinds = <ObjectKind>{};
        for (final clue in pool) {
          final reason =
              '$difficulty seed $seed pool candidate: ${clue.toJson()}';
          expect(clue, isNot(isA<Beside>()), reason: reason);
          expect(clue, isNot(isA<SameCol>()), reason: reason);
          if (clue is SameRow) {
            expect(clue.targetId, victimId, reason: reason);
          }
          final objectId = switch (clue) {
            BesideObject(:final objectId) => objectId,
            OnObject(:final objectId) => objectId,
            NearObject(:final objectId) => objectId,
            SoleNearObject(:final objectId) => objectId,
            _ => null,
          };
          if (objectId != null && !clue.negated) {
            final kind = kindOf(c, objectId);
            if (clue is SoleNearObject) {
              expect(
                poolSoleKinds.add(kind),
                isTrue,
                reason: 'pool carries two sole-near candidates of $kind',
              );
            } else {
              expect(
                seenCandidates.add(
                  '${clue.typeName}/${clue.suspectId}/'
                  '${kind.name}',
                ),
                isTrue,
                reason:
                    'pool carries a duplicate (suspect, kind) '
                    'candidate: ${clue.toJson()}',
              );
            }
          }
        }
        // Exactly one solution.
        expect(
          countSolutions(
            gridSize: c.gridSize,
            rooms: c.rooms,
            clues: c.clues,
            suspectIds: c.suspects.map((s) => s.id).toList(),
            victimPos: c.victimPos,
            objects: c.objects,
          ),
          1,
          reason: '$difficulty seed $seed has more than one solution',
        );
        // Every suspect holds at least one card.
        final covered = c.clues.map((cl) => cl.suspectId).toSet();
        for (final s in c.suspects) {
          expect(
            covered.contains(s.id),
            isTrue,
            reason: '$difficulty seed $seed: ${s.id} has no card',
          );
        }
      }
      expect(
        seenKinds,
        containsAll(['onObject', 'nearObject', 'soleNearObject']),
        reason:
            '$difficulty sweep never shipped all object-cell kinds; '
            'seen: $seenKinds',
      );
      // Issue 113: the kept negated classes still ship (probe-measured
      // standard 39/53/8 and hard 106/176/18 cards per 100 cases for
      // inRoom / besideObject / sameRow:V); easy's negated cap is 0, so
      // no negated card can ship there by construction.
      if (difficulty.maxNegatedClues > 0) {
        expect(
          seenNegated,
          containsAll(['inRoom', 'besideObject', 'sameRow:V']),
          reason:
              '$difficulty sweep never shipped all kept negated classes; '
              'seen: $seenNegated',
        );
      }
    });
  }
}
