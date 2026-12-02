import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/models.dart';

/// Issue 125: groupable kinds stand side by side in one room.
void main() {
  test('groupable kinds form one adjacent same-room run', () {
    var runs = 0;
    var misses = 0;
    for (final d in Difficulty.values) {
      for (var seed = 1; seed <= 20; seed++) {
        final c = generateCase(difficulty: d, seed: seed);
        for (final kind in ObjectKind.values.where((k) => k.canGroup)) {
          final cells = [
            for (final o in c.objects)
              if (o.kind == kind) o.pos,
          ];
          if (cells.length < 2) continue;
          final room = roomOf(c.rooms, cells.first);
          final connected = {cells.first};
          var grew = true;
          while (grew) {
            grew = false;
            for (final p in cells) {
              if (connected.contains(p)) continue;
              if (connected.any(
                (q) => (p.row - q.row).abs() + (p.col - q.col).abs() == 1,
              )) {
                connected.add(p);
                grew = true;
              }
            }
          }
          if (connected.length == cells.length &&
              cells.every((p) => roomOf(c.rooms, p) == room)) {
            runs++;
          } else {
            misses++;
          }
        }
      }
    }
    // _placeGroup falls back to spreading only when no room holds a long
    // enough connected free run; every other multi-copy groupable kind must
    // form a run, so misses stay a small minority.
    expect(misses, lessThan(runs ~/ 4));
    expect(runs, greaterThan(30));
  });
}
