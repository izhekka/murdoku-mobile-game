@Tags(['raster'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/models.dart';

import 'furniture_checks.dart';

/// Issue 128 acceptance on shipped cases: seeds 0..150 per level obey the
/// furniture rules (wall-hugging, row/column guard, connected rooms, fill
/// cap, seated tables; issue #98 pins every generator battery leg at
/// 0..150 — a 9×9 hard case takes about 0.8 s).
void main() {
  for (final d in Difficulty.values) {
    test(
      'generated $d cases 0..150 keep furniture natural',
      () {
        var maxFill = 0.0;
        for (var seed = 0; seed <= 150; seed++) {
          final MurderCase c;
          try {
            c = generateCase(difficulty: d, seed: seed);
          } on StateError {
            if (d != Difficulty.hard) rethrow;
            continue; // hard exhausts are covered by hard_seed_sweep_test
          }
          expect(
            furnitureViolations(d.gridSize, c.rooms, c.objects),
            isEmpty,
            reason: '$d $seed',
          );
          for (final f in roomFills(c.rooms, c.objects)) {
            if (f > maxFill) maxFill = f;
          }
        }
        expect(maxFill, lessThanOrEqualTo(0.65));
      },
      // Issue #98: a 9×9 hard case takes about 0.8 s, so the hard leg runs
      // 0..150 (≈120 s); the five minutes leave room for a loaded machine.
      timeout: Timeout(Duration(minutes: d == Difficulty.hard ? 5 : 3)),
    );
  }
}
