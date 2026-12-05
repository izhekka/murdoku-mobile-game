import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/clue_evaluation.dart';
import 'package:murdoku/domain/deduction_engine.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/models.dart';
import 'package:murdoku/domain/solver.dart';

/// Issue 119 / ADR 0015: the generator ships no victim-row card, caps
/// direct room pins at 2, builds few-kind spread boards, keeps the new
/// kinds' emit rules and negated cap, and stays sound end to end.
void main() {
  Pos p(int row, int col) => (row: row, col: col);

  final cases = <MurderCase>[];
  setUpAll(() {
    for (final d in Difficulty.values) {
      for (var seed = 1; seed <= 50; seed++) {
        cases.add(generateCase(difficulty: d, seed: seed));
      }
    }
  });

  test('no SameRow toward the victim, in the set or in the pool', () {
    for (final c in cases) {
      for (final clue in [...c.clues, ...cluePoolFor(c)]) {
        if (clue is SameRow) {
          expect(clue.targetId, isNot(victimId), reason: '${c.seed}');
        }
      }
    }
  });

  test('direct pins stay at 2 or fewer on every generated case', () {
    for (final c in cases) {
      expect(
        directPinnedGuests(c.clues, c.objects, c.rooms).length,
        lessThanOrEqualTo(2),
        reason: '${c.difficulty} ${c.seed}',
      );
    }
  });

  test('direct-pin counter on a hand-built fixture', () {
    final rooms = [
      RoomDef(id: 'r0', name: 'A', cells: [p(0, 0), p(0, 1)]),
      RoomDef(id: 'r1', name: 'B', cells: [p(1, 0), p(1, 1)]),
    ];
    final objects = [
      ObjectDef(id: 'o0', kind: ObjectKind.table, pos: p(0, 0)), // r0 only
      ObjectDef(id: 'o1', kind: ObjectKind.lamp, pos: p(0, 1)),
      ObjectDef(id: 'o2', kind: ObjectKind.lamp, pos: p(1, 1)), // both rooms
    ];
    final clues = <Clue>[
      const InRoom(suspectId: 's0', roomId: 'r0', negated: false),
      const InRoom(suspectId: 's1', roomId: 'r0', negated: true),
      const NearObject(suspectId: 's2', objectId: 'o0', negated: false),
      const BesideObject(suspectId: 's3', objectId: 'o1', negated: false),
      const BesideObject(suspectId: 's4', objectId: 'o0', negated: true),
    ];
    expect(directPinnedGuests(clues, objects, rooms), {'s0', 's2'});
  });

  test('boards: spread kinds, none in every room, standard/hard <= 6', () {
    for (final c in cases) {
      final kinds = {for (final o in c.objects) o.kind};
      if (c.difficulty != Difficulty.easy) {
        expect(kinds.length, lessThanOrEqualTo(6), reason: '${c.seed}');
      }
      expect(c.objects.length, c.difficulty.objectCount);
      expect(
        c.objects.where((o) => o.occupiable).length,
        c.difficulty.occupiableCount,
      );
      expect(
        c.objects.where((o) => !o.occupiable).length,
        c.difficulty.blockingCount,
      );
      for (final k in kinds) {
        final rs = {
          for (final o in c.objects)
            if (o.kind == k) roomOf(c.rooms, o.pos),
        };
        expect(rs.length, lessThan(c.rooms.length), reason: '$k ${c.seed}');
      }
    }
  });

  test('new kinds obey the emit rules and the negated cap', () {
    for (final c in cases) {
      var negated = 0;
      for (final clue in c.clues) {
        if (clue.negated) negated++;
        if (clue is Seated) expect(clue.negated, isTrue);
        if (clue is InLine) expect(clue.negated, isFalse);
        if (clue is SameRoomAs) {
          expect(clue.targetId, isNot(victimId));
        }
      }
      expect(
        negated,
        lessThanOrEqualTo(c.difficulty.maxNegatedClues),
        reason: '${c.difficulty} ${c.seed}',
      );
    }
  });

  test('evaluator, solver and engine agree on every generated case', () {
    for (final c in cases) {
      final ids = [for (final s in c.suspects) s.id];
      for (final clue in c.clues) {
        expect(
          evaluateClue(
            clue,
            placement: c.solution,
            victimPos: c.victimPos,
            rooms: c.rooms,
            objects: c.objects,
          ),
          isTrue,
          reason: '${c.difficulty} ${c.seed} ${clue.toJson()}',
        );
      }
      expect(
        countSolutions(
          gridSize: c.gridSize,
          rooms: c.rooms,
          clues: c.clues,
          suspectIds: ids,
          victimPos: c.victimPos,
          objects: c.objects,
          coverAllRooms: c.difficulty == Difficulty.easy,
        ),
        1,
        reason: '${c.difficulty} ${c.seed} unique',
      );
      final trace = DeductionEngine(
        gridSize: c.gridSize,
        rooms: c.rooms,
        clues: c.clues,
        suspectIds: ids,
        victimPos: c.victimPos,
        objects: c.objects,
        tier: deductionTierFor(c.difficulty),
      ).solve();
      expect(trace, isNotNull, reason: '${c.difficulty} ${c.seed} chain');
      for (final step in trace!) {
        expect(step.cell, c.solution[step.guestId]);
      }
    }
  });

  test('recovery reproduces the same case for the same seed', () {
    for (final d in Difficulty.values) {
      for (var seed = 1; seed <= 100; seed += 9) {
        final a = generateCaseWithRecovery(difficulty: d, seed: seed);
        final b = generateCaseWithRecovery(difficulty: d, seed: seed);
        expect(b.toJson(), a.toJson());
      }
    }
  });

  test(
    'leave-one-out: no shipped set holds a forced card (ADRs 0011-0013)',
    () {
      for (final c in cases) {
        for (var i = 0; i < c.clues.length; i++) {
          final rest = [...c.clues]..removeAt(i);
          expect(
            forcedByPossibleRooms(c.clues[i], rest, c.objects, c.rooms),
            isFalse,
            reason: '${c.difficulty} ${c.seed} ${c.clues[i].toJson()}',
          );
        }
      }
    },
  );
}
