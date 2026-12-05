import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/core/item_sets.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/models.dart';

/// Issue 137: generation draws furniture kinds from the case's item set.
/// The classic list consumes rng identically to the pre-change
/// `ObjectKind.values` path, so the pin fixtures pass untouched.
void main() {
  test('a cozy-generated case contains only cozy-set kinds', () {
    for (final (difficulty, seed) in [
      (Difficulty.standard, 1),
      (Difficulty.easy, 2),
    ]) {
      final c = generateCase(
        difficulty: difficulty,
        seed: seed,
        itemSet: ItemSetSetting.cozy,
      );
      expect(c.itemSet, ItemSetSetting.cozy, reason: '$difficulty $seed');
      final allowed = cozySet.kinds.toSet();
      for (final o in c.objects) {
        expect(
          allowed.contains(o.kind),
          isTrue,
          reason: '${o.kind.name} is not a cozy kind ($difficulty $seed)',
        );
      }
    }
  });

  test('the default generation stays classic and inside the classic list', () {
    final c = generateCase(difficulty: Difficulty.standard, seed: 1);
    expect(c.itemSet, ItemSetSetting.classic);
    final allowed = classicSet.kinds.toSet();
    for (final o in c.objects) {
      expect(allowed.contains(o.kind), isTrue, reason: o.kind.name);
    }
  });
}
