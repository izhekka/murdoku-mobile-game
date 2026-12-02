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

/// Issue 124: bare `generateCase` must not exhaust on any hard seed 0..300
/// (compact rooms, ADR 0018, once failed ~1 in 300); easy and standard keep
/// generating over 0..100.
void main() {
  test('bare generateCase succeeds on every hard seed 0..300', () {
    expect(_failures(Difficulty.hard, 300), isEmpty);
  }, timeout: const Timeout(Duration(minutes: 3)));

  for (final d in [Difficulty.easy, Difficulty.standard]) {
    test('bare generateCase succeeds on $d seeds 0..100', () {
      expect(_failures(d, 100), isEmpty);
    }, timeout: const Timeout(Duration(minutes: 3)));
  }
}
