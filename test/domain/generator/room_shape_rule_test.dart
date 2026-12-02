import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/generator/rooms.dart';
import 'package:murdoku/domain/models.dart';

/// Issue #123: compact rooms ("2x2 rule with one bump", ADR 0018).
List<Pos> shape(List<String> rows) => [
  for (var r = 0; r < rows.length; r++)
    for (var c = 0; c < rows[r].length; c++)
      if (rows[r][c] == 'x') (row: r, col: c),
];

bool connected(List<Pos> cells) {
  final set = cells.toSet();
  final seen = <Pos>{cells.first};
  final queue = [cells.first];
  while (queue.isNotEmpty) {
    final p = queue.removeLast();
    for (final d in const [(-1, 0), (1, 0), (0, -1), (0, 1)]) {
      final n = (row: p.row + d.$1, col: p.col + d.$2);
      if (set.contains(n) && seen.add(n)) queue.add(n);
    }
  }
  return seen.length == set.length;
}

const _counts = {
  5: [4],
  7: [4, 5],
  9: [4, 5, 6],
};

void main() {
  test('shape rule fixtures', () {
    expect(passesShapeRule(shape(['xx.', 'xxx'])), isTrue);
    expect(passesShapeRule(shape(['xx..', 'xxxx'])), isFalse);
    expect(passesShapeRule(shape(['xxxxx'])), isFalse);
    expect(passesShapeRule(shape(['xx.', '.xx'])), isFalse);
    expect(passesShapeRule(shape(['xx', 'xx'])), isTrue);
    expect(passesShapeRule(shape(['xxx', 'xxx', 'xxx'])), isTrue);
  });

  test('discouraged shapes are pure L and T, not notched rectangles', () {
    expect(isDiscouragedShape(shape(['xx', 'xx'])), isFalse);
    expect(isDiscouragedShape(shape(['xx.', 'xxx'])), isFalse);
    expect(isDiscouragedShape(shape(['xxx', 'xxx', 'xx.', 'xx.'])), isTrue);
    expect(isDiscouragedShape(shape(['xxxx', 'xxxx', '.xx.', '.xx.'])), isTrue);
  });

  test('seeds 1-100: shape rule, tiling, connectivity, 2x ratio, caps', () {
    var discouraged = 0;
    var total = 0;
    for (final e in _counts.entries) {
      for (final k in e.value) {
        for (var seed = 1; seed <= 100; seed++) {
          final id = 'g${e.key} k$k seed $seed';
          final rooms = generateRooms(
            gridSize: e.key,
            roomCount: k,
            rng: Random(seed),
          );
          expect(rooms.map((r) => r.id), [for (var i = 0; i < k; i++) 'r$i']);
          final all = rooms.expand((r) => r.cells).toList();
          expect(all.toSet().length, e.key * e.key, reason: '$id tiling');
          expect(all.length, e.key * e.key, reason: '$id overlap');
          for (final r in rooms) {
            expect(connected(r.cells), isTrue, reason: '$id ${r.id} link');
            expect(passesShapeRule(r.cells), isTrue, reason: '$id ${r.id}');
          }
          final sizes = rooms.map((r) => r.cells.length);
          expect(
            sizes.reduce(max),
            lessThanOrEqualTo(2 * sizes.reduce(min)),
            reason: '$id sizes $sizes',
          );
          total++;
          if (rooms.any((r) => isDiscouragedShape(r.cells))) discouraged++;
        }
      }
    }
    // Discouraged, never banned: rarer than half the boards.
    expect(discouraged, lessThan(total ~/ 2));
  });

  test('pure L/T layouts still occur (soft preference, not a ban)', () {
    var seen = 0;
    for (var seed = 1; seed <= 100; seed++) {
      final rooms = generateRooms(gridSize: 5, roomCount: 4, rng: Random(seed));
      if (rooms.any((r) => isDiscouragedShape(r.cells))) seen++;
    }
    expect(seen, greaterThan(0));
  });
}
