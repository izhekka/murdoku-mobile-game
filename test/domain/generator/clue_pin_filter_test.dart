import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/models.dart';

/// Issue 125: a guest never holds two cards that name a cell outright.
void main() {
  InLine line(String s, bool col, {bool neg = false}) =>
      InLine(suspectId: s, index: 1, isCol: col, negated: neg);
  SameRow row(String s, String t) =>
      SameRow(suspectId: s, targetId: t, negated: false);
  SameCol col(String s, String t) =>
      SameCol(suspectId: s, targetId: t, negated: false);

  test('InLine row + col of one guest is banned', () {
    expect(hasPinningPair([line('s0', false), line('s0', true)]), isTrue);
  });

  test('SameRow + SameCol to the same target is banned', () {
    expect(hasPinningPair([row('s0', 's1'), col('s0', 's1')]), isTrue);
  });

  test('other mixes stay allowed', () {
    expect(hasPinningPair([line('s0', false), line('s1', true)]), isFalse);
    expect(hasPinningPair([row('s0', 's1'), col('s0', 's2')]), isFalse);
    expect(hasPinningPair([row('s0', 's1'), col('s2', 's1')]), isFalse);
    expect(hasPinningPair([line('s0', false), line('s0', false)]), isFalse);
    expect(
      hasPinningPair([line('s0', false), line('s0', true, neg: true)]),
      isFalse,
    );
  });

  test('generated cases carry no pinning pair', () {
    for (final d in Difficulty.values) {
      for (var seed = 1; seed <= 20; seed++) {
        final c = generateCase(difficulty: d, seed: seed);
        expect(hasPinningPair(c.clues), isFalse, reason: '$d $seed');
      }
    }
  });
}
