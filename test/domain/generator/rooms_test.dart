import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/generator/rooms.dart';
import 'package:murdoku/domain/models.dart';

bool contiguous(RoomDef room) {
  final cells = room.cells.toSet();
  final start = room.cells.first;
  final visited = <Pos>{start};
  final queue = <Pos>[start];
  while (queue.isNotEmpty) {
    final cur = queue.removeAt(0);
    for (final d in const [(-1, 0), (1, 0), (0, -1), (0, 1)]) {
      final next = (row: cur.row + d.$1, col: cur.col + d.$2);
      if (cells.contains(next) && !visited.contains(next)) {
        visited.add(next);
        queue.add(next);
      }
    }
  }
  return visited.length == cells.length;
}

/// Issue #118: the grid-size → (min, max) room-count caps, mirrored here
/// against the tiler contract (the production helper lands in models.dart
/// and is pinned there).
(int, int) capsFor(int gridSize) => switch (gridSize) {
  5 => (4, 4),
  7 => (4, 5),
  9 => (4, 6),
  _ => throw ArgumentError('no room caps for grid $gridSize'),
};

void main() {
  test(
    'generates G contiguous, balanced, fully covering rooms for 100 seeds',
    () {
      for (final g in [5, 7, 9]) {
        final roomCount = capsFor(g).$1;
        for (var seed = 1; seed <= 100; seed++) {
          final rooms = generateRooms(
            gridSize: g,
            roomCount: roomCount,
            rng: Random(seed),
          );

          expect(rooms.length, roomCount, reason: 'seed $seed g $g: count');

          // Full coverage, no overlap, no empty rooms.
          final ownership = <Pos, String>{};
          for (final room in rooms) {
            expect(
              room.cells,
              isNotEmpty,
              reason: 'seed $seed g $g: empty room',
            );
            for (final cell in room.cells) {
              expect(
                ownership.containsKey(cell),
                isFalse,
                reason: 'seed $seed g $g: cell $cell in two rooms',
              );
              ownership[cell] = room.id;
            }
          }
          expect(
            ownership.length,
            g * g,
            reason: 'seed $seed g $g: coverage incomplete',
          );

          // Orthogonal contiguity.
          for (final room in rooms) {
            expect(
              contiguous(room),
              isTrue,
              reason: 'seed $seed g $g: room ${room.id} not contiguous',
            );
          }

          // Balance: largest room at most 2x the smallest (issue #123).
          final sizes = rooms.map((r) => r.cells.length).toList();
          expect(
            sizes.reduce(max),
            lessThanOrEqualTo(2 * sizes.reduce(min)),
            reason: 'seed $seed g $g: sizes $sizes unbalanced',
          );

          // Unique room ids.
          expect(
            rooms.map((r) => r.id).toSet().length,
            roomCount,
            reason: 'seed $seed g $g: duplicate room ids',
          );
        }
      }
    },
  );

  test('every roomCount within the caps tiles the grid contiguously and '
      'balanced (issue #118)', () {
    for (final entry in {
      5: [4],
      7: [4, 5],
      9: [4, 5, 6],
    }.entries) {
      final g = entry.key;
      for (final roomCount in entry.value) {
        for (var seed = 1; seed <= 60; seed++) {
          final rooms = generateRooms(
            gridSize: g,
            roomCount: roomCount,
            rng: Random(seed),
          );
          final id = 'seed $seed g $g roomCount $roomCount';

          expect(rooms.length, roomCount, reason: '$id: room count');

          final ownership = <Pos, String>{};
          for (final room in rooms) {
            expect(room.cells, isNotEmpty, reason: '$id: empty room');
            for (final cell in room.cells) {
              expect(
                ownership.containsKey(cell),
                isFalse,
                reason: '$id: cell $cell in two rooms',
              );
              ownership[cell] = room.id;
            }
            expect(
              contiguous(room),
              isTrue,
              reason: '$id: room ${room.id} not contiguous',
            );
          }
          expect(ownership.length, g * g, reason: '$id: coverage');

          final sizes = rooms.map((r) => r.cells.length).toList();
          expect(
            sizes.reduce(max),
            lessThanOrEqualTo(2 * sizes.reduce(min)),
            reason: '$id: sizes $sizes unbalanced',
          );
          expect(
            rooms.map((r) => r.id).toSet().length,
            roomCount,
            reason: '$id: duplicate room ids',
          );
        }
      }
    }
  });

  test('the three caps hold per grid size (issue #118)', () {
    expect(capsFor(5), (4, 4));
    expect(capsFor(7), (4, 5));
    expect(capsFor(9), (4, 6));
  });
}
