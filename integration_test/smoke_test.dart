import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart' as integration_test;
import 'package:material_ui/material_ui.dart';
import 'package:murdoku/domain/localized_names.dart';
import 'package:murdoku/l10n/generated/app_localizations.dart';
import 'package:murdoku/main.dart' show murdokuBootstrap;
import 'package:murdoku/state/game_controller.dart';
import 'package:murdoku/ui/widgets/item_sprite.dart';
import 'package:murdoku/ui/widgets/suspect_panel.dart';

/// Full-loop smoke test on the real app (default locale — Russian):
/// home → new easy case → place every guest via board taps → auto accuse
/// prompt → correct accusation → victory dialog → Done stays on the game
/// screen (issue 132) → back arrow to home → Statistics → the Easy
/// history list → one "Finished" game → its read-only map → back to home
/// (issue 135) → daily case.
///
/// Run: `flutter test integration_test/smoke_test.dart -d <device>`
/// (needs a device/emulator — macOS/iOS builds additionally require Xcode).
/// On the web there is no `flutter test` device support; serve this target
/// and drive it per `test_driver/integration_test.dart` (chromedriver).
void main() {
  integration_test.IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('full game loop smoke test', (tester) async {
    // The boot configures process-wide globals the test framework verifies
    // as unchanged after a test (ErrorWidget.builder) and enables semantics
    // for the app's whole life (its handle must be released by the test).
    // Snapshot the builder, run the app, then restore both at the end.
    final originalErrorWidgetBuilder = ErrorWidget.builder;
    final bootSemanticsHandle = await murdokuBootstrap(
      forcedSeed: 3,
      skipTutorial: true,
    );
    await tester.pumpAndSettle();

    AppLocalizations l10nOf(WidgetTester t) =>
        AppLocalizations.of(t.element(find.byType(Scaffold).first))!;
    final l10n = l10nOf(tester);

    ProviderContainer containerOf(WidgetTester t) =>
        ProviderScope.containerOf(t.element(find.byType(Scaffold).first));

    // New case → difficulty sheet → Easy (no save exists: no discard dialog).
    await tester.tap(find.text(l10n.newCase));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.difficultyEasy).last);
    await tester.pumpAndSettle();
    final state = containerOf(tester).read(gameControllerProvider)!;
    expect(state, isNotNull);

    // Furniture is on the board.
    expect(find.byType(ItemSprite), findsWidgets);
    expect(find.byType(SuspectPanel), findsOneWidget);

    // Place every guest at their solution cell through real board taps,
    // selecting each suspect through the controller (the strip-scroll stays
    // out of the smoke path).
    final boardRect = tester.getRect(find.byKey(const Key('board_view')));
    final cell = boardRect.width / state.murderCase.gridSize;
    Offset cellCenter(int row, int col) => Offset(
      boardRect.left + (col + 0.5) * cell,
      boardRect.top + (row + 0.5) * cell,
    );

    final names = NameForms.forLocale(l10n.localeName, state.murderCase);
    for (final entry in state.murderCase.solution.entries) {
      containerOf(tester)
          .read(gameControllerProvider.notifier)
          .selectSuspect(entry.key);
      await tester.pumpAndSettle();
      await tester.tapAt(cellCenter(entry.value.row, entry.value.col));
      await tester.pumpAndSettle();
    }

    // Board solved → the accuse sheet opens automatically.
    final murdererName = names.nom(state.murderCase.murdererId);
    await tester.tap(find.text(murdererName).last);
    await tester.pumpAndSettle();

    // Victory dialog → Done → the game screen stays (issue 132); the back
    // arrow then leaves for home with no quit confirmation (the win cleared
    // the save).
    expect(find.text(l10n.victoryTitle), findsOneWidget);
    await tester.tap(find.text(l10n.victoryDone));
    await tester.pumpAndSettle();

    final wonState = containerOf(tester).read(gameControllerProvider)!;
    expect(wonState.phase, GamePhase.won);
    expect(find.byKey(const Key('board_view')), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    // Issue 135: the win was archived exactly once — Statistics → the Easy
    // history list → one "Finished" game → the read-only map → back out to
    // home (three AppBar pops: game view → list → stats → home).
    await tester.tap(find.text(l10n.statsTitle));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.difficultyEasy));
    await tester.pumpAndSettle();
    expect(find.text(l10n.historyFinished), findsOneWidget);
    await tester.tap(find.text(l10n.historyFinished));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('board_view')), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    // Daily card leads into a fresh daily case.
    // Issue 49: this daily start stays wall-clock dated — murdokuBootstrap
    // builds its own ProviderScope, so this harness cannot take a
    // clockProvider override. Keep the daily assertions clock-insensitive
    // (identity only, no date-content expectations); a bootstrap clock
    // parameter is a follow-up, not this branch.
    await tester.tap(find.text(l10n.dailyCase));
    await tester.pumpAndSettle();
    final daily = containerOf(tester).read(gameControllerProvider)!;
    expect(daily.isDaily, isTrue);

    // Restore the globals the boot changed: the framework fails a test that
    // leaves ErrorWidget.builder replaced or a semantics handle active.
    // Production keeps both for the app's lifetime.
    ErrorWidget.builder = originalErrorWidgetBuilder;
    bootSemanticsHandle.dispose();
  });
}
