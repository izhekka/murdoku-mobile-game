import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/app.dart';
import 'package:murdoku/core/item_sets.dart';
import 'package:murdoku/domain/generator/case_factory.dart' show generateCase;
import 'package:murdoku/domain/models.dart';
import 'package:murdoku/l10n/generated/app_localizations.dart';
import 'package:murdoku/state/clock.dart';
import 'package:murdoku/state/game_controller.dart';
import 'package:murdoku/state/providers.dart';
import 'package:murdoku/state/stats_controller.dart';
import 'package:murdoku/storage/prefs_repository.dart';
import 'package:murdoku/ui/screens/home_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/seeded_overrides.dart';

void main() {
  test(
    'first start of a day generates a random-seeded case and stores the pair',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(overrides: seededOverrides(prefs));
      addTearDown(container.dispose);
      final repo = container.read(prefsRepositoryProvider);
      final notifier = container.read(gameControllerProvider.notifier);

      notifier.startDaily('2026-11-19');
      final state = container.read(gameControllerProvider)!;
      expect(state.isDaily, isTrue);
      expect(state.dailyDate, '2026-11-19');

      await Future<void>.delayed(Duration.zero);
      final cached = repo.loadDailyCase();
      expect(cached!.date, '2026-11-19');
      // The whole case is stored — seed, difficulty and board data ride
      // along, so Statistics and board rendering are unchanged (issue 136).
      expect(cached.murderCase.toJson(), state.murderCase.toJson());
    },
  );

  test('later starts the same day replay the stored case', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(overrides: seededOverrides(prefs));
    addTearDown(container.dispose);
    final notifier = container.read(gameControllerProvider.notifier);

    notifier.startDaily('2026-11-19');
    final first = container.read(gameControllerProvider)!.murderCase;
    await Future<void>.delayed(Duration.zero);
    notifier.quit();
    notifier.startDaily('2026-11-19');
    final second = container.read(gameControllerProvider)!.murderCase;
    expect(second.toJson(), equals(first.toJson()));
  });

  test(
    'an item set switch regenerates the daily and re-tags the pair (137)',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final repo = PrefsRepository(prefs);
      // A classic daily already stored for today.
      final classic = generateCase(difficulty: Difficulty.easy, seed: 11);
      await repo.saveDailyCase(
        DailyCaseCache(date: '2026-11-19', murderCase: classic),
      );
      await repo.saveSettings(const Settings(itemSet: ItemSetSetting.cozy));
      final container = ProviderContainer(overrides: seededOverrides(prefs));
      addTearDown(container.dispose);
      final notifier = container.read(gameControllerProvider.notifier);

      notifier.startDaily('2026-11-19');
      final state = container.read(gameControllerProvider)!;
      expect(state.murderCase.itemSet, ItemSetSetting.cozy);
      expect(state.murderCase, isNot(equals(classic)));
      await Future<void>.delayed(Duration.zero);
      expect(
        repo.loadDailyCase(),
        isNull,
        reason: 'classic tag no longer loads',
      );
      expect(
        repo.loadDailyCase(itemSet: ItemSetSetting.cozy)!.murderCase.itemSet,
        ItemSetSetting.cozy,
      );
    },
  );

  test('a new UTC day regenerates and prunes to the new pair', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(overrides: seededOverrides(prefs));
    addTearDown(container.dispose);
    final repo = container.read(prefsRepositoryProvider);
    final notifier = container.read(gameControllerProvider.notifier);

    notifier.startDaily('2026-11-18');
    final oldCase = container.read(gameControllerProvider)!.murderCase;
    await Future<void>.delayed(Duration.zero);
    notifier.quit();

    notifier.startDaily('2026-11-19');
    final newCase = container.read(gameControllerProvider)!.murderCase;
    expect(newCase.toJson(), isNot(oldCase.toJson()));
    await Future<void>.delayed(Duration.zero);
    expect(repo.loadDailyCase()!.date, '2026-11-19');
    expect(repo.loadDailyCase()!.murderCase.toJson(), newCase.toJson());

    // The new day's pair is now the cached one: replaying it reuses it.
    notifier.quit();
    notifier.startDaily('2026-11-19');
    expect(
      container.read(gameControllerProvider)!.murderCase.toJson(),
      newCase.toJson(),
    );
  });

  test('clock moves re-key: each date gets its own generated case', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(overrides: seededOverrides(prefs));
    addTearDown(container.dispose);
    final repo = container.read(prefsRepositoryProvider);
    final notifier = container.read(gameControllerProvider.notifier);

    notifier.startDaily('2026-11-20');
    final forwardCase = container.read(gameControllerProvider)!.murderCase;
    await Future<void>.delayed(Duration.zero);
    notifier.quit();

    // Clock moved backward: the stored pair is for another date, so the
    // start regenerates instead of reusing it.
    notifier.startDaily('2026-11-19');
    final backwardCase = container.read(gameControllerProvider)!.murderCase;
    expect(backwardCase.toJson(), isNot(forwardCase.toJson()));
    await Future<void>.delayed(Duration.zero);
    expect(repo.loadDailyCase()!.date, '2026-11-19');
    notifier.quit();

    // Clock moved forward again: re-keyed once more, no stale reuse.
    notifier.startDaily('2026-11-21');
    final nextCase = container.read(gameControllerProvider)!.murderCase;
    expect(nextCase.toJson(), isNot(backwardCase.toJson()));
    await Future<void>.delayed(Duration.zero);
    expect(repo.loadDailyCase()!.date, '2026-11-21');
  });

  test('playing across midnight keeps the started date identity', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        ...seededOverrides(prefs),
        // Clock says the day AFTER the daily was started.
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 20, 1, 5)),
      ],
    );
    addTearDown(container.dispose);
    final repo = container.read(prefsRepositoryProvider);
    final notifier = container.read(gameControllerProvider.notifier);

    notifier.startDaily('2026-11-19');
    final state = container.read(gameControllerProvider)!;
    expect(state.isDaily, isTrue);
    expect(
      state.dailyDate,
      '2026-11-19',
      reason: 'daily identity is the start date, not the wall clock',
    );

    // Solve the case: place everyone, accuse the murderer.
    for (final entry in state.murderCase.solution.entries) {
      notifier.selectSuspect(entry.key);
      notifier.tapCell(entry.value);
    }
    expect(notifier.accuse(state.murderCase.murdererId), isTrue);
    final won = container.read(gameControllerProvider)!;

    await container
        .read(statsControllerProvider.notifier)
        .recordWin(
          difficulty: won.murderCase.difficulty,
          time: won.elapsed,
          mistakes: won.wrongAccusations,
          isDaily: won.isDaily,
          dailyDate: won.dailyDate!,
        );

    expect(
      repo.loadDailyState().lastCompletedDate,
      '2026-11-19',
      reason: 'completion is booked for the START date across midnight',
    );
    expect(repo.loadDailyState().streak, 1);
  });

  testWidgets('daily card shows no done marker when yesterday was completed', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = PrefsRepository(prefs);
    await repo.saveDailyState(
      const DailyState(lastCompletedDate: '2026-11-19', streak: 2),
    );

    final container = ProviderContainer(
      overrides: [
        ...seededOverrides(prefs),
        clockProvider.overrideWithValue(
          () => DateTime.utc(2026, 11, 20, 0, 30),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MurdokuApp(),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(tester.element(find.byType(HomeScreen)))!;

    expect(find.text(l10n.dailyCompleted), findsNothing);
  });

  testWidgets('daily card shows the done marker for today', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = PrefsRepository(prefs);
    await repo.saveDailyState(
      const DailyState(lastCompletedDate: '2026-11-20', streak: 3),
    );

    final container = ProviderContainer(
      overrides: [
        ...seededOverrides(prefs),
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 20, 8)),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MurdokuApp(),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(tester.element(find.byType(HomeScreen)))!;

    expect(find.text(l10n.dailyCompleted), findsOneWidget);
  });
}
