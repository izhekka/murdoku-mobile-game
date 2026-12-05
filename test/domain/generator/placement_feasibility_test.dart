import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/generator/rooms.dart';
import 'package:murdoku/domain/models.dart';

Pos _p(int row, int col) => (row: row, col: col);

RoomDef _room(String id, List<Pos> cells) =>
    RoomDef(id: id, name: id, cells: cells);

String _roomOf(List<RoomDef> rooms, Pos cell) =>
    rooms.firstWhere((r) => r.contains(cell)).id;

/// The exhaustive reference for [placementFeasible]: every way to give each
/// row a column of its own — exactly the tree `_RandomizedPlacement` walks —
/// true when some way puts exactly one guest in the victim's room.
bool _exhaustive(int g, List<RoomDef> rooms, String victimRoomId) {
  final cols = List<int>.filled(g, -1);
  var found = false;
  void walk(int row) {
    if (found) return;
    if (row == g) {
      final inside = [
        for (var r = 0; r < g; r++)
          if (_roomOf(rooms, _p(r, cols[r])) == victimRoomId) r,
      ];
      if (inside.length == 1) found = true;
      return;
    }
    for (var col = 0; col < g; col++) {
      if (cols.sublist(0, row).contains(col)) continue;
      cols[row] = col;
      walk(row + 1);
    }
  }

  walk(0);
  return found;
}

/// Issue #98: the placement search is refused up front when no assignment
/// can give the victim's room exactly one guest. Proving that by search
/// walked up to 8! dead nodes at 9×9, about 200 ms per dropped attempt and
/// most of a hard case's generation time.
void main() {
  group('placementFeasible', () {
    test('a one-line room is feasible', () {
      final rooms = [
        _room('a', [_p(0, 0), _p(0, 1), _p(0, 2)]),
        _room('b', [_p(1, 0), _p(1, 1), _p(1, 2)]),
        _room('c', [_p(2, 0), _p(2, 1), _p(2, 2)]),
      ];
      expect(placementFeasible(3, rooms, 'a'), isTrue);
      expect(placementFeasible(3, rooms, 'b'), isTrue);
    });

    test('two whole lines are infeasible', () {
      // Two rows: both rows must seat their guest, and every cell of both
      // lies in the room.
      final rows = [
        _room('a', [
          for (var c = 0; c < 3; c++) _p(0, c),
          for (var c = 0; c < 3; c++) _p(1, c),
        ]),
        _room('b', [_p(2, 0), _p(2, 1), _p(2, 2)]),
      ];
      expect(placementFeasible(3, rows, 'a'), isFalse);
      // Two columns.
      final cols = [
        _room('a', [
          for (var r = 0; r < 3; r++) _p(r, 0),
          for (var r = 0; r < 3; r++) _p(r, 1),
        ]),
        _room('b', [_p(0, 2), _p(1, 2), _p(2, 2)]),
      ];
      expect(placementFeasible(3, cols, 'a'), isFalse);
    });

    test(
      'a full row meeting a full column is feasible: one guest, the corner',
      () {
        // The row's guest and the column's guest are the same guest at (0, 0).
        final ell = [
          _room('a', [_p(0, 0), _p(0, 1), _p(0, 2), _p(1, 0), _p(2, 0)]),
          _room('b', [_p(1, 1), _p(1, 2), _p(2, 1), _p(2, 2)]),
        ];
        expect(placementFeasible(3, ell, 'a'), isTrue);
      },
    );

    test('a block room that leaves the others a pairing is feasible', () {
      final rooms = [
        _room('a', [_p(1, 1), _p(1, 2), _p(2, 1), _p(2, 2)]),
        _room('b', [_p(0, 0), _p(0, 1), _p(0, 2), _p(1, 0), _p(2, 0)]),
      ];
      // Row 1 takes (1, 2), row 2 must then take (2, 0), row 0 is free.
      expect(placementFeasible(3, rooms, 'a'), isTrue);
    });

    test('matches the exhaustive row-by-row search', () {
      for (var seed = 0; seed < 40; seed++) {
        final rooms = generateRooms(
          gridSize: 5,
          roomCount: 4,
          rng: Random(seed),
        );
        for (final room in rooms) {
          expect(
            placementFeasible(5, rooms, room.id),
            _exhaustive(5, rooms, room.id),
            reason: '5x5 seed $seed, victim room ${room.id}',
          );
        }
      }
      for (var seed = 0; seed < 10; seed++) {
        final rooms = generateRooms(
          gridSize: 7,
          roomCount: 4 + seed % 2,
          rng: Random(seed),
        );
        for (final room in rooms) {
          expect(
            placementFeasible(7, rooms, room.id),
            _exhaustive(7, rooms, room.id),
            reason: '7x7 seed $seed, victim room ${room.id}',
          );
        }
      }
    });

    test('a 9x9 two-row hall is refused, the rooms beside it are not', () {
      // The 9×9 shape that cost the most: a two-row hall swallows both
      // rows' guests, so the search exhausted 8! dead nodes to say no.
      final rooms = [
        _room('hall', [
          for (var r = 0; r < 2; r++)
            for (var c = 0; c < 9; c++) _p(r, c),
        ]),
        _room('west', [
          for (var r = 2; r < 9; r++)
            for (var c = 0; c < 3; c++) _p(r, c),
        ]),
        _room('middle', [
          for (var r = 2; r < 9; r++)
            for (var c = 3; c < 6; c++) _p(r, c),
        ]),
        _room('east', [
          for (var r = 2; r < 9; r++)
            for (var c = 6; c < 9; c++) _p(r, c),
        ]),
      ];
      expect(placementFeasible(9, rooms, 'hall'), isFalse);
      for (final room in rooms.skip(1)) {
        expect(placementFeasible(9, rooms, room.id), isTrue);
      }
    });
  });
}
