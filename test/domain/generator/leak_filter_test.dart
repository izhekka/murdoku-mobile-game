import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/models.dart';

import '../../support/generated_case.dart';

/// Issue #93: the generator never ships a clue card that names the killer
/// or reads as a proximity accusation toward the victim. Exclusion rule
/// (owner-approved, re-scoped 2026-11-27):
/// 1. no positive `InRoom` naming the victim's room (issue 111: a suspect
///    with no pool candidate fails the attempt — there is no fallback card);
/// 2. no positive `BesideObject` for an object standing in the victim's room
///    (only the murderer's own room equals the victim's room);
/// 3. no `SameCol(targetId: victimId)` in either polarity;
/// 4. no `Beside(targetId: victimId)` in either polarity.
///
/// Exonerating cards stay permitted: `InRoom(victim's room, negated: true)`
/// never names the killer. Permitted-ness is proven by PINNED seeds whose
/// shipped set actually contains one (the earlier count-based assertion
/// measured 0 exonerating cards among standard seeds 1-30 — the negated top
/// up picks 1-3 cards from a large negated pool, so occurrence counting over
/// a sweep is flaky and was replaced; see the pinned-seed test below).
///
/// Issue #98: hard boards are 9×9 now, so both sweeps below run on the
/// 9×9 generator (the first asserts the board size it saw), and they share
/// one generated case per seed ([generatedCase]): two full passes of 100
/// 9×9 hard cases no longer fit a run.
void main() {
  test('no shipped card names the killer or targets the victim (100 seeds per difficulty, issue #93)', () {
    for (final difficulty in Difficulty.values) {
      for (var seed = 1; seed <= 100; seed++) {
        final c = generatedCase(difficulty, seed);
        // Issue #98: the filter is exercised on the shipped board size.
        expect(
          c.gridSize,
          difficulty.gridSize,
          reason: '$difficulty seed $seed',
        );
        final victimRoom = roomOf(c.rooms, c.victimPos)!;
        final victimRoomObjectIds = {
          for (final o in c.objects)
            if (roomOf(c.rooms, o.pos) == victimRoom) o.id,
        };
        for (final clue in c.clues) {
          final json = clue.toJson();
          final reason =
              '$difficulty seed $seed ships leak card: ${clue.toJson()}';
          // 1. positive InRoom naming the victim's room.
          if (clue is InRoom && !clue.negated) {
            expect(clue.roomId, isNot(victimRoom), reason: reason);
          }
          // 2. positive item card for a victim's-room object — BesideObject
          //    and the three object-cell kinds alike (issue #111) — and,
          //    per issue #113, none for the object's KIND at all: if any
          //    instance of the kind stands in the victim's room, the kind
          //    ships no positive card of any of the four types.
          if (!clue.negated &&
              (clue is BesideObject ||
                  clue is OnObject ||
                  clue is NearObject ||
                  clue is SoleNearObject)) {
            final kind = c.objects
                .firstWhere((o) => o.id == json['objectId'])
                .kind;
            expect(
              c.objects.any(
                (o) => o.kind == kind && victimRoomObjectIds.contains(o.id),
              ),
              isFalse,
              reason: reason,
            );
          }
          // 3./4. victim-target SameCol and Beside in both polarities.
          if (clue is SameCol || clue is Beside || clue is SameRow) {
            expect(json['targetId'], isNot(victimId), reason: reason);
          }
          // Issue 119 / ADR 0015: victim-target cards are DirectionClue
          // only — SameRow(victim) is forbidden in both polarities.
          if (json['targetId'] == victimId) {
            expect(clue, isA<DirectionClue>(), reason: reason);
          }
        }
      }
    }
  });

  test('pool carries none of the four excluded classes either (100 seeds per difficulty, issue #93)', () {
    // Pool-level witness (review round on #93): the leak rule lives at
    // the emit sites, so the rebuilt pool — what [_buildClueSet] fed into
    // the uniqueness machinery — must be as leak-free as the shipped set
    // the first test sweeps. The positive side is rng-independent (see
    // cluePoolFor's doc); the negated side is a capped shuffle-take from
    // the already-filtered negated list.
    for (final difficulty in Difficulty.values) {
      for (var seed = 1; seed <= 100; seed++) {
        final c = generatedCase(difficulty, seed);
        final victimRoom = roomOf(c.rooms, c.victimPos)!;
        final victimRoomObjectIds = {
          for (final o in c.objects)
            if (roomOf(c.rooms, o.pos) == victimRoom) o.id,
        };
        for (final clue in cluePoolFor(c)) {
          final reason =
              '$difficulty seed $seed pool carries leak card: '
              '${clue.toJson()}';
          if (clue is InRoom && !clue.negated) {
            expect(clue.roomId, isNot(victimRoom), reason: reason);
          }
          if (!clue.negated &&
              (clue is BesideObject ||
                  clue is OnObject ||
                  clue is NearObject ||
                  clue is SoleNearObject)) {
            expect(
              victimRoomObjectIds.contains(clue.toJson()['objectId']),
              isFalse,
              reason: reason,
            );
            // Issue 113: the guard is type-level in the rebuilt pool too.
            final kind = c.objects
                .firstWhere((o) => o.id == clue.toJson()['objectId'])
                .kind;
            expect(
              c.objects.any(
                (o) => o.kind == kind && victimRoomObjectIds.contains(o.id),
              ),
              isFalse,
              reason: reason,
            );
          }
          if (clue is SameCol || clue is Beside) {
            expect(clue.toJson()['targetId'], isNot(victimId), reason: reason);
          }
          // Issue 119 / ADR 0015: no SameRow toward the victim, either
          // polarity, in the pool either.
          if (clue is SameRow) {
            expect(clue.targetId, isNot(victimId), reason: reason);
          }
        }
      }
    }
  });

  test('coverage: an uncovered suspect takes the first pool candidate; with '
      'no pool candidate the attempt fails (issue #111)', () {
    // The ensureCoverage seam, pinned branch by branch: in generated cases
    // only the murderer can lack a pool candidate (the direction cap removed
    // his guaranteed fallback), so the null return is the drop signal.
    final suspects = [
      const Suspect(id: 's0', name: 'A'),
      const Suspect(id: 's1', name: 'B'),
    ];
    final pool = <Clue>[
      const InRoom(suspectId: 's1', roomId: 'r0', negated: false),
      const InLine(suspectId: 's0', index: 1, isCol: false, negated: false),
      const SameRoomAs(suspectId: 's0', targetId: 's1', negated: false),
    ];
    // An already-covered suspect keeps his card and gains no duplicate.
    final pruned = <Clue>[
      const InRoom(suspectId: 's1', roomId: 'r0', negated: false),
    ];
    final covered = ensureCoverage(pruned, pool, suspects, const [], const []);
    expect(covered, isNotNull);
    expect(
      covered!.where((cl) => cl.suspectId == 's1').length,
      1,
      reason: 'covered suspects are skipped',
    );
    // The uncovered suspect takes the FIRST pool candidate naming him.
    expect(
      covered.where((cl) => cl.suspectId == 's0').single,
      const InLine(suspectId: 's0', index: 1, isCol: false, negated: false),
    );
    // A suspect with no pool candidate at all: the attempt is dropped.
    final stranger = [
      const Suspect(id: 's0', name: 'A'),
      const Suspect(id: 's2', name: 'C'),
    ];
    expect(
      ensureCoverage(const [], pool, stranger, const [], const []),
      isNull,
    );
  });

  test('exonerating InRoom(victim room, negated) stays permitted — pinned seeds (issue #93)', () {
    // Pinned seeds chosen by sweep: each pair below is measured to SHIP an
    // exonerating card. Measured 2026-11-27 with a temporary probe script
    // sweeping standard seeds 1..120 and hard seeds 1..60 through
    // generateCase and filtering for InRoom(victim room, negated) in the
    // shipped set (occurrence-per-seed is rare — one of ~450 shuffled
    // negated candidates is a victim-room card — hence pins, not
    // counting). If a pin breaks, re-run that sweep to re-derive the seeds;
    // never re-pin from a leaked card: the sweep test above still guards
    // the exclusions. easy is absent by construction: its negated cap is 0,
    // so no negated card — exonerating or otherwise — can ship there.
    // Re-measured 2026-11-28 for issue #111 (the negated pool no longer
    // carries direction candidates, so the negated top-up draws from a
    // smaller pool and different seeds ship the card): the sweep now
    // widens to standard 1..200 and hard 1..70; standard seeds 1..158 ship
    // none.
    // Re-measured 2026-11-28 for issue #113 (the negated pool is
    // kind-level: per-kind BesideObject candidates, no suspect-pair
    // negated row/col/beside, so the top-up draws from yet another
    // candidate set): the same sweep re-derived the pins; standard/159
    // still ships, the hard pins moved to 7/16.
    // Re-measured 2026-11-29 for issue #115 (hard 12 blocking items from
    // 3-6 repeated kinds): hard/7 still ships; hard/16 no longer does and
    // the sweep re-derived its place to hard/13. standard/159 stands.
    // Re-measured 2026-11-29 for issue #116 (ADR 0012: the add sites skip
    // negated room cards the picked set plus the visible map force — the
    // forced shapes that used to carry most exonerating cards no longer
    // ship them): the sweep widened to standard 1..1600 and hard 1..500;
    // standard/159, hard/7 and hard/13 all stopped shipping and the pins
    // re-derived to standard/800, /1369 and hard/173.
    // Re-measured 2026-11-30 for issue #118 (room capacity: the pipeline,
    // engine and pools regenerate; the sweep re-derived the pins to
    // standard/347, /831 and hard/89).
    // Re-measured 2026-11-30 for issue #117 (ADR 0013 possible-room
    // closure, generator tag 8): standard/347 and /831 stopped shipping,
    // hard/89 stands; the sweep (standard 1..1600, hard 1..500) re-derived
    // the pins to standard/629, /1439 and hard/89. Bare exhausts measured
    // en route (reported, not pinned): standard 131, 194, 377, 468, 662,
    // 706, 954, 1159, 1162, 1317; hard 130, 157, 342 — all recovered by
    // generateCaseWithRecovery at the interactive start path.
    // Re-measured 2026-12-01 for issue #119 (ADR 0015, generator tag 9):
    // every pin stopped shipping; the sweep re-derived standard/15, /23
    // and hard/14.
    // Re-measured 2026-12-01 for issue #120 (deducer clash fix): standard/23
    // stopped shipping; the sweep (standard 1..200, hard 1..100) re-derived
    // it to standard/46.
    // Re-measured 2026-12-02 for issue #121 (tag 10): the sweep re-derived
    // standard/10, /15 (still ships) and hard/9.
    // Re-measured 2026-12-02 for issue #123 (compact rooms, tag 12): the
    // sweep (standard 1..60, hard 1..60) re-derived the pins.
    // Re-measured 2026-12-02 for issue #125 (tag 13): sweep 1..40 re-derived the pins.
    // Re-measured 2026-12-03 for issue #128 (tag 14): sweep standard/hard
    // 1..90 re-derived the pins.
    // Re-measured 2026-12-03 for issue #129 (tag 15): sweep 1..60.
    // Re-measured 2026-12-03 for issue #130 (tag 16): sweep 1..60.
    // Re-measured 2026-12-04 for issue #98 (hard boards at 9×9, tag 17):
    // the sweep (hard 1..150) found hard 12, 14, 42, 75, 86, 87, 94, 104
    // shipping the card and re-derived the hard pins to hard/12 and /14;
    // standard is byte-identical, so standard/9 and /47 stand.
    const pinnedExonerating = [
      'standard/9',
      'standard/47',
      'hard/12',
      'hard/14',
    ];
    expect(pinnedExonerating, isNotEmpty);
    for (final pin in pinnedExonerating) {
      final parts = pin.split('/');
      final difficulty = DifficultyX.fromName(parts[0]);
      final seed = int.parse(parts[1]);
      final c = generatedCase(difficulty, seed);
      final victimRoom = roomOf(c.rooms, c.victimPos)!;
      expect(
        c.clues.whereType<InRoom>().any(
          (cl) => cl.negated && cl.roomId == victimRoom,
        ),
        isTrue,
        reason:
            '$difficulty seed $seed must still ship an exonerating '
            'victim-room card (permits proof, issue #93)',
      );
    }
  });
}
