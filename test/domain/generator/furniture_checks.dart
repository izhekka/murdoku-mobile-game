import 'package:murdoku/domain/models.dart';

/// Issue 128 furniture rules, checked on any board. Returns one line per
/// violation; empty means natural.
List<String> furnitureViolations(
  int g,
  List<RoomDef> rooms,
  List<ObjectDef> objects,
) {
  final out = <String>[];
  final roomAt = {
    for (final r in rooms)
      for (final c in r.cells) c: r.id,
  };
  bool edge(Pos p) => [
    (row: p.row - 1, col: p.col),
    (row: p.row + 1, col: p.col),
    (row: p.row, col: p.col - 1),
    (row: p.row, col: p.col + 1),
  ].any((n) => roomAt[n] != roomAt[p]);
  bool next(Pos a, Pos b) => (a.row - b.row).abs() + (a.col - b.col).abs() == 1;

  final blocking = objects.where((o) => !o.occupiable).toList();
  for (final o in blocking) {
    final cluster = blocking.any(
      (q) => q != o && q.kind == o.kind && next(q.pos, o.pos),
    );
    if (!edge(o.pos) && !cluster) out.add('${o.id} floats at ${o.pos}');
  }
  for (var i = 0; i < g; i++) {
    final row = blocking.where((o) => o.pos.row == i).length;
    final col = blocking.where((o) => o.pos.col == i).length;
    if (g - row < 3) out.add('row $i has ${g - row} free');
    if (g - col < 3) out.add('col $i has ${g - col} free');
  }
  final blocked = {for (final o in blocking) o.pos};
  for (final r in rooms) {
    final items = objects.where((o) => roomAt[o.pos] == r.id).length;
    if (items > r.cells.length * 0.65) out.add('${r.id} holds $items items');
    final open = r.cells.where((c) => !blocked.contains(c)).toList();
    final seen = {open.first};
    var grew = true;
    while (grew) {
      grew = false;
      for (final c in open) {
        if (!seen.contains(c) && seen.any((s) => next(s, c))) {
          seen.add(c);
          grew = true;
        }
      }
    }
    if (seen.length != open.length) out.add('${r.id} free cells split');
  }
  final seats = objects.where((o) => o.occupiable).toList();
  for (final t in objects.where((o) => o.kind == ObjectKind.table)) {
    final n = seats
        .where((s) => next(s.pos, t.pos) && roomAt[s.pos] == roomAt[t.pos])
        .length;
    if (n > 2) out.add('${t.id} has $n seats');
  }
  for (final t in objects.where((o) => o.kind == ObjectKind.table)) {
    if (seats.any((s) => next(s.pos, t.pos))) continue;
    // Unseated is fine when every neighbour cell of the table is taken or
    // outside its room, or its room holds no idle seat.
    final taken = {for (final o in objects) o.pos};
    final room = rooms.firstWhere((r) => r.contains(t.pos));
    final open = room.cells.any((c) => next(c, t.pos) && !taken.contains(c));
    if (!open) continue;
    final idle = seats.any(
      (s) =>
          roomAt[s.pos] == roomAt[t.pos] &&
          !objects.any((o) => o.kind == ObjectKind.table && next(o.pos, s.pos)),
    );
    if (idle) out.add('${t.id} unseated while its room has an idle seat');
  }
  return out;
}

/// Share of cells covered by items, per room.
List<double> roomFills(List<RoomDef> rooms, List<ObjectDef> objects) => [
  for (final r in rooms)
    objects.where((o) => r.contains(o.pos)).length / r.cells.length,
];
