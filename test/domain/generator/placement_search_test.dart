import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/generator/rooms.dart';
import 'package:murdoku/domain/models.dart';

/// Issue #98: a hard 9×9 placement draws the victim room's guest first and
/// fills the rows in around it. Searched in row order, a run of rows that
/// missed the room was walked down to its failed leaf again and again —
/// hundreds of nodes per layout.
void main() {
  test('a 9×9 placement with the guest first walks a few nodes per layout', () {
    final rng = Random(98);
    final layouts = _layouts(120, rng);
    expect(layouts.length, greaterThan(40));
    var most = 0;
    for (final (rooms, victimRoomId) in layouts) {
      final found = searchPlacement(
        g: 9,
        rooms: rooms,
        victimRoomId: victimRoomId,
        rng: rng,
        murdererFirst: true,
      );
      expect(found.solution, isNotNull);
      expect(_isHardPlacement(rooms, victimRoomId, found.solution!), isTrue);
      if (found.nodes > most) most = found.nodes;
    }
    expect(most, lessThan(40), reason: 'the widest search walked $most nodes');
  });

  test('in row order the same layouts walk far more nodes', () {
    final layouts = _layouts(120, Random(98));
    var plain = 0;
    var ruled = 0;
    for (final (rooms, victimRoomId) in layouts) {
      plain += searchPlacement(
        g: 9,
        rooms: rooms,
        victimRoomId: victimRoomId,
        rng: Random(1),
      ).nodes;
      ruled += searchPlacement(
        g: 9,
        rooms: rooms,
        victimRoomId: victimRoomId,
        rng: Random(1),
        murdererFirst: true,
      ).nodes;
    }
    expect(plain, greaterThan(ruled * 5));
  });

  test('the plain search easy and standard run still finds its placements', () {
    // 5×5 with every room covered: no guest-first order, a solution each time.
    final rng = Random(7);
    for (var i = 0; i < 20; i++) {
      final rooms = generateRooms(gridSize: 5, roomCount: 4, rng: rng);
      final victimRoom = rooms[rng.nextInt(rooms.length)];
      final found = searchPlacement(
        g: 5,
        rooms: rooms,
        victimRoomId: victimRoom.id,
        coverAllRooms: true,
        rng: rng,
      );
      expect(found.solution, isNotNull, reason: 'layout $i');
    }
  });
}

/// Feasible 9×9 layouts with a drawn victim room, the way the factory draws
/// them (room count 4–6, then the victim's room).
List<(List<RoomDef>, String)> _layouts(int count, Random rng) {
  final out = <(List<RoomDef>, String)>[];
  for (var i = 0; i < count; i++) {
    final rooms = generateRooms(
      gridSize: 9,
      roomCount: 4 + rng.nextInt(3),
      rng: rng,
    );
    final victimRoomId = rooms[rng.nextInt(rooms.length)].id;
    if (placementFeasible(9, rooms, victimRoomId)) {
      out.add((rooms, victimRoomId));
    }
  }
  return out;
}

/// One guest per row and column, every guest inside a room, and exactly one
/// guest in the victim's room.
bool _isHardPlacement(
  List<RoomDef> rooms,
  String victimRoomId,
  Map<String, Pos> s,
) {
  final cells = s.values.toList();
  if (cells.length != 9) return false;
  if (cells.map((c) => c.col).toSet().length != 9) return false;
  if (cells.any((c) => roomOf(rooms, c) == null)) return false;
  return cells.where((c) => roomOf(rooms, c) == victimRoomId).length == 1;
}
