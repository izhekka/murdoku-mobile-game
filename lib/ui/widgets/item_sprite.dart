import 'package:material_ui/material_ui.dart';

import 'package:murdoku/core/item_sets.dart';
import 'package:murdoku/core/skins.dart';

import 'package:murdoku/domain/models.dart';

/// The fallback Material icon per item kind (table-driven, issue 35).
final _objectIcons = <ObjectKind, IconData>{
  ObjectKind.piano: Icons.piano,
  ObjectKind.plant: Icons.local_florist,
  ObjectKind.armor: Icons.shield,
  ObjectKind.chest: Icons.inventory_2,
  ObjectKind.clock: Icons.schedule,
  ObjectKind.globe: Icons.public,
  ObjectKind.portrait: Icons.portrait,
  ObjectKind.fireplace: Icons.local_fire_department,
  ObjectKind.table: Icons.table_restaurant,
  ObjectKind.chair: Icons.chair,
  ObjectKind.flowers: Icons.local_florist,
  ObjectKind.sofa: Icons.weekend,
  ObjectKind.bookshelf: Icons.shelves,
  ObjectKind.lamp: Icons.light,

  // Issue 137: the cozy-set substitutes (fallback for a missing asset).
  ObjectKind.bed: Icons.bed,
  ObjectKind.mirror: Icons.bathroom,
  ObjectKind.wardrobe: Icons.checkroom,
  ObjectKind.candelabrum: Icons.light_mode,
};

IconData objectIcon(ObjectKind kind) => _objectIcons[kind]!;

/// Asset path for an item kind's sprite under its set's folder (issue 137).
/// The default set is classic, so bare call sites keep the pre-137 path.
String itemAssetPath(
  ObjectKind kind, [
  ItemSetSetting itemSet = ItemSetSetting.classic,
]) => 'assets/items/${itemSetInfo(itemSet).assetDir}/${kind.name}.png';

/// Exposes the active case's item set (issue 137) to the [ItemSprite]s
/// below it: the game screen, the history screen and the legend sheet
/// provide it from `murderCase.itemSet`, so a case always renders its own
/// set's art whatever the global setting says now. No scope (bare test
/// harnesses) falls back to classic.
class ItemSetScope extends InheritedWidget {
  const ItemSetScope({super.key, required this.itemSet, required super.child});

  final ItemSetSetting itemSet;

  /// Null when no scope is above; callers keep the classic rendering.
  static ItemSetSetting? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ItemSetScope>()?.itemSet;

  @override
  bool updateShouldNotify(ItemSetScope oldWidget) =>
      itemSet != oldWidget.itemSet;
}

/// Renders an item's generated sprite; falls back to a styled Material icon
/// when the asset is missing (e.g. assets stripped from a test context).
class ItemSprite extends StatelessWidget {
  const ItemSprite({
    super.key,
    required this.kind,
    this.size = 20,
    this.opacity = 1.0,
  });

  final ObjectKind kind;
  final double size;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tint = _tintOf(context, scheme);
    final icon = Icon(
      objectIcon(kind),
      size: size,
      color: scheme.onSurface.withValues(alpha: 0.7 * opacity),
    );
    return Opacity(
      opacity: opacity,
      child: Image.asset(
        itemAssetPath(kind, _setOf(context)),
        width: size * 1.35,
        height: size * 1.35,
        color: tint,
        colorBlendMode: tint == null ? null : BlendMode.srcATop,
        errorBuilder: (_, _, _) => icon,
      ),
    );
  }
}

/// The case's item set above [context]; classic without a scope (bare test
/// harnesses) keeps the pre-137 rendering (issue 137).
ItemSetSetting _setOf(BuildContext context) =>
    ItemSetScope.maybeOf(context) ?? ItemSetSetting.classic;

/// The sprite ink for the resolved set, or null when it renders full color
/// (issue 137). Issue 100 (T1): the tintable classic art recolors to the
/// skin's sprite ink at render — srcATop paints the ink strictly inside
/// the art's own alpha, so the silhouette is an opaque spriteInk core with
/// the antialiased edge alpha preserved; the assets stay untouched.
/// Sprites without a SkinScope keep the classic scheme ink. Sets with
/// `tintable: false` (cozy) render untouched full color.
Color? _tintOf(BuildContext context, ColorScheme scheme) {
  if (!itemSetInfo(_setOf(context)).tintable) return null;
  return SkinScope.maybeOf(context)?.spriteInk ?? scheme.onSurface;
}
