@Tags(['raster'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/models.dart';

List<int> _failures(Difficulty d, int last) {
  final failed = <int>[];
  for (var s = 0; s <= last; s++) {
    try {
      generateCase(difficulty: d, seed: s);
    } on StateError {
      failed.add(s);
    }
  }
  return failed;
}

/// Issue 124: bare `generateCase` must not exhaust on any hard seed in the
/// pinned range (compact rooms, ADR 0018, once failed ~1 in 300); easy and
/// standard keep generating over 0..100.
void main() {
  // Issue #98: a 9×9 hard case takes about 0.8 s, so the 7×7-era 301-seed
  // leg is pinned at seeds 0..150 — the ≥150-seed convergence evidence
  // lives in the issue's sweep tool. Five minutes leave room for a loaded
  // machine.
  test('bare generateCase succeeds on every hard seed 0..150', () {
    expect(_failures(Difficulty.hard, 150), isEmpty);
  }, timeout: const Timeout(Duration(minutes: 5)));

  for (final d in [Difficulty.easy, Difficulty.standard]) {
    test('bare generateCase succeeds on $d seeds 0..100', () {
      expect(_failures(d, 100), isEmpty);
    }, timeout: const Timeout(Duration(minutes: 3)));
  }
}
