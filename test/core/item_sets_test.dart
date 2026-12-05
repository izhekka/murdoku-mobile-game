import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/core/item_sets.dart';
import 'package:murdoku/domain/models.dart';

/// Issue 137: the per-set catalog. Classic's ordered kind list pins the
/// pre-change enum order — the generator's rng draw order (and with it the
/// easy/standard pin fixtures) depends on it exactly.
void main() {
  test('classic kinds equal the pre-change enum order (pin guard)', () {
    expect(classicSet.kinds, ObjectKind.values.sublist(0, 14));
  });

  test('cozy kinds substitute the four pack kinds in the vacated slots', () {
    expect(cozySet.kinds, [
      ObjectKind.bed,
      ObjectKind.plant,
      ObjectKind.mirror,
      ObjectKind.wardrobe,
      ObjectKind.clock,
      ObjectKind.candelabrum,
      ObjectKind.portrait,
      ObjectKind.fireplace,
      ObjectKind.table,
      ObjectKind.chair,
      ObjectKind.flowers,
      ObjectKind.sofa,
      ObjectKind.bookshelf,
      ObjectKind.lamp,
    ]);
  });

  test('classic is tintable, cozy renders full color', () {
    expect(classicSet.tintable, isTrue);
    expect(cozySet.tintable, isFalse);
  });

  test('asset dirs and arb label keys follow the per-set folders', () {
    expect(classicSet.assetDir, 'classic');
    expect(cozySet.assetDir, 'cozy');
    expect(classicSet.labelKey, 'itemSetClassic');
    expect(cozySet.labelKey, 'itemSetCozy');
  });

  test('itemSetInfo resolves each setting', () {
    expect(itemSetInfo(ItemSetSetting.classic), same(classicSet));
    expect(itemSetInfo(ItemSetSetting.cozy), same(cozySet));
  });

  test('fromName tolerates absent and unknown names (legacy default)', () {
    expect(ItemSetX.fromName(null), ItemSetSetting.classic);
    expect(ItemSetX.fromName(''), ItemSetSetting.classic);
    expect(ItemSetX.fromName('nope'), ItemSetSetting.classic);
    expect(ItemSetX.fromName('classic'), ItemSetSetting.classic);
    expect(ItemSetX.fromName('cozy'), ItemSetSetting.cozy);
  });
}
