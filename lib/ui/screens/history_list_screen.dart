import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:murdoku/domain/models.dart';
import 'package:murdoku/l10n/generated/app_localizations.dart';
import 'package:murdoku/state/history_controller.dart';
import 'package:murdoku/storage/prefs_repository.dart' show HistoryEntry;
import 'package:murdoku/ui/widgets/skin_card.dart';

/// One difficulty's played games, newest first (issue 135). Pushed from a
/// Statistics difficulty row; strictly read-only.
class HistoryListScreen extends ConsumerWidget {
  const HistoryListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final games = _gamesOf(context, ref);

    return Scaffold(
      appBar: AppBar(title: Text(_appBarTitle(context))),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (games.isEmpty)
            SkinCard(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(l10n.historyEmpty, textAlign: TextAlign.center),
              ),
            )
          else
            for (final entry in games) _entryCard(context, entry),
        ],
      ),
    );
  }
}

/// The difficulty a route's `:difficulty` segment names; null when unknown
/// (the screen shows the empty card instead of crashing).
Difficulty? _difficultyOf(String? name) {
  for (final d in Difficulty.values) {
    if (d.name == name) return d;
  }
  return null;
}

/// This route's difficulty, or null when the segment names none.
Difficulty? _routeDifficulty(BuildContext context) =>
    _difficultyOf(GoRouterState.of(context).pathParameters['difficulty']);

/// This difficulty's games, newest first.
List<HistoryEntry> _gamesOf(BuildContext context, WidgetRef ref) {
  final difficulty = _routeDifficulty(context);
  if (difficulty == null) return const <HistoryEntry>[];
  final history = ref.watch(historyControllerProvider);
  return (history.byDifficulty[difficulty] ?? const <HistoryEntry>[]).reversed
      .toList();
}

/// The localized difficulty label; empty for an unknown difficulty.
String _appBarTitle(BuildContext context) {
  final difficulty = _routeDifficulty(context);
  if (difficulty == null) return '';
  return _difficultyLabel(AppLocalizations.of(context)!, difficulty);
}

/// One game row: the end date, the status, and the push to the game view.
Widget _entryCard(BuildContext context, HistoryEntry entry) {
  final l10n = AppLocalizations.of(context)!;
  return SkinCard(
    child: ListTile(
      title: Text(_dateLabel(context, entry)),
      subtitle: Text(
        entry.finished ? l10n.historyFinished : l10n.historyNotFinished,
      ),
      onTap: () => context.push('/history/game/${entry.id}'),
    ),
  );
}

/// The local calendar date of the instant the game ended or was left.
String _dateLabel(BuildContext context, HistoryEntry entry) =>
    MaterialLocalizations.of(context)
        .formatMediumDate(DateTime.parse(entry.endedAtUtc).toLocal());

/// The localized difficulty label (the stats/home screens' private switch).
String _difficultyLabel(AppLocalizations l10n, Difficulty d) => switch (d) {
  Difficulty.easy => l10n.difficultyEasy,
  Difficulty.standard => l10n.difficultyStandard,
  Difficulty.hard => l10n.difficultyHard,
};
