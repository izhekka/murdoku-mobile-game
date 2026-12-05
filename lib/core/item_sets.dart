import 'package:murdoku/domain/models.dart';

/// The switchable item-art set (issue 137): [classic] is the tinted
/// game-icons.net set, [cozy] the full-color Mallowmouse Cozy Town pack.
/// The setting selects the set for NEWLY generated cases; every case
/// keeps its own set for its whole life (`MurderCase.itemSet`).
enum ItemSetSetting { classic, cozy }

/// One set's catalog record (issue 137): the ordered kind list generation
/// draws from, the render tint flag, the asset folder under `assets/items/`
/// and the arb label key of the set's Settings label.
typedef ItemSetInfo = ({
  List<ObjectKind> kinds,
  bool tintable,
  String assetDir,
  String labelKey,
});

/// Classic's list MUST stay the pre-change enum order — the generator's rng
/// draw order in `_steps` (and with it the easy/standard pin fixtures)
/// depends on it exactly (issue 137).
const ItemSetInfo classicSet = (
  kinds: [
    ObjectKind.piano,
    ObjectKind.plant,
    ObjectKind.armor,
    ObjectKind.chest,
    ObjectKind.clock,
    ObjectKind.globe,
    ObjectKind.portrait,
    ObjectKind.fireplace,
    ObjectKind.table,
    ObjectKind.chair,
    ObjectKind.flowers,
    ObjectKind.sofa,
    ObjectKind.bookshelf,
    ObjectKind.lamp,
  ],
  tintable: true,
  assetDir: 'classic',
  labelKey: 'itemSetClassic',
);

/// Cozy substitutes the four pack kinds into the vacated slots (issue 137);
/// the pack art renders full color — no ink tint.
const ItemSetInfo cozySet = (
  kinds: [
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
  ],
  tintable: false,
  assetDir: 'cozy',
  labelKey: 'itemSetCozy',
);

ItemSetInfo itemSetInfo(ItemSetSetting setting) => switch (setting) {
  ItemSetSetting.classic => classicSet,
  ItemSetSetting.cozy => cozySet,
};

extension ItemSetX on ItemSetSetting {
  /// Tolerant storage parse (issue 137): absent or unknown names — legacy
  /// payloads and corrupted entries — degrade to classic, never throw.
  static ItemSetSetting fromName(String? name) => ItemSetSetting.values
      .firstWhere((s) => s.name == name, orElse: () => ItemSetSetting.classic);
}
