import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/generator/victim_room_pin.dart';
import 'package:murdoku/domain/models.dart';

/// Issue 122: the victim-room pin analyzer — truth table on a 3x3 fixture
/// plus a 100-seed sweep over shipped cases.
/// Row-test rooms a/b/c are built inline (one room per row). Fixture rooms: r0 = {(0,0),(0,1),(0,2)} (row 0), r1 = {(1,0),(1,1),(2,0)},
/// r2 = {(1,2),(2,1),(2,2)}; victim at (2,2) so the victim room is r2.
void main() {
  Pos p(int row, int col) => (row: row, col: col);
  final rooms = [
    RoomDef(id: 'r0', name: 'R0', cells: [p(0, 0), p(0, 1), p(0, 2)]),
    RoomDef(id: 'r1', name: 'R1', cells: [p(1, 0), p(1, 1), p(2, 0)]),
    RoomDef(id: 'r2', name: 'R2', cells: [p(1, 2), p(2, 1), p(2, 2)]),
  ];
  const objects = <ObjectDef>[];
  final victim = p(2, 2);
  bool pins(Clue c) => pinsToVictimRoom(c, rooms, victim, objects, 3);

  test(
    'a row fully inside the victim room is flagged, a partial row is not',
    () {
      final r = [
        RoomDef(id: 'a', name: 'A', cells: [p(0, 0), p(0, 1), p(0, 2)]),
        RoomDef(id: 'b', name: 'B', cells: [p(1, 0), p(1, 1), p(1, 2)]),
        RoomDef(id: 'c', name: 'C', cells: [p(2, 0), p(2, 1), p(2, 2)]),
      ];
      expect(
        pinsToVictimRoom(
          const InLine(suspectId: 's0', index: 2, isCol: false, negated: false),
          r,
          victim,
          const [],
          3,
        ),
        isTrue,
      );
      expect(
        pinsToVictimRoom(
          const InLine(suspectId: 's0', index: 1, isCol: false, negated: false),
          r,
          victim,
          const [],
          3,
        ),
        isFalse,
      );
    },
  );

  test('a cell-level pin in the victim room is flagged', () {
    final obj = [
      ObjectDef(
        id: 'o0',
        kind: ObjectKind.chair,
        pos: p(1, 2),
        occupiable: true,
      ),
      ObjectDef(id: 'o1', kind: ObjectKind.table, pos: p(0, 0)),
    ];
    expect(
      pinsToVictimRoom(
        const OnObject(suspectId: 's0', objectId: 'o0', negated: false),
        rooms,
        victim,
        obj,
        3,
      ),
      isTrue,
    );
    expect(
      pinsToVictimRoom(
        const OnObject(suspectId: 's0', objectId: 'o1', negated: false),
        rooms,
        victim,
        obj,
        3,
      ),
      isFalse,
    );
  });

  test('guest-target and negated cards are skipped', () {
    expect(
      pins(const SameRow(suspectId: 's0', targetId: 's1', negated: false)),
      isFalse,
    );
    expect(
      pins(const SameRoomAs(suspectId: 's0', targetId: 's1', negated: false)),
      isFalse,
    );
    expect(
      pins(const InLine(suspectId: 's0', index: 2, isCol: true, negated: true)),
      isFalse,
    );
  });

  test('column lines and a victim-target SameRow follow the same rule', () {
    final r = [
      RoomDef(id: 'a', name: 'A', cells: [p(0, 0), p(0, 1), p(0, 2)]),
      RoomDef(id: 'b', name: 'B', cells: [p(1, 0), p(1, 1), p(1, 2)]),
      RoomDef(id: 'c', name: 'C', cells: [p(2, 0), p(2, 1), p(2, 2)]),
    ];
    bool flags(Clue c) => pinsToVictimRoom(c, r, victim, const [], 3);
    const col = InLine(suspectId: 's0', index: 2, isCol: true, negated: false);
    const sameRow = SameRow(
      suspectId: 's0',
      targetId: victimId,
      negated: false,
    );
    expect(flags(col), isFalse);
    expect(flags(sameRow), isTrue);
  });

  test(
    'no shipped positive card pins its guest (100 seeds per difficulty)',
    () {
      for (final d in Difficulty.values) {
        for (var seed = 1; seed <= 100; seed++) {
          final c = generateCase(difficulty: d, seed: seed);
          for (final clue in c.clues) {
            expect(
              pinsToVictimRoom(
                clue,
                c.rooms,
                c.victimPos,
                c.objects,
                c.gridSize,
              ),
              isFalse,
              reason: '$d seed $seed: $clue pins to the victim room',
            );
          }
        }
      }
    },
  );
}
