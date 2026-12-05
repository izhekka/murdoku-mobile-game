import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/models.dart';
import 'package:murdoku/state/clock.dart';
import 'package:murdoku/state/history_controller.dart';
import 'package:murdoku/state/providers.dart';
import 'package:murdoku/storage/prefs_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The pinned clock the test container overrides [clockProvider] with.
final pinnedNow = DateTime.utc(2026, 12, 5, 10, 30);

SavedGame fixtureGame(Difficulty difficulty) => SavedGame(
  murderCase: generateCase(difficulty: difficulty, seed: 3),
  isDaily: false,
  dailyDate: '',
  board: BoardSnapshot(
    placed: {},
    xMarks: {},
    elapsed: Duration.zero,
    hintsUsed: 0,
    wrongAccusations: 0,
    eliminatedSuspects: {},
    notes: {},
  ),
);

Future<(ProviderContainer, PrefsRepository)> makeContainer() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      clockProvider.overrideWithValue(() => pinnedNow),
    ],
  );
  return (container, PrefsRepository(prefs));
}

void main() {
  test('record assigns one more than the highest stored id across '
      'difficulties', () async {
    final (container, repo) = await makeContainer();
    addTearDown(container.dispose);
    await repo.saveHistory(
      GameHistory(
        byDifficulty: {
          Difficulty.easy: [
            HistoryEntry(
              id: 7,
              endedAtUtc: '2026-12-04T10:00:00.000Z',
              finished: false,
              game: fixtureGame(Difficulty.easy),
            ),
          ],
        },
      ),
    );

    container
        .read(historyControllerProvider.notifier)
        .record(
          difficulty: Difficulty.standard,
          finished: true,
          game: fixtureGame(Difficulty.standard),
        );

    final entry = container
        .read(historyControllerProvider)
        .byDifficulty[Difficulty.standard]!
        .single;
    expect(entry.id, 8);
  });

  test('record stamps the time from the overridden clock', () async {
    final (container, _) = await makeContainer();
    addTearDown(container.dispose);

    container
        .read(historyControllerProvider.notifier)
        .record(
          difficulty: Difficulty.easy,
          finished: true,
          game: fixtureGame(Difficulty.easy),
        );

    expect(
      container
          .read(historyControllerProvider)
          .byDifficulty[Difficulty.easy]!
          .single
          .endedAtUtc,
      pinnedNow.toIso8601String(),
    );
  });

  test('gamesFor reads one difficulty newest first', () async {
    final (container, _) = await makeContainer();
    addTearDown(container.dispose);
    final notifier = container.read(historyControllerProvider.notifier);
    for (var i = 0; i < 3; i++) {
      notifier.record(
        difficulty: Difficulty.easy,
        finished: false,
        game: fixtureGame(Difficulty.easy),
      );
    }

    final games = container
        .read(historyControllerProvider.notifier)
        .gamesFor(Difficulty.easy);
    expect(games.map((e) => e.id), [3, 2, 1]);
    expect(
      container
          .read(historyControllerProvider.notifier)
          .gamesFor(Difficulty.hard),
      isEmpty,
    );
  });

  test('the 51st game drops that difficulty\'s oldest and no other', () async {
    final (container, repo) = await makeContainer();
    addTearDown(container.dispose);
    final notifier = container.read(historyControllerProvider.notifier);
    notifier.record(
      difficulty: Difficulty.hard,
      finished: false,
      game: fixtureGame(Difficulty.hard),
    );
    for (var i = 0; i < 51; i++) {
      notifier.record(
        difficulty: Difficulty.easy,
        finished: false,
        game: fixtureGame(Difficulty.easy),
      );
    }

    final easy = repo.loadHistory().byDifficulty[Difficulty.easy]!;
    expect(easy.length, 50);
    expect(easy.first.id, 3, reason: 'the oldest easy game (id 2) is dropped');
    expect(easy.last.id, 52);
    expect(
      repo.loadHistory().byDifficulty[Difficulty.hard]!.single.id,
      1,
      reason: 'the other difficulty is untouched',
    );
  });

  test('record persists through a fresh repository', () async {
    final (container, repo) = await makeContainer();
    addTearDown(container.dispose);
    container
        .read(historyControllerProvider.notifier)
        .record(
          difficulty: Difficulty.easy,
          finished: true,
          game: fixtureGame(Difficulty.easy),
        );
    await Future<void>.delayed(Duration.zero);

    final fresh = PrefsRepository(await SharedPreferences.getInstance());
    expect(fresh.loadHistory().byDifficulty[Difficulty.easy]!.single.id, 1);
    expect(
      fresh.loadHistory().byDifficulty[Difficulty.easy]!.single.finished,
      isTrue,
    );
  });
}
