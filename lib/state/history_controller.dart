import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:murdoku/domain/models.dart';
import 'package:murdoku/state/clock.dart';
import 'package:murdoku/state/providers.dart';
import 'package:murdoku/storage/prefs_repository.dart';

/// The per-difficulty cap (issue 135): shared_preferences keeps every key
/// in memory and loads them at launch, so the history stops at the latest
/// 50 games per difficulty — at most about 420 KB.
const int historyCapPerDifficulty = 50;

/// Owns the persisted [GameHistory] (issue 135), the same pattern as
/// [StatsController]: built from prefs, written through the repository.
class HistoryController extends Notifier<GameHistory> {
  @override
  GameHistory build() => ref.watch(prefsRepositoryProvider).loadHistory();

  /// Archives one game (ADR 0022): assigns one more than the highest id
  /// stored so far across all difficulties, stamps the time from
  /// [clockProvider], appends, trims this difficulty to the latest 50,
  /// saves and updates the state.
  void record({
    required Difficulty difficulty,
    required bool finished,
    required SavedGame game,
  }) {
    final repo = ref.read(prefsRepositoryProvider);
    final history = repo.loadHistory();
    final entry = HistoryEntry(
      id: history.maxId + 1,
      endedAtUtc: ref.read(clockProvider)().toIso8601String(),
      finished: finished,
      game: game,
    );
    // A fresh mutable copy: loaded (and empty) histories may be const.
    final pools = <Difficulty, List<HistoryEntry>>{
      for (final e in history.byDifficulty.entries) e.key: List.of(e.value),
    };
    final list = [...(pools[difficulty] ?? const <HistoryEntry>[]), entry];
    if (list.length > historyCapPerDifficulty) {
      list.removeRange(0, list.length - historyCapPerDifficulty);
    }
    pools[difficulty] = list;
    final updated = GameHistory(byDifficulty: pools);
    unawaited(repo.saveHistory(updated));
    state = updated;
  }

  /// One difficulty's games, newest first.
  List<HistoryEntry> gamesFor(Difficulty difficulty) =>
      (state.byDifficulty[difficulty] ?? const <HistoryEntry>[]).reversed
          .toList();
}

final historyControllerProvider =
    NotifierProvider<HistoryController, GameHistory>(HistoryController.new);
