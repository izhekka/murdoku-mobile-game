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

  /// The [objectId] when [clue] names an object (either polarity), null
  /// otherwise (issue #116: the entailed-pair counters read anchored kinds).
  String? objectIdOf(Clue clue) => switch (clue) {
    OnObject(:final objectId) => objectId,
    NearObject(:final objectId) => objectId,
    SoleNearObject(:final objectId) => objectId,
    BesideObject(:final objectId) => objectId,
    _ => null,
  };

  /// The room ids [suspectId]'s clues in [cards] plus the visible map still
  /// allow (issue #117's leave-one-out closure, computed independently of
  /// the generator helper): all rooms, pinned by a positive InRoom, removed
  /// by a negated one, narrowed to (or stripped of) the rooms holding an
  /// item clue's kind.
  Set<String> possibleRooms(
    CaseData c,
    String suspectId,
    Iterable<Clue> cards,
  ) {
    var possible = {for (final r in c.rooms) r.id};
    for (final card in cards) {
      if (card.suspectId != suspectId) continue;
      final id = objectIdOf(card);
      if (card is InRoom) {
        if (card.negated) {
          possible = {...possible}..remove(card.roomId);
        } else {
          possible = possible.contains(card.roomId)
              ? {card.roomId}
              : <String>{};
        }
      } else if (id != null) {
        final kindRooms = {
          for (final o in c.objects)
            if (o.kind == kindOf(c, id)) roomOf(c.rooms, o.pos)!,
        };
        possible = card.negated
            ? ({...possible}..removeAll(kindRooms))
            : possible.intersection(kindRooms).toSet();
      }
    }
    return possible;
  }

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
      // Issue #116: the informative negated room cards (not forced by any
      // visible fact) must survive the map-aware skip rules — a sweep
      // total of 0 would mean the skip over-blocked.
      var negatedRoomCardsTotal = 0;
      // Issue #117 / ADR 0013: the four forced-shape counters — each
      // shipped room-level card is tested leave-one-out against the
      // possible-room set computed from the guest's OTHER cards plus the
      // visible map (own-card terms only: under issue #118 no cross-guest
      // room claim is derivable). All four are expected 0 once the
      // generator selects room-level cards through the closure.
      var forcedPositiveBeside = 0;
      var forcedNegatedBeside = 0;
      var forcedNegatedRoom = 0;
      var forcedPositiveRoom = 0;
      // Issue #118: negated room cards beside ANOTHER guest's positive
      // InRoom for the same room are now legal (rooms hold several
      // guests — cross-guest room exclusion is no longer derivable), so
      // no counter pins them to 0; the sweep just lets them ship.
      for (var seed = 1; seed <= 100; seed++) {
        final c = generateCase(difficulty: difficulty, seed: seed);
        // Issue #118 shape: every shipped case is NEW (rooms below the
        // board size) and the victim's room holds exactly one guest.
        expect(
          c.rooms.length,
          lessThan(c.gridSize),
          reason: '$difficulty seed $seed: room count',
        );
        final victimRoom = roomOf(c.rooms, c.victimPos)!;
        expect(
          c.solution.values
              .where((p) => roomOf(c.rooms, p) == victimRoom)
              .length,
          1,
          reason: '$difficulty seed $seed: victim-room occupancy',
        );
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
        // Issue #116 / ADR 0012: no shipped negated InRoom card may restate
        // what the picked cards plus the visible map already force. Two
        // counters, each expected 0: the guest's own item-anchored positive
        // card whose kind is ABSENT from the negated room; the guest's
        // negated BesideObject whose kind IS PRESENT there. Issue #118: the
        // third counter (another guest's positive InRoom for that room,
        // one guest per room at the time) is informational — cross-guest
        // room exclusion is no longer derivable, so those cards MAY ship
        // and the counter only records how often they do. The informative
        // class stays: the sweep-level negatedRoomCards counter below must
        // remain nonzero wherever the negated cap allows them.
        var itemKindAbsent = 0;
        var negatedBesidePresent = 0;
        negatedRoomCardsTotal += c.clues
            .where((cl) => cl is InRoom && cl.negated)
            .length;
        for (final card in c.clues) {
          if (card is! InRoom || !card.negated) continue;
          for (final anchored in c.clues) {
            final id = objectIdOf(anchored);
            if (anchored.suspectId != card.suspectId || id == null) continue;
            final holds = c.objects.any(
              (o) =>
                  o.kind == kindOf(c, id) &&
                  roomOf(c.rooms, o.pos) == card.roomId,
            );
            if (!anchored.negated && !holds) {
              itemKindAbsent++;
              break;
            }
          }
          final besidePresent = c.clues.any(
            (anchored) =>
                anchored is BesideObject &&
                anchored.negated &&
                anchored.suspectId == card.suspectId &&
                c.objects.any(
                  (o) =>
                      o.kind == kindOf(c, anchored.objectId) &&
                      roomOf(c.rooms, o.pos) == card.roomId,
                ),
          );
          if (besidePresent) negatedBesidePresent++;
        }
        expect(
          itemKindAbsent,
          0,
          reason:
              '$difficulty seed $seed ships a negated InRoom card '
              'forced by the guest\'s own item card plus the map',
        );
        expect(
          negatedBesidePresent,
          0,
          reason:
              '$difficulty seed $seed ships a negated InRoom card '
              'forced by the guest\'s own negated BesideObject',
        );
        // Issue #117: the leave-one-out forced-shape counting for this
        // case (see the counter declarations above).
        for (final card in c.clues) {
          final others = [...c.clues]..remove(card);
          final possible = possibleRooms(c, card.suspectId, others);
          if (card is InRoom) {
            if (card.negated) {
              if (!possible.contains(card.roomId)) forcedNegatedRoom++;
            } else if (possible.length <= 1) {
              forcedPositiveRoom++;
            }
          } else if (card is BesideObject) {
            final kindRooms = {
              for (final o in c.objects)
                if (o.kind == kindOf(c, card.objectId)) roomOf(c.rooms, o.pos)!,
            };
            final overlap = possible.intersection(kindRooms);
            if (card.negated) {
              if (overlap.isEmpty) forcedNegatedBeside++;
            } else if (overlap.length == possible.length &&
                possible.isNotEmpty) {
              forcedPositiveBeside++;
            }
          }
        }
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
            coverAllRooms: difficulty == Difficulty.easy,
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
        expect(
          negatedRoomCardsTotal,
          greaterThan(0),
          reason:
              '$difficulty sweep shipped no informative negated '
              'InRoom card (over-aggressive skip)',
        );
      }
      // Issue #117: all four forced shapes ship 0 (ADR 0013).
      expect(
        forcedPositiveBeside,
        0,
        reason:
            '$difficulty sweep shipped $forcedPositiveBeside positive '
            'BesideObject cards forced by the guest\'s other cards + map',
      );
      expect(
        forcedNegatedBeside,
        0,
        reason:
            '$difficulty sweep shipped $forcedNegatedBeside negated '
            'BesideObject cards forced by the guest\'s other cards + map',
      );
      expect(
        forcedNegatedRoom,
        0,
        reason:
            '$difficulty sweep shipped $forcedNegatedRoom negated InRoom '
            'cards forced by the guest\'s other cards + map',
      );
      expect(
        forcedPositiveRoom,
        0,
        reason:
            '$difficulty sweep shipped $forcedPositiveRoom positive InRoom '
            'cards forced by the guest\'s other cards + map',
      );
    });
  }
}
