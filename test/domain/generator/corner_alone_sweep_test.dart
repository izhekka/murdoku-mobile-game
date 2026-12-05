@Tags(['raster'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/models.dart';
import 'package:murdoku/domain/solver.dart';

/// Issue 129: over seeds 0..150 per level (issue #98 pins every generator
/// battery leg at 0..150 — a 9×9 hard case takes about 0.8 s) both new kinds
/// ship on every level that can carry them, and every case keeps exactly one
/// solution.
void main() {
  for (final d in Difficulty.values) {
    test('$d seeds 0..150 ship corner and alone cards, all unique', () {
      final seen = <String>{};
      for (var seed = 0; seed <= 150; seed++) {
        final MurderCase c;
        try {
          c = generateCase(difficulty: d, seed: seed);
        } on StateError {
          continue; // bare exhaust; recovery is pinned elsewhere
        }
        for (final cl in c.clues) {
          if (cl is InCorner || cl is AloneInRoom) seen.add(cl.typeName);
        }
        expect(
          countSolutions(
            gridSize: c.gridSize,
            rooms: c.rooms,
            clues: c.clues,
            suspectIds: [for (final s in c.suspects) s.id],
            victimPos: c.victimPos,
            objects: c.objects,
          ),
          1,
          reason: '$d seed $seed',
        );
      }
      expect(seen, contains('inCorner'));
      if (d != Difficulty.easy) expect(seen, contains('aloneInRoom'));
    }, timeout: const Timeout(Duration(minutes: 4)));
  }
}
