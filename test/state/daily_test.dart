import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/app.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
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
  test('same UTC date yields the identical daily case', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(overrides: seededOverrides(prefs));
    addTearDown(container.dispose);
    final notifier = container.read(gameControllerProvider.notifier);

    notifier.startDaily('2026-11-19');
    final first = container.read(gameControllerProvider)!.caseData;
    notifier.quit();
    notifier.startDaily('2026-11-19');
    final second = container.read(gameControllerProvider)!.caseData;
    expect(second.toJson(), equals(first.toJson()));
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
    for (final entry in state.caseData.solution.entries) {
      notifier.selectSuspect(entry.key);
      notifier.tapCell(entry.value);
    }
    expect(notifier.accuse(state.caseData.murdererId), isTrue);
    final won = container.read(gameControllerProvider)!;

    await container
        .read(statsControllerProvider.notifier)
        .recordWin(
          difficulty: won.caseData.difficulty,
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

  test('former corridor date-seeds now generate directly; daily replay stays deterministic (#60, interim #93)', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(overrides: seededOverrides(prefs));
    addTearDown(container.dispose);
    final notifier = container.read(gameControllerProvider.notifier);

    // Evidence re-measured 2026-11-30 (issue #118 room capacity, generator
    // tag 7) and again the same day (issue #117 ADR 0013 possible-room
    // closure, generator tag 8): both former corridor date-seeds still
    // generate in window 0 and the stored seeds are unchanged
    // (933139392 / 2018002810), so the daily start needs no recovery for
    // these dates — the ADR 0013 skips move shipped cards, not the
    // attempt-to-success outcome. The 2031 corridor found on 2026-11-28
    // (2031-10-23) stays dissolved: it still generates bare in window 0
    // (stored seed 1024217704). The full 2019–2060 corridor sweep
    // re-measured the same day in year slices: 131 corridor dates, all
    // recovered, none unrecovered (36/26/31/38 across the four slices).
    // Re-measured 2026-12-01 (issue #119, tag 9): 2031-09-28 now stores
    // 1243490650; 2047-04-01 stores 1884598929. dailySeedFor itself is untouched.
    // Re-measured 2026-12-02 (issue #121, tag 10): 514162401 and 55730690.
    // Re-measured 2026-12-02 (issue #123, tag 12): 1243490650 and 594804439.
    // Re-measured 2026-12-02 (issue #125, tag 13): see the expectations.
    final first = <String, int>{};
    for (final date in const ['2031-09-28', '2047-04-01']) {
      final bare = generateCase(
        difficulty: Difficulty.standard,
        seed: dailySeedFor(parseUtcDate(date)),
      );
      expect(
        bare.seed,
        date == '2031-09-28' ? 2017931032 : 1753517341,
        reason: '$date must generate in window 0 (former corridor date)',
      );
      first[date] = bare.seed;

      notifier.startDaily(date);
      final state = container.read(gameControllerProvider)!;
      expect(state.isDaily, isTrue);
      expect(state.dailyDate, date);
      expect(
        state.caseData.seed,
        first[date],
        reason: 'a window-0 date plays the bare case',
      );

      // Daily replay determinism: same date, same case.
      notifier.quit();
      notifier.startDaily(date);
      final second = container.read(gameControllerProvider)!.caseData;
      expect(
        second.toJson(),
        generateCaseWithRecovery(
          difficulty: Difficulty.standard,
          seed: dailySeedFor(parseUtcDate(date)),
        ).toJson(),
        reason: 'the daily path routes through the recovery-capable start',
      );
      expect(second.toJson(), bare.toJson());
      notifier.quit();
    }
  });

  test(
    'daily case for the fixed date is standard seed 20261120 (issue 49)',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(overrides: seededOverrides(prefs));
      addTearDown(container.dispose);
      final notifier = container.read(gameControllerProvider.notifier);

      notifier.startDaily('2026-11-20');
      expect(
        container.read(gameControllerProvider)!.caseData.toJson(),
        generateCase(
          difficulty: Difficulty.standard,
          seed: dailySeedFor(parseUtcDate('2026-11-20')),
        ).toJson(),
        reason:
            'startDaily routes the fixed date through the standard generator '
            'with seed dailySeedFor(date)',
      );
    },
  );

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
