import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;

import 'package:murdoku/core/item_sets.dart';
import 'package:murdoku/state/providers.dart';
import 'package:murdoku/storage/prefs_repository.dart';

class SettingsController extends Notifier<Settings> {
  @override
  Settings build() => ref.watch(prefsRepositoryProvider).loadSettings();

  void setThemeMode(ThemeMode mode) {
    state = _copy(themeMode: mode);
    _persist();
  }

  void setHaptics(bool enabled) {
    state = _copy(haptics: enabled);
    _persist();
  }

  void setLanguage(LanguageSetting language) {
    state = _copy(language: language);
    _persist();
  }

  void setSkin(SkinSetting skin) {
    state = _copy(skin: skin);
    _persist();
  }

  void setItemSet(ItemSetSetting itemSet) {
    state = _copy(itemSet: itemSet);
    _persist();
  }

  Settings _copy({
    ThemeMode? themeMode,
    bool? haptics,
    LanguageSetting? language,
    SkinSetting? skin,
    ItemSetSetting? itemSet,
  }) => _withItemSet(
    themeMode ?? state.themeMode,
    haptics ?? state.haptics,
    language ?? state.language,
    skin ?? state.skin,
    itemSet,
  );

  /// Copy chain hop 2: resolves the item set (issue 137). Splitting the
  /// nullable fallbacks across hops keeps every member's decision count
  /// inside the CRAP budget without changing semantics (the issue-35
  /// MurderCase precedent).
  Settings _withItemSet(
    ThemeMode themeMode,
    bool haptics,
    LanguageSetting language,
    SkinSetting skin,
    ItemSetSetting? itemSet,
  ) => Settings(
    themeMode: themeMode,
    haptics: haptics,
    language: language,
    skin: skin,
    itemSet: itemSet ?? state.itemSet,
  );

  void _persist() {
    ref.read(prefsRepositoryProvider).saveSettings(state);
  }
}

final settingsControllerProvider =
    NotifierProvider<SettingsController, Settings>(SettingsController.new);
