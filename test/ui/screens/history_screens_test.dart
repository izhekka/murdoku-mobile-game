import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:murdoku/app.dart';
import 'package:murdoku/core/item_sets.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/models.dart';
import 'package:murdoku/l10n/generated/app_localizations.dart';
import 'package:murdoku/state/game_controller.dart';
import 'package:murdoku/state/history_controller.dart';
import 'package:murdoku/storage/prefs_repository.dart';
import 'package:murdoku/ui/screens/history_game_screen.dart';
import 'package:murdoku/ui/screens/history_list_screen.dart';
import 'package:murdoku/ui/screens/stats_screen.dart';
import 'package:murdoku/ui/widgets/board_view.dart';
import 'package:murdoku/ui/widgets/item_sprite.dart';
import 'package:murdoku/ui/widgets/suspect_panel.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/seeded_overrides.dart';

/// A free cell: not the victim's, not a solution cell — for X marks.
Pos freeCell(MurderCase c) => [
  for (var row = 0; row < c.gridSize; row++)
    for (var col = 0; col < c.gridSize; col++)
      if ((row: row, col: col) != c.victimPos &&
          !c.solution.values.contains((row: row, col: col)))
        (row: row, col: col),
].first;

/// A real archived game: one placed guest, one X mark, notes-like marks.
SavedGame archivedGame(Difficulty difficulty) {
  final c = generateCase(difficulty: difficulty, seed: 3);
  return SavedGame(
    murderCase: c,
    isDaily: false,
    dailyDate: '',
    board: BoardSnapshot(
      placed: {'s0': c.solution['s0']!},
      xMarks: {freeCell(c)},
      elapsed: const Duration(seconds: 90),
      hintsUsed: 0,
      wrongAccusations: 0,
      eliminatedSuspects: const {'s1'},
      notes: {},
    ),
  );
}

/// Archives one game through the real history controller.
void archive(
  ProviderContainer container, {
  required Difficulty difficulty,
  required bool finished,
}) {
  container
      .read(historyControllerProvider.notifier)
      .record(
        difficulty: difficulty,
        finished: finished,
        game: archivedGame(difficulty),
      );
}

int totalEntries(GameHistory h) =>
    h.byDifficulty.values.fold(0, (n, list) => n + list.length);

/// Pumps the real app in the requested language (settings-seeded), with the
/// first-launch tutorial pre-dismissed.
Future<ProviderContainer> pumpApp(
  WidgetTester tester, {
  required bool english,
}) async {
  SharedPreferences.setMockInitialValues({
    'murdoku.settings': jsonEncode(
      Settings(
        language: english ? LanguageSetting.english : LanguageSetting.russian,
      ).toJson(),
    ),
  });
  final prefs = await SharedPreferences.getInstance();
  await PrefsRepository(prefs).saveTutorialSeen(true);
  final container = ProviderContainer(overrides: seededOverrides(prefs));
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const MurdokuApp()),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> goTo(WidgetTester tester, String path) async {
  GoRouter.of(tester.element(find.byType(Scaffold).first)).go(path);
  await tester.pumpAndSettle();
}

AppLocalizations l10nOf(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(Scaffold).first))!;

/// The medium date label of an entry's end instant, exactly as the screens
/// render it.
String dateLabel(WidgetTester tester, HistoryEntry entry) =>
    MaterialLocalizations.of(tester.element(find.byType(AppBar).first))
        .formatMediumDate(DateTime.parse(entry.endedAtUtc).toLocal());

void main() {
  testWidgets('a difficulty row pushes the list; the back button returns to '
      'Statistics', (tester) async {
    await pumpApp(tester, english: false);
    await goTo(tester, '/stats');
    final l10n = l10nOf(tester);
    expect(find.byIcon(Icons.chevron_right), findsNWidgets(3));

    await tester.tap(find.text(l10n.difficultyEasy));
    await tester.pumpAndSettle();
    expect(find.byType(HistoryListScreen), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(BackButton),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(StatsScreen), findsOneWidget);
    expect(
      GoRouter.of(tester.element(find.byType(StatsScreen)))
          .routerDelegate
          .currentConfiguration
          .uri
          .path,
      '/stats',
    );
  });

  testWidgets('the list shows its own games newest first, with date and '
      'status', (tester) async {
    final container = await pumpApp(tester, english: false);
    final l10n = l10nOf(tester);
    archive(container, difficulty: Difficulty.easy, finished: true);
    archive(container, difficulty: Difficulty.easy, finished: false);
    archive(container, difficulty: Difficulty.standard, finished: true);

    await goTo(tester, '/history/easy');
    final entries = container
        .read(historyControllerProvider)
        .byDifficulty[Difficulty.easy]!;
    // Both easy games ended the same calendar day: two date rows.
    expect(find.text(dateLabel(tester, entries.first)), findsNWidgets(2));
    // Only this difficulty's rows: the standard game's status adds none.
    expect(find.text(l10n.historyFinished), findsOneWidget);
    expect(find.text(l10n.historyNotFinished), findsOneWidget);
    // Newest first: the not-finished game (recorded last) sits above.
    expect(
      tester.getRect(find.text(l10n.historyNotFinished)).top,
      lessThan(tester.getRect(find.text(l10n.historyFinished)).top),
    );
  });

  testWidgets('no games shows the empty card', (tester) async {
    await pumpApp(tester, english: false);
    final l10n = l10nOf(tester);
    await goTo(tester, '/history/hard');
    expect(find.text(l10n.historyEmpty), findsOneWidget);
  });

  testWidgets('an unknown difficulty shows the empty card without crashing', (
    tester,
  ) async {
    await pumpApp(tester, english: false);
    final l10n = l10nOf(tester);
    await goTo(tester, '/history/nope');
    expect(find.text(l10n.historyEmpty), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping a game pushes the view with the date-status title', (
    tester,
  ) async {
    final container = await pumpApp(tester, english: false);
    final l10n = l10nOf(tester);
    archive(container, difficulty: Difficulty.easy, finished: true);
    await goTo(tester, '/history/easy');
    final entry = container
        .read(historyControllerProvider)
        .byDifficulty[Difficulty.easy]!
        .single;
    final title = '${dateLabel(tester, entry)} · ${l10n.historyFinished}';

    await tester.tap(find.text(l10n.historyFinished));
    await tester.pumpAndSettle();
    expect(find.byType(HistoryGameScreen), findsOneWidget);
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text(title)),
      findsOneWidget,
    );
  });

  testWidgets('the history view scopes its sprites to the stored case set '
      '(issue 137)', (tester) async {
    final container = await pumpApp(tester, english: false);
    final l10n = l10nOf(tester);
    // A cozy archived game: the view must expose cozy, not the global
    // setting (classic here).
    final cozyCase = generateCase(
      difficulty: Difficulty.easy,
      seed: 3,
      itemSet: ItemSetSetting.cozy,
    );
    container
        .read(historyControllerProvider.notifier)
        .record(
          difficulty: Difficulty.easy,
          finished: true,
          game: SavedGame(
            murderCase: cozyCase,
            isDaily: false,
            dailyDate: '',
            board: BoardSnapshot(
              placed: {'s0': cozyCase.solution['s0']!},
              xMarks: {freeCell(cozyCase)},
              elapsed: const Duration(seconds: 30),
              hintsUsed: 0,
              wrongAccusations: 0,
              eliminatedSuspects: {},
              notes: {},
            ),
          ),
        );
    await goTo(tester, '/history/easy');
    await tester.tap(find.text(l10n.historyFinished));
    await tester.pumpAndSettle();

    expect(find.byType(HistoryGameScreen), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is ItemSetScope && w.itemSet == ItemSetSetting.cozy,
      ),
      findsOneWidget,
      reason: 'the history screen provides the stored case item set',
    );
  });

  testWidgets('the game view renders the archived board and suspects '
      'read-only', (tester) async {
    final container = await pumpApp(tester, english: false);
    final l10n = l10nOf(tester);
    archive(container, difficulty: Difficulty.easy, finished: false);
    final archived = container
        .read(historyControllerProvider)
        .byDifficulty[Difficulty.easy]!
        .single
        .game;

    await goTo(tester, '/history/easy');
    await tester.tap(find.text(l10n.historyNotFinished));
    await tester.pumpAndSettle();

    final board = tester.widget<BoardView>(find.byType(BoardView));
    expect(board.placed, archived.board.placed);
    expect(board.xMarks, archived.board.xMarks);
    expect(board.selectedSuspectId, isNull);
    final panel = tester.widget<SuspectPanel>(find.byType(SuspectPanel));
    expect(panel.placed, archived.board.placed);
    expect(panel.selectedSuspectId, isNull);
    expect(find.byKey(suspectsPanelHeaderKey), findsOneWidget);
    expect(find.byKey(const Key('victim_cell')), findsOneWidget);
  });

  testWidgets('tapping the map or a suspect changes nothing', (tester) async {
    final container = await pumpApp(tester, english: false);
    final l10n = l10nOf(tester);
    container
        .read(gameControllerProvider.notifier)
        .startNewCase(Difficulty.easy, seed: 3);
    final before = container.read(gameControllerProvider);
    archive(container, difficulty: Difficulty.easy, finished: false);

    await goTo(tester, '/history/easy');
    await tester.tap(find.text(l10n.historyNotFinished));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('cell_0_0')));
    await tester.pumpAndSettle();
    await tester.tap(
      find
          .descendant(
            of: find.byType(SuspectPanel),
            matching: find.byType(InkWell),
          )
          .first,
    );
    await tester.pumpAndSettle();

    final after = container.read(gameControllerProvider);
    expect(after?.placed, before?.placed);
    expect(after?.xMarks, before?.xMarks);
    expect(after?.phase, before?.phase);
    expect(after?.elapsed, before?.elapsed);
    expect(totalEntries(container.read(historyControllerProvider)), 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an unknown id shows the empty text', (tester) async {
    await pumpApp(tester, english: false);
    final l10n = l10nOf(tester);
    await goTo(tester, '/history/game/999');
    expect(find.text(l10n.historyEmpty), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an unparsable id shows the empty text', (tester) async {
    await pumpApp(tester, english: false);
    final l10n = l10nOf(tester);
    await goTo(tester, '/history/game/abc');
    expect(find.text(l10n.historyEmpty), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no overflow at the three sizes, in English and in Russian', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final english in [false, true]) {
      for (final size in const [
        Size(320, 480),
        Size(667, 375),
        Size(600, 280),
      ]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        final container = await pumpApp(tester, english: english);
        final l10n = l10nOf(tester);
        archive(container, difficulty: Difficulty.easy, finished: true);
        archive(container, difficulty: Difficulty.easy, finished: false);

        await goTo(tester, '/history/easy');
        expect(
          tester.takeException(),
          isNull,
          reason: 'list $size en=$english',
        );

        await tester.tap(find.text(l10n.historyNotFinished));
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'game view $size en=$english',
        );
      }
    }
  });
}
