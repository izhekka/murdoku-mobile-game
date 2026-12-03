import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/generator/furniture.dart';
import 'package:murdoku/domain/generator/rooms.dart';
import 'package:murdoku/domain/models.dart';

import 'furniture_checks.dart';

/// Issue 128: furniture stands like in a real house.
void main() {
  final fills = <double>[];
  var built = 0;
  var tried = 0;
  var themedSlots = 0;
  var themedHits = 0;
  var unthemedItems = 0;

  test('boards on 0..300 seeds per level obey the furniture rules', () {
    for (final d in Difficulty.values) {
      final g = d.gridSize;
      for (var seed = 0; seed <= 300; seed++) {
        final rng = Random(seed);
        final rooms = generateRooms(
          gridSize: g,
          roomCount: roomCountRange(g).$1,
          rng: rng,
        );
        final named = [
          for (var i = 0; i < rooms.length; i++)
            RoomDef(
              id: rooms[i].id,
              name: roomNamePool[(i * 3 + seed) % roomNamePool.length],
              cells: rooms[i].cells,
            ),
        ];
        final solution = {for (var i = 0; i < g; i++) 's$i': (row: i, col: i)};
        final victim = named.first.cells.firstWhere(
          (c) => !solution.values.contains(c),
        );
        tried++;
        final objects = buildFurniture(d, named, solution, victim, rng);
        if (objects == null) continue;
        built++;
        expect(objects.length, d.objectCount);
        expect(
          objects.any((o) => o.pos == victim),
          isFalse,
          reason: '$d $seed',
        );
        expect(
          {for (final o in objects) o.pos}.length,
          objects.length,
          reason: '$d $seed',
        );
        expect(
          furnitureViolations(g, named, objects),
          isEmpty,
          reason: '$d $seed',
        );
        fills.addAll(roomFills(named, objects));
        for (final r in named) {
          final theme = roomThemes[r.name];
          final inRoom = objects.where(
            (o) => r.contains(o.pos) && !o.occupiable,
          );
          if (theme == null) {
            unthemedItems += inRoom.length;
          } else {
            themedSlots += inRoom.length;
            themedHits += inRoom.where((o) => theme.contains(o.kind)).length;
          }
        }
      }
    }
    // Rejections stay a small minority.
    expect(built, tried, reason: 'no attempt is rejected on these rooms');
    // Themed rooms receive their kinds; unthemed rooms take any kind.
    expect(themedHits, greaterThan(themedSlots ~/ 2));
    expect(unthemedItems, greaterThan(0));
    expect(fills.reduce(max), lessThanOrEqualTo(0.65));
  });

  test('rooms with a theme pool favour its kinds', () {
    expect(roomThemes['Library'], contains(ObjectKind.bookshelf));
    expect(roomThemes['Ballroom'], contains(ObjectKind.piano));
    expect(roomThemes.keys.every(roomNamePool.contains), isTrue);
    // some room names have no pool and fall back to any kind
    expect(roomNamePool.any((n) => !roomThemes.containsKey(n)), isTrue);
  });
}
