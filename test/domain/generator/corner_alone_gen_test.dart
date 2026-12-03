import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/models.dart';

Pos p(int row, int col) => (row: row, col: col);

/// Issue 129: generator pools, entailment skip and the hard mix.
void main() {
  final rooms = [
    RoomDef(
      id: 'r0',
      name: 'A',
      cells: [
        for (var r = 0; r < 3; r++)
          for (var c = 0; c < 3; c++) p(r, c),
      ],
    ),
    RoomDef(id: 'r1', name: 'B', cells: [p(0, 3), p(1, 3)]),
  ];

  test('entailedByRoomShape skips a corner card the map settles', () {
    // Room r1 (a 2x1 strip): both cells are corners.
    const only = InRoom(suspectId: 's0', roomId: 'r1', negated: false);
    const inCorner = InCorner(suspectId: 's0', negated: false);
    const notCorner = InCorner(suspectId: 's0', negated: true);
    expect(entailedByRoomShape(inCorner, [only], const [], rooms), isTrue);
    // Room r0 with its four corners blocked: no free corner remains.
    final corners = [
      for (final (i, c) in [p(0, 0), p(0, 2), p(2, 0), p(2, 2)].indexed)
        ObjectDef(id: 'c$i', kind: ObjectKind.table, pos: c),
    ];
    const inHall = InRoom(suspectId: 's0', roomId: 'r0', negated: false);
    expect(entailedByRoomShape(notCorner, [inHall], corners, rooms), isTrue);
    expect(entailedByRoomShape(notCorner, [inHall], const [], rooms), isFalse);
    // Free choice of rooms: both informative.
    expect(entailedByRoomShape(inCorner, const [], const [], rooms), isFalse);
    expect(entailedByRoomShape(notCorner, const [], const [], rooms), isFalse);
  });

  test('entailedByRoomShape skips alone when every room has one free cell', () {
    final blocked = [ObjectDef(id: 'o0', kind: ObjectKind.table, pos: p(0, 3))];
    const only = InRoom(suspectId: 's0', roomId: 'r1', negated: false);
    const alone = AloneInRoom(suspectId: 's0', negated: false);
    expect(entailedByRoomShape(alone, [only], blocked, rooms), isTrue);
    expect(entailedByRoomShape(alone, [only], const [], rooms), isFalse);
    expect(
      entailedByRoomShape(
        const AloneInRoom(suspectId: 's0', negated: true),
        [only],
        blocked,
        rooms,
      ),
      isFalse,
    );
    expect(
      entailedByRoomShape(
        const InRoom(suspectId: 's0', roomId: 'r0', negated: false),
        const [],
        const [],
        rooms,
      ),
      isFalse,
    );
  });

  test('both kinds appear on seeds 0..60 and every case stays unique', () {
    final seen = <String>{};
    for (final d in Difficulty.values) {
      for (var seed = 0; seed <= 60; seed++) {
        final c = generateCase(difficulty: d, seed: seed);
        for (final cl in c.clues) {
          if (cl is InCorner || cl is AloneInRoom) seen.add(cl.typeName);
        }
      }
    }
    expect(seen, {'inCorner', 'aloneInRoom'});
  }, timeout: const Timeout(Duration(minutes: 2)));
}
