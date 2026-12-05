import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/core/item_sets.dart';
import 'package:murdoku/domain/board_rules.dart' show BoardTool, boardSolved;
import 'package:murdoku/domain/deduction_engine.dart' show deductionChainOrder;
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/models.dart';
import 'package:murdoku/state/case_pool.dart';
import 'package:murdoku/state/clock.dart';
import 'package:murdoku/state/game_controller.dart';
import 'package:murdoku/state/providers.dart';
import 'package:murdoku/storage/prefs_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/case_pool_fixture.dart';
import '../support/legacy_case_fixture.dart';
import '../support/seeded_overrides.dart';

Pos p(int row, int col) => (row: row, col: col);

/// Non-victim cells outside the solution, for Notes-mode tests (issue 131).
List<Pos> noteCells(MurderCase c, [int count = 3]) => [
  for (var row = 0; row < c.gridSize; row++)
    for (var col = 0; col < c.gridSize; col++)
      if ((row: row, col: col) != c.victimPos &&
          !c.solution.values.contains((row: row, col: col)))
        p(row, col),
].take(count).toList();

/// A deterministic easy case: same call the controller makes internally.
final MurderCase fixedCase = generateCase(difficulty: Difficulty.easy, seed: 3);

Future<ProviderContainer> makeContainer({DateTime Function()? clock}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  return ProviderContainer(
    overrides: [
      ...seededOverrides(prefs),
      if (clock != null) clockProvider.overrideWithValue(clock),
    ],
  );
}

/// Unpinned container (no forcedSeed): exercises the real pool path with a
/// stubbed batch seam. Records (difficulty, count) batch calls in order.
Future<(ProviderContainer, PrefsRepository, List<(Difficulty, int)>)>
makePoolContainer() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final repo = PrefsRepository(prefs);
  final calls = <(Difficulty, int)>[];
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      casePoolBatchProvider.overrideWithValue((difficulty, count) async {
        calls.add((difficulty, count));
        return [for (var i = 0; i < count; i++) poolCase(difficulty, 1000 + i)];
      }),
    ],
  );
  return (container, repo, calls);
}

void main() {
  test('container pins the forced seed: unseeded startNewCase yields the '
      'seed-3 case (issue 36)', () async {
    final container = await makeContainer();
    addTearDown(container.dispose);
    final notifier = container.read(gameControllerProvider.notifier);

    // No explicit seed: the container's forcedSeedProvider pin must supply 3,
    // so the case equals fixedCase instead of a Random()-fallback case.
    notifier.startNewCase(Difficulty.easy);
    expect(container.read(gameControllerProvider)!.murderCase, fixedCase);
  });

  test('a cozy-set start generates a cozy case (issue 137)', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = PrefsRepository(prefs);
    await repo.saveSettings(const Settings(itemSet: ItemSetSetting.cozy));
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    final notifier = container.read(gameControllerProvider.notifier);

    notifier.startNewCase(Difficulty.easy, seed: 3);
    final state = container.read(gameControllerProvider)!;
    expect(state.murderCase.itemSet, ItemSetSetting.cozy);
    final allowed = cozySet.kinds.toSet();
    expect(
      state.murderCase.objects.every((o) => allowed.contains(o.kind)),
      isTrue,
      reason: 'a cozy start places only cozy-set kinds',
    );
  });

  test('happy path: place all guests, accuse murderer, save cleared', () async {
    final container = await makeContainer();
    addTearDown(container.dispose);
    final repo = container.read(prefsRepositoryProvider);
    final notifier = container.read(gameControllerProvider.notifier);

    expect(container.read(gameControllerProvider), isNull);
    notifier.startNewCase(Difficulty.easy, seed: 3);
    final state = container.read(gameControllerProvider)!;
    expect(state.murderCase, fixedCase);
    expect(state.phase, GamePhase.playing);

    for (final entry in fixedCase.solution.entries) {
      notifier.selectSuspect(entry.key);
      notifier.tapCell(entry.value);
    }
    var after = container.read(gameControllerProvider)!;
    expect(after.placed.length, 5);
    expect(boardSolved(fixedCase, after.placed), isTrue);

    // Save persisted mid-game.
    await Future<void>.delayed(Duration.zero);
    expect(repo.loadActiveGame(), isNotNull);

    final correct = notifier.accuse(fixedCase.murdererId);
    expect(correct, isTrue);
    after = container.read(gameControllerProvider)!;
    expect(after.phase, GamePhase.won);
    await Future<void>.delayed(Duration.zero);
    expect(repo.loadActiveGame(), isNull, reason: 'win clears the save');
  });

  test('accusing on an empty board wins and lays out the full solution '
      '(issue 132)', () async {
    final container = await makeContainer();
    addTearDown(container.dispose);
    final repo = container.read(prefsRepositoryProvider);
    final notifier = container.read(gameControllerProvider.notifier);

    notifier.startNewCase(Difficulty.easy, seed: 3);
    // A pre-existing X mark makes the "xMarks is empty" assertion
    // load-bearing (an empty-board start would satisfy it vacuously).
    notifier.setTool(BoardTool.markX);
    notifier.tapCell(p(4, 0));
    expect(container.read(gameControllerProvider)!.xMarks, {p(4, 0)});
    final correct = notifier.accuse(fixedCase.murdererId);
    expect(correct, isTrue);
    final state = container.read(gameControllerProvider)!;
    expect(state.phase, GamePhase.won);
    expect(
      state.placed,
      fixedCase.solution,
      reason:
          'the full solution is '
          'on the board so the player can review it',
    );
    expect(state.xMarks, isEmpty);
    await Future<void>.delayed(Duration.zero);
    expect(repo.loadActiveGame(), isNull, reason: 'win clears the save');
  });

  test('wrong accusation increments mistakes and keeps playing', () async {
    final container = await makeContainer();
    addTearDown(container.dispose);
    final notifier = container.read(gameControllerProvider.notifier);
    notifier.startNewCase(Difficulty.easy, seed: 3);

    final innocent = fixedCase.suspects
        .map((s) => s.id)
        .firstWhere((id) => id != fixedCase.murdererId);
    final correct = notifier.accuse(innocent);
    expect(correct, isFalse);
    final state = container.read(gameControllerProvider)!;
    expect(state.phase, GamePhase.playing);
    expect(state.wrongAccusations, 1);
  });

  test('tapCell place/remove toggle and no-op rules', () async {
    final container = await makeContainer();
    addTearDown(container.dispose);
    final notifier = container.read(gameControllerProvider.notifier);
    notifier.startNewCase(Difficulty.easy, seed: 3);

    // No selection -> tap is a no-op.
    notifier.tapCell(p(0, 0));
    expect(container.read(gameControllerProvider)!.placed, isEmpty);

    // Place s0 at its solution cell.
    final s0 = fixedCase.solution['s0']!;
    notifier.selectSuspect('s0');
    notifier.tapCell(s0);
    expect(container.read(gameControllerProvider)!.placed['s0'], s0);

    // Tapping the suspect's own cell removes it (toggle).
    notifier.tapCell(s0);
    expect(
      container.read(gameControllerProvider)!.placed.containsKey('s0'),
      isFalse,
    );

    // Place s0 again, then try to place s1 onto the same cell -> no-op.
    notifier.tapCell(s0);
    expect(container.read(gameControllerProvider)!.placed['s0'], s0);
    notifier.selectSuspect('s1');
    notifier.tapCell(s0);
    expect(
      container.read(gameControllerProvider)!.placed.containsKey('s1'),
      isFalse,
    );
    expect(container.read(gameControllerProvider)!.placed['s0'], s0);

    // Victim cell cannot be placed on.
    notifier.tapCell(fixedCase.victimPos);
    expect(
      container.read(gameControllerProvider)!.placed.containsKey('s1'),
      isFalse,
    );
  });

  test('tapCell ignores input when phase is not playing', () async {
    final container = await makeContainer();
    addTearDown(container.dispose);
    final notifier = container.read(gameControllerProvider.notifier);
    notifier.startNewCase(Difficulty.easy, seed: 3);
    notifier.selectSuspect('s0');
    notifier.revealSolution();
    final before = container.read(gameControllerProvider)!;
    notifier.tapCell(fixedCase.solution['s0']!);
    final after = container.read(gameControllerProvider)!;
    expect(after.placed, before.placed);
  });

  test('X marks toggle with the markX tool (issue 107 removes the erase '
      'tool; tapping again clears)', () async {
    final container = await makeContainer();
    addTearDown(container.dispose);
    final notifier = container.read(gameControllerProvider.notifier);
    notifier.startNewCase(Difficulty.easy, seed: 3);

    notifier.setTool(BoardTool.markX);
    notifier.tapCell(p(4, 0));
    expect(container.read(gameControllerProvider)!.xMarks, {p(4, 0)});
    notifier.tapCell(p(4, 0));
    expect(container.read(gameControllerProvider)!.xMarks, isEmpty);
  });

  test('resume restores board, marks and elapsed time', () async {
    final container = await makeContainer();
    addTearDown(container.dispose);
    final repo = container.read(prefsRepositoryProvider);
    final notifier = container.read(gameControllerProvider.notifier);
    notifier.startNewCase(Difficulty.easy, seed: 3);
    notifier.selectSuspect('s0');
    notifier.tapCell(fixedCase.solution['s0']!);
    notifier.setTool(BoardTool.markX);
    notifier.tapCell(p(4, 0));
    for (var i = 0; i < 7; i++) {
      notifier.tick();
    }
    await Future<void>.delayed(Duration.zero);
    final saved = repo.loadActiveGame()!;

    notifier.resume(saved);
    final state = container.read(gameControllerProvider)!;
    expect(state.placed['s0'], fixedCase.solution['s0']);
    expect(state.xMarks, {p(4, 0)});
    expect(state.elapsed, const Duration(seconds: 7));
    expect(state.phase, GamePhase.playing);
  });

  group('notes mode (issue 131)', () {
    GameState startWithNotes(ProviderContainer container) {
      final notifier = container.read(gameControllerProvider.notifier);
      notifier.startNewCase(Difficulty.easy, seed: 3);
      notifier.setTool(BoardTool.notes);
      return container.read(gameControllerProvider)!;
    }

    test(
      'a tap toggles the selected guest mark; an emptied guest drops out',
      () async {
        final container = await makeContainer();
        addTearDown(container.dispose);
        final notifier = container.read(gameControllerProvider.notifier);
        startWithNotes(container);
        final cell = noteCells(fixedCase)[0];

        notifier.selectSuspect('s0');
        notifier.tapCell(cell);
        expect(container.read(gameControllerProvider)!.notes, {
          's0': {cell},
        });
        notifier.tapCell(cell);
        expect(
          container.read(gameControllerProvider)!.notes,
          isEmpty,
          reason: 'a guest with no marks has no entry',
        );
      },
    );

    test('swept taps add every cell with no limit', () async {
      final container = await makeContainer();
      addTearDown(container.dispose);
      final notifier = container.read(gameControllerProvider.notifier);
      startWithNotes(container);
      final cells = noteCells(fixedCase);

      notifier.selectSuspect('s0');
      for (final cell in cells) {
        notifier.tapCell(cell);
      }
      expect(
        container.read(gameControllerProvider)!.notes['s0'],
        cells.toSet(),
      );
    });

    test('refusals: no selection, placed guest, victim, taken cell', () async {
      final container = await makeContainer();
      addTearDown(container.dispose);
      final notifier = container.read(gameControllerProvider.notifier);
      startWithNotes(container);
      final cell = noteCells(fixedCase)[0];

      // No guest selected.
      notifier.tapCell(cell);
      expect(container.read(gameControllerProvider)!.notes, isEmpty);

      // The selected guest is already placed.
      notifier.selectSuspect('s0');
      notifier.setTool(BoardTool.place);
      notifier.tapCell(fixedCase.solution['s0']!);
      notifier.setTool(BoardTool.notes);
      notifier.tapCell(cell);
      expect(container.read(gameControllerProvider)!.notes, isEmpty);

      // The victim cell.
      notifier.selectSuspect('s1');
      notifier.tapCell(fixedCase.victimPos);
      expect(container.read(gameControllerProvider)!.notes, isEmpty);

      // A cell with a placed guest.
      notifier.tapCell(fixedCase.solution['s0']!);
      expect(container.read(gameControllerProvider)!.notes, isEmpty);
    });

    test('a mark and an X never share a cell, in both directions', () async {
      final container = await makeContainer();
      addTearDown(container.dispose);
      final notifier = container.read(gameControllerProvider.notifier);
      startWithNotes(container);
      final (a, b, c) = (
        noteCells(fixedCase)[0],
        noteCells(fixedCase)[1],
        noteCells(fixedCase)[2],
      );

      // Adding a mark removes the X in that cell only.
      notifier.setTool(BoardTool.markX);
      notifier.tapCell(a);
      notifier.tapCell(b);
      notifier.selectSuspect('s0');
      notifier.setTool(BoardTool.notes);
      notifier.tapCell(a);
      notifier.tapCell(c);
      var state = container.read(gameControllerProvider)!;
      expect(state.xMarks, {b});
      expect(state.notes, {
        's0': {a, c},
      });

      // Adding an X removes the marks in that cell only.
      notifier.setTool(BoardTool.markX);
      notifier.tapCell(a);
      state = container.read(gameControllerProvider)!;
      expect(state.xMarks, {a, b});
      expect(state.notes, {
        's0': {c},
      });
    });

    test(
      'hand placement clears the guest marks everywhere and the cell marks',
      () async {
        final container = await makeContainer();
        addTearDown(container.dispose);
        final notifier = container.read(gameControllerProvider.notifier);
        startWithNotes(container);
        final (a, b, c) = (
          noteCells(fixedCase)[0],
          noteCells(fixedCase)[1],
          noteCells(fixedCase)[2],
        );

        // s0 marked at a and b; s1 marked at a, c and on s0's solution cell.
        // Placing s0 there must remove s0's marks everywhere and every mark
        // in the taken cell, keeping s1's marks at a and c.
        notifier.selectSuspect('s0');
        notifier.tapCell(a);
        notifier.tapCell(b);
        notifier.selectSuspect('s1');
        notifier.tapCell(a);
        notifier.tapCell(c);
        notifier.tapCell(fixedCase.solution['s0']!);

        notifier.setTool(BoardTool.place);
        notifier.selectSuspect('s0');
        notifier.tapCell(fixedCase.solution['s0']!);

        final state = container.read(gameControllerProvider)!;
        expect(state.placed['s0'], fixedCase.solution['s0']);
        expect(state.notes.containsKey('s0'), isFalse);
        expect(state.notes, {
          's1': {a, c},
        });
      },
    );

    test('hintPlacement clears like a hand placement', () async {
      final container = await makeContainer();
      addTearDown(container.dispose);
      final notifier = container.read(gameControllerProvider.notifier);
      startWithNotes(container);
      final chain = deductionChainOrder(fixedCase)!;
      final first = chain.first;
      final cell = noteCells(fixedCase)[0];

      // The chain's first guest is the hintable one (nothing placed yet);
      // it is marked elsewhere and chain[1] is marked on its solution cell.
      notifier.selectSuspect(first);
      notifier.tapCell(cell);
      notifier.selectSuspect(chain[1]);
      notifier.tapCell(fixedCase.solution[first]!);

      notifier.hintPlacement();

      final state = container.read(gameControllerProvider)!;
      expect(state.placed[first], fixedCase.solution[first]);
      expect(state.notes.containsKey(first), isFalse);
      expect(state.notes, isEmpty, reason: 'the taken cell mark went too');
    });

    test('revealSolution and a new case start clear every mark', () async {
      final container = await makeContainer();
      addTearDown(container.dispose);
      final notifier = container.read(gameControllerProvider.notifier);
      startWithNotes(container);
      notifier.selectSuspect('s0');
      notifier.tapCell(noteCells(fixedCase)[0]);
      expect(container.read(gameControllerProvider)!.notes, isNotEmpty);

      notifier.revealSolution();
      expect(container.read(gameControllerProvider)!.notes, isEmpty);

      notifier.startNewCase(Difficulty.easy, seed: 3);
      final state = container.read(gameControllerProvider)!;
      expect(state.notes, isEmpty);
      expect(state.tool, BoardTool.place, reason: 'a new case resets the tool');
    });

    test('notes persist through currentSave -> resume', () async {
      final container = await makeContainer();
      addTearDown(container.dispose);
      final repo = container.read(prefsRepositoryProvider);
      final notifier = container.read(gameControllerProvider.notifier);
      startWithNotes(container);
      final (a, b) = (noteCells(fixedCase)[0], noteCells(fixedCase)[1]);
      notifier.selectSuspect('s0');
      notifier.tapCell(a);
      notifier.selectSuspect('s1');
      notifier.tapCell(b);
      await Future<void>.delayed(Duration.zero);

      notifier.resume(repo.loadActiveGame()!);
      expect(container.read(gameControllerProvider)!.notes, {
        's0': {a},
        's1': {b},
      });
    });
  });

  test(
    'legacy 6x6 save resumes on its stored grid, not the new knob (issue #93)',
    () async {
      final container = await makeContainer();
      addTearDown(container.dispose);
      final repo = container.read(prefsRepositoryProvider);

      // A pre-change in-progress 6x6 case stamped difficulty.standard.
      await repo.saveActiveGame(
        SavedGame(
          murderCase: legacyStandardCase,
          isDaily: false,
          dailyDate: '',
          board: BoardSnapshot(
            placed: {'s1': legacyStandardCase.solution['s1']!},
            xMarks: {},
            elapsed: const Duration(seconds: 5),
            hintsUsed: 0,
            wrongAccusations: 0,
          ),
        ),
      );

      final notifier = container.read(gameControllerProvider.notifier);
      notifier.resume(repo.loadActiveGame()!);
      final state = container.read(gameControllerProvider)!;
      expect(state.phase, GamePhase.playing);
      expect(state.murderCase.gridSize, 6);
      expect(state.placed['s1'], legacyStandardCase.solution['s1']);

      // The restored board accepts moves across the whole stored 6x6 grid.
      notifier.selectSuspect('s2');
      notifier.tapCell(legacyStandardCase.solution['s2']!);
      expect(
        container.read(gameControllerProvider)!.placed['s2'],
        legacyStandardCase.solution['s2'],
      );
    },
  );

  test(
    'hints: placement locks a correct guest; third hint is a no-op',
    () async {
      final container = await makeContainer();
      addTearDown(container.dispose);
      final notifier = container.read(gameControllerProvider.notifier);
      notifier.startNewCase(Difficulty.easy, seed: 3);

      notifier.hintPlacement();
      var state = container.read(gameControllerProvider)!;
      expect(state.hintsUsed, 1);
      final hintedSuspect = state.placed.keys.single;
      expect(state.placed[hintedSuspect], fixedCase.solution[hintedSuspect]);
      expect(state.lockedSuspects, {hintedSuspect});

      // Locked guest cannot be removed by tapping.
      notifier.selectSuspect(hintedSuspect);
      notifier.setTool(BoardTool.place);
      notifier.tapCell(state.placed[hintedSuspect]!);
      expect(
        container
            .read(gameControllerProvider)!
            .placed
            .containsKey(hintedSuspect),
        isTrue,
      );

      notifier.hintPlacement();
      notifier.hintPlacement();
      state = container.read(gameControllerProvider)!;
      expect(state.hintsUsed, 2, reason: 'only two hints per game');
    },
  );

  test(
    'hintEliminate never eliminates the murderer and consumes the budget',
    () async {
      final container = await makeContainer();
      addTearDown(container.dispose);
      final notifier = container.read(gameControllerProvider.notifier);
      notifier.startNewCase(Difficulty.easy, seed: 3);

      // Two elimination hints (the full shared budget of 2).
      notifier.hintEliminate();
      var state = container.read(gameControllerProvider)!;
      expect(state.eliminatedSuspects, isNotEmpty);
      expect(state.eliminatedSuspects.contains(fixedCase.murdererId), isFalse);
      expect(state.hintsUsed, 1);
      final afterFirst = state.eliminatedSuspects.length;

      notifier.hintEliminate();
      state = container.read(gameControllerProvider)!;
      expect(state.hintsUsed, 2);
      expect(state.eliminatedSuspects.length, afterFirst + 1);

      // Budget exhausted: further hints are no-ops.
      notifier.hintEliminate();
      notifier.hintEliminate();
      state = container.read(gameControllerProvider)!;
      expect(state.hintsUsed, 2);
      expect(
        state.eliminatedSuspects.length,
        afterFirst + 1,
        reason: 'no elimination beyond the 2-hint budget',
      );
    },
  );

  test(
    'hintPlacement never double-occupies a cell held by a wrong guest',
    () async {
      final container = await makeContainer();
      addTearDown(container.dispose);
      final notifier = container.read(gameControllerProvider.notifier);
      notifier.startNewCase(Difficulty.easy, seed: 3);

      // Wrongly place s1 on s0's solution cell.
      notifier.selectSuspect('s1');
      notifier.tapCell(fixedCase.solution['s0']!);
      expect(container.read(gameControllerProvider)!.placed.length, 1);

      notifier.hintPlacement();
      final state = container.read(gameControllerProvider)!;
      final positions = state.placed.values.toSet();
      expect(
        positions.length,
        state.placed.length,
        reason: 'no two suspects may share a cell',
      );
      expect(state.hintsUsed, 1);
      // The wrongly placed guest is untouched (no silent eviction).
      expect(state.placed['s1'], fixedCase.solution['s0']);
    },
  );

  test(
    'hintPlacement reveals the deduction chain in order (issue #133)',
    () async {
      final container = await makeContainer();
      addTearDown(container.dispose);
      final notifier = container.read(gameControllerProvider.notifier);
      notifier.startNewCase(Difficulty.easy, seed: 3);
      final chain = deductionChainOrder(fixedCase)!;

      notifier.hintPlacement();
      var state = container.read(gameControllerProvider)!;
      expect(state.placed[chain[0]], fixedCase.solution[chain[0]]);
      expect(state.lockedSuspects, {chain[0]});
      expect(state.hintsUsed, 1);

      notifier.hintPlacement();
      state = container.read(gameControllerProvider)!;
      expect(state.placed[chain[1]], fixedCase.solution[chain[1]]);
      expect(state.hintsUsed, 2);
    },
  );

  test('with the chain head discovered, the hint reveals the next chain '
      'guest (issue #133)', () async {
    final container = await makeContainer();
    addTearDown(container.dispose);
    final notifier = container.read(gameControllerProvider.notifier);
    notifier.startNewCase(Difficulty.easy, seed: 3);
    final chain = deductionChainOrder(fixedCase)!;

    notifier.selectSuspect(chain[0]);
    notifier.tapCell(fixedCase.solution[chain[0]]!);
    notifier.hintPlacement();

    final state = container.read(gameControllerProvider)!;
    expect(state.placed[chain[1]], fixedCase.solution[chain[1]]);
    expect(state.placed[chain[0]], fixedCase.solution[chain[0]]);
    expect(state.hintsUsed, 1);
  });

  test('with only the second chain guest discovered, the hints reveal '
      'chain[0] then chain[2] (issue #133)', () async {
    final container = await makeContainer();
    addTearDown(container.dispose);
    final notifier = container.read(gameControllerProvider.notifier);
    notifier.startNewCase(Difficulty.easy, seed: 3);
    final chain = deductionChainOrder(fixedCase)!;

    notifier.selectSuspect(chain[1]);
    notifier.tapCell(fixedCase.solution[chain[1]]!);

    notifier.hintPlacement();
    var state = container.read(gameControllerProvider)!;
    expect(state.placed[chain[0]], fixedCase.solution[chain[0]]);
    expect(state.hintsUsed, 1);

    notifier.hintPlacement();
    state = container.read(gameControllerProvider)!;
    expect(state.placed[chain[2]], fixedCase.solution[chain[2]]);
    expect(state.hintsUsed, 2);
  });

  test(
    'a chain guest on a wrong cell is skipped, never moved (issue #133)',
    () async {
      final container = await makeContainer();
      addTearDown(container.dispose);
      final notifier = container.read(gameControllerProvider.notifier);
      notifier.startNewCase(Difficulty.easy, seed: 3);
      final chain = deductionChainOrder(fixedCase)!;
      final wrong = noteCells(fixedCase).first;

      notifier.selectSuspect(chain[0]);
      notifier.tapCell(wrong);
      notifier.hintPlacement();

      final state = container.read(gameControllerProvider)!;
      expect(state.placed[chain[1]], fixedCase.solution[chain[1]]);
      expect(state.placed[chain[0]], wrong, reason: 'the hint never moves');
    },
  );

  test(
    'a chain guest whose true cell is taken is skipped (issue #133)',
    () async {
      final container = await makeContainer();
      addTearDown(container.dispose);
      final notifier = container.read(gameControllerProvider.notifier);
      notifier.startNewCase(Difficulty.easy, seed: 3);
      final chain = deductionChainOrder(fixedCase)!;

      // chain[1] squats chain[0]'s solution cell.
      notifier.selectSuspect(chain[1]);
      notifier.tapCell(fixedCase.solution[chain[0]]!);
      notifier.hintPlacement();

      final state = container.read(gameControllerProvider)!;
      expect(state.placed[chain[0]], isNull, reason: 'skipped');
      expect(state.placed[chain[2]], fixedCase.solution[chain[2]]);
      expect(state.placed[chain[1]], fixedCase.solution[chain[0]]);
      final positions = state.placed.values.toSet();
      expect(positions.length, state.placed.length, reason: 'no shared cell');
    },
  );

  test('no chain guest qualifies: the hint does nothing and uses no hint '
      '(issue #133)', () async {
    final container = await makeContainer();
    addTearDown(container.dispose);
    final notifier = container.read(gameControllerProvider.notifier);
    notifier.startNewCase(Difficulty.easy, seed: 3);
    final chain = deductionChainOrder(fixedCase)!;

    // A full wrong permutation: chain[i] sits on chain[(i+1) mod 5]'s
    // cell, so every guest is on the board and nothing qualifies.
    for (var i = 0; i < chain.length; i++) {
      notifier.selectSuspect(chain[i]);
      notifier.tapCell(fixedCase.solution[chain[(i + 1) % chain.length]]!);
    }
    final before = container.read(gameControllerProvider)!;

    notifier.hintPlacement();

    final state = container.read(gameControllerProvider)!;
    expect(state.hintsUsed, 0);
    expect(state.placed, before.placed);
  });

  test('a case with no chain still hints in case order via resume '
      '(issue #133)', () async {
    final container = await makeContainer();
    addTearDown(container.dispose);
    final repo = container.read(prefsRepositoryProvider);

    // legacyStandardCase has no computable chain (its clue set does not
    // chain-solve), loaded the same way the legacy-save test loads it.
    await repo.saveActiveGame(
      SavedGame(
        murderCase: legacyStandardCase,
        isDaily: false,
        dailyDate: '',
        board: BoardSnapshot(
          placed: {},
          xMarks: {},
          elapsed: const Duration(seconds: 5),
          hintsUsed: 0,
          wrongAccusations: 0,
        ),
      ),
    );

    final notifier = container.read(gameControllerProvider.notifier);
    notifier.resume(repo.loadActiveGame()!);
    notifier.hintPlacement();

    final state = container.read(gameControllerProvider)!;
    expect(state.placed['s0'], legacyStandardCase.solution['s0']);
    expect(state.lockedSuspects, {'s0'});
    expect(state.hintsUsed, 1);
  });

  test('daily: same UTC date yields the identical case', () async {
    final container = await makeContainer();
    addTearDown(container.dispose);
    final notifier = container.read(gameControllerProvider.notifier);
    notifier.startDaily('2026-11-19');
    final first = container.read(gameControllerProvider)!.murderCase;
    // The (date, case) cache write lands before the replay start reads it.
    await Future<void>.delayed(Duration.zero);
    notifier.quit();
    notifier.startDaily('2026-11-19');
    final second = container.read(gameControllerProvider)!.murderCase;
    expect(second.toJson(), equals(first.toJson()));
    expect(container.read(gameControllerProvider)!.isDaily, isTrue);
    expect(container.read(gameControllerProvider)!.dailyDate, '2026-11-19');
  });

  test('revealSolution shows the truth and forfeits the save', () async {
    final container = await makeContainer();
    addTearDown(container.dispose);
    final repo = container.read(prefsRepositoryProvider);
    final notifier = container.read(gameControllerProvider.notifier);
    notifier.startNewCase(Difficulty.easy, seed: 3);
    notifier.selectSuspect('s0');
    notifier.tapCell(fixedCase.solution['s0']!);
    await Future<void>.delayed(Duration.zero);

    notifier.revealSolution();
    final state = container.read(gameControllerProvider)!;
    expect(state.phase, GamePhase.revealed);
    expect(state.placed, fixedCase.solution);
    await Future<void>.delayed(Duration.zero);
    expect(repo.loadActiveGame(), isNull);
  });

  test('quit clears state and save', () async {
    final container = await makeContainer();
    addTearDown(container.dispose);
    final repo = container.read(prefsRepositoryProvider);
    final notifier = container.read(gameControllerProvider.notifier);
    notifier.startNewCase(Difficulty.easy, seed: 3);
    await Future<void>.delayed(Duration.zero);
    notifier.quit();
    expect(container.read(gameControllerProvider), isNull);
    await Future<void>.delayed(Duration.zero);
    expect(repo.loadActiveGame(), isNull);
  });

  test('selectSuspect(null) clears the selection (issue 44)', () async {
    final container = await makeContainer();
    addTearDown(container.dispose);
    final notifier = container.read(gameControllerProvider.notifier);
    notifier.startNewCase(Difficulty.easy, seed: 3);

    notifier.selectSuspect('s0');
    expect(container.read(gameControllerProvider)!.selectedSuspectId, 's0');

    notifier.selectSuspect(null);
    expect(
      container.read(gameControllerProvider)!.selectedSuspectId,
      isNull,
      reason: 're-tapping the selected card must deselect (issue 44)',
    );

    // Deselecting with nothing selected stays null (no toggle-off crash).
    notifier.selectSuspect(null);
    expect(container.read(gameControllerProvider)!.selectedSuspectId, isNull);
  });

  test(
    'selectSuspect is ignored when the phase is not playing (issue 44)',
    () async {
      final container = await makeContainer();
      addTearDown(container.dispose);
      final notifier = container.read(gameControllerProvider.notifier);
      notifier.startNewCase(Difficulty.easy, seed: 3);
      notifier.revealSolution();
      // The reveal compose drops the selection; the guard must keep the state
      // untouched (same instance) for both routing branches afterwards.
      final before = container.read(gameControllerProvider)!;

      notifier.selectSuspect('s1');
      notifier.selectSuspect(null);

      expect(
        container.read(gameControllerProvider),
        same(before),
        reason: 'selection changes are ignored after the game ends',
      );
    },
  );

  test('clearSelection clears only the selection (issue 44)', () async {
    final container = await makeContainer();
    addTearDown(container.dispose);
    final notifier = container.read(gameControllerProvider.notifier);
    notifier.startNewCase(Difficulty.easy, seed: 3);

    notifier.selectSuspect('s0');
    notifier.tapCell(fixedCase.solution['s0']!);
    notifier.selectSuspect('s1');
    notifier.setTool(BoardTool.markX);
    final before = container.read(gameControllerProvider)!;
    expect(before.selectedSuspectId, 's1');
    expect(before.placed, containsPair('s0', fixedCase.solution['s0']));

    final cleared = before.clearSelection();
    expect(cleared.selectedSuspectId, isNull);
    expect(cleared.murderCase, before.murderCase);
    expect(cleared.phase, before.phase);
    expect(cleared.placed, before.placed);
    expect(cleared.xMarks, before.xMarks);
    expect(cleared.lockedSuspects, before.lockedSuspects);
    expect(cleared.tool, before.tool);
    expect(cleared.elapsed, before.elapsed);
    expect(cleared.hintsUsed, before.hintsUsed);
    expect(cleared.wrongAccusations, before.wrongAccusations);
    expect(cleared.isDaily, before.isDaily);
    expect(cleared.dailyDate, before.dailyDate);
    expect(cleared.eliminatedSuspects, before.eliminatedSuspects);

    // copyWith keeps every field for omitted and null args — only
    // clearSelection reaches a null selection (issue 44).
    expect(before.copyWith().selectedSuspectId, 's1');
    expect(before.copyWith().tool, before.tool);
    expect(before.copyWith().elapsed, before.elapsed);
    expect(before.copyWith().phase, before.phase);
    // Passing the null through a typed variable: the explicit-null call is
    // what the pin is about — copyWith treats it as "keep the old value".
    final String? noId = null;
    expect(
      before.copyWith(selectedSuspectId: noId).selectedSuspectId,
      's1',
      reason:
          'copyWith(null) keeps the old value; deselection is '
          'clearSelection()',
    );
    expect(before.copyWith(tool: BoardTool.place).tool, BoardTool.place);
    expect(
      before.copyWith(elapsed: const Duration(seconds: 9)).elapsed,
      const Duration(seconds: 9),
    );
    expect(
      before.copyWith(elapsed: const Duration(seconds: 9)).selectedSuspectId,
      's1',
    );
  });

  test('startNewCase resolves the former exhaust corridor hard seed 111 in window 0 (issue 45, interim #93)', () async {
    final container = await makeContainer();
    addTearDown(container.dispose);
    final notifier = container.read(gameControllerProvider.notifier);

    // Under the pre-#93 cap-10 pool, hard 111 exhausted the whole widened
    // budget and this start exercised generateCaseWithRecovery's retry
    // path (recovered seed 1633640402). The issue-#93 take-all pool
    // dissolved that corridor and the issue-#113 type-anchored pool keeps
    // it dissolved: seed 111 still generates directly in window 0 (stored
    // seed 2080714915, re-measured 2026-11-30 for issue #118's room
    // capacity re-pin) and the user path just plays it.
    notifier.startNewCase(Difficulty.hard, seed: 111);
    final state = container.read(gameControllerProvider)!;
    expect(state.phase, GamePhase.playing);
    expect(
      state.murderCase.seed,
      1929240193, // re-measured 2026-12-04 for issue #98 (hard 9x9, tag 17)
      reason: 'the former corridor seed now plays its window-0 case',
    );
    expect(
      state.murderCase.clues.length,
      inInclusiveRange(Difficulty.hard.minClues, Difficulty.hard.maxClues),
    );
  });

  test(
    'property: seeds across difficulties never crash the user path (issue 45)',
    () async {
      final container = await makeContainer();
      addTearDown(container.dispose);
      final notifier = container.read(gameControllerProvider.notifier);

      // Former derived-mapping exhausts 111/375 (§13, pre-#93 cap-10 pool)
      // now generate directly under the #93 take-all pool; the rest probe
      // normal and unknown ranges. Every start must yield a playable case,
      // never a StateError.
      for (final difficulty in Difficulty.values) {
        for (final seed in const [1, 3, 111, 375, 500, 99991]) {
          notifier.startNewCase(difficulty, seed: seed);
          final state = container.read(gameControllerProvider)!;
          expect(
            state.phase,
            GamePhase.playing,
            reason: '${difficulty.name} seed $seed',
          );
          notifier.quit();
        }
      }
    },
  );

  group('case pool integration (issue 108)', () {
    test('a pinned forced seed bypasses the pool entirely', () async {
      final container = await makeContainer();
      addTearDown(container.dispose);
      final repo = container.read(prefsRepositoryProvider);
      final stocked = poolCase(Difficulty.easy, 77);
      await repo.saveCasePool(
        CasePool(
          byDifficulty: {
            Difficulty.easy: [stocked],
          },
        ),
      );
      final notifier = container.read(gameControllerProvider.notifier);

      // forcedSeedProvider pins seed 3 (seededOverrides): the pool must
      // stay untouched and the start yield the deterministic seed-3 case.
      notifier.startNewCase(Difficulty.easy);
      expect(container.read(gameControllerProvider)!.murderCase, fixedCase);
      expect(repo.loadCasePool().byDifficulty[Difficulty.easy], [stocked]);
    });

    test(
      'an unpinned start pops a pooled case into a fresh-board state',
      () async {
        final (container, repo, calls) = await makePoolContainer();
        addTearDown(container.dispose);
        final a = poolCase(Difficulty.easy, 1);
        final b = poolCase(Difficulty.easy, 2);
        await repo.saveCasePool(
          CasePool(
            byDifficulty: {
              Difficulty.easy: [a, b],
              Difficulty.standard: [
                for (var i = 0; i < 5; i++) poolCase(Difficulty.standard, i),
              ],
              Difficulty.hard: [
                for (var i = 0; i < 5; i++) poolCase(Difficulty.hard, i),
              ],
            },
          ),
        );
        final notifier = container.read(gameControllerProvider.notifier);

        notifier.startNewCase(Difficulty.easy);
        final state = container.read(gameControllerProvider)!;
        expect(state.murderCase, anyOf(a, b));
        expect(state.phase, GamePhase.playing);
        expect(state.placed, isEmpty);
        expect(state.xMarks, isEmpty);
        expect(state.lockedSuspects, isEmpty);
        expect(state.eliminatedSuspects, isEmpty);
        expect(state.elapsed, Duration.zero);
        expect(state.hintsUsed, 0);
        expect(state.wrongAccusations, 0);
        expect(state.isDaily, isFalse);
        expect(state.dailyDate, isNull);

        await pumpEventQueue();
        // The pop left one easy case (< 5) → exactly one refill batch, and
        // the remainder persisted without the picked entry.
        expect(calls, [(Difficulty.easy, 10)]);
        final reloaded = repo.loadCasePool().byDifficulty[Difficulty.easy]!;
        expect(reloaded, hasLength(11));
        expect(reloaded, contains(state.murderCase == a ? b : a));
      },
    );

    test('an empty pool falls back to sync generation and refills', () async {
      final (container, repo, calls) = await makePoolContainer();
      addTearDown(container.dispose);
      final notifier = container.read(gameControllerProvider.notifier);

      notifier.startNewCase(Difficulty.easy);
      final state = container.read(gameControllerProvider)!;
      expect(state.phase, GamePhase.playing);
      expect(
        state.murderCase.clues.length,
        inInclusiveRange(Difficulty.easy.minClues, Difficulty.easy.maxClues),
      );
      expect(
        calls.where((c) => c.$1 == Difficulty.easy),
        [(Difficulty.easy, 10)],
        reason:
            'background refill fired for the empty pool (all three '
            'pools are empty here, so each difficulty gets its own batch)',
      );

      await pumpEventQueue();
      expect(repo.loadCasePool().byDifficulty[Difficulty.easy], hasLength(10));
    });
  });

  group('game history recording (issue 135)', () {
    /// The pinned clock the container overrides [clockProvider] with.
    final pinnedNow = DateTime.utc(2026, 12, 5, 10, 30);

    /// Total archived entries across all difficulties.
    int totalEntries(GameHistory h) =>
        h.byDifficulty.values.fold(0, (n, list) => n + list.length);

    test(
      'a win archives exactly one finished entry with the solved board',
      () async {
        final container = await makeContainer(clock: () => pinnedNow);
        addTearDown(container.dispose);
        final repo = container.read(prefsRepositoryProvider);
        final notifier = container.read(gameControllerProvider.notifier);

        notifier.startNewCase(Difficulty.easy, seed: 3);
        notifier.accuse(fixedCase.murdererId);
        await Future<void>.delayed(Duration.zero);

        final history = repo.loadHistory();
        expect(totalEntries(history), 1);
        final entry = history.byDifficulty[Difficulty.easy]!.single;
        expect(entry.finished, isTrue);
        expect(entry.endedAtUtc, pinnedNow.toIso8601String());
        expect(entry.game.murderCase, fixedCase);
        expect(entry.game.board.placed, fixedCase.solution);
      },
    );

    test(
      'revealSolution archives one not-finished solution-filled entry',
      () async {
        final container = await makeContainer(clock: () => pinnedNow);
        addTearDown(container.dispose);
        final repo = container.read(prefsRepositoryProvider);
        final notifier = container.read(gameControllerProvider.notifier);

        notifier.startNewCase(Difficulty.easy, seed: 3);
        notifier.revealSolution();
        await Future<void>.delayed(Duration.zero);

        final history = repo.loadHistory();
        expect(totalEntries(history), 1);
        final entry = history.byDifficulty[Difficulty.easy]!.single;
        expect(entry.finished, isFalse);
        expect(entry.game.board.placed, fixedCase.solution);
      },
    );

    test(
      'quit archives one not-finished entry with the board as left',
      () async {
        final container = await makeContainer(clock: () => pinnedNow);
        addTearDown(container.dispose);
        final repo = container.read(prefsRepositoryProvider);
        final notifier = container.read(gameControllerProvider.notifier);

        notifier.startNewCase(Difficulty.easy, seed: 3);
        notifier.setTool(BoardTool.markX);
        notifier.tapCell(p(4, 0));
        notifier.quit();
        await Future<void>.delayed(Duration.zero);

        final history = repo.loadHistory();
        expect(totalEntries(history), 1);
        final entry = history.byDifficulty[Difficulty.easy]!.single;
        expect(entry.finished, isFalse);
        expect(entry.game.board.xMarks, {p(4, 0)});
        expect(entry.game.board.placed, isEmpty);
      },
    );

    test('a new case replacing a playing game archives exactly one entry '
        'as left', () async {
      final container = await makeContainer(clock: () => pinnedNow);
      addTearDown(container.dispose);
      final repo = container.read(prefsRepositoryProvider);
      final notifier = container.read(gameControllerProvider.notifier);

      notifier.startNewCase(Difficulty.easy, seed: 3);
      notifier.selectSuspect('s0');
      notifier.tapCell(fixedCase.solution['s0']!);
      notifier.startNewCase(Difficulty.easy, seed: 3);
      await Future<void>.delayed(Duration.zero);

      final history = repo.loadHistory();
      expect(totalEntries(history), 1);
      final entry = history.byDifficulty[Difficulty.easy]!.single;
      expect(entry.finished, isFalse);
      expect(entry.game.board.placed, {'s0': fixedCase.solution['s0']});
    });

    test('the daily case replacing a playing game archives exactly one '
        'entry as left', () async {
      final container = await makeContainer(clock: () => pinnedNow);
      addTearDown(container.dispose);
      final repo = container.read(prefsRepositoryProvider);
      final notifier = container.read(gameControllerProvider.notifier);

      notifier.startNewCase(Difficulty.easy, seed: 3);
      notifier.selectSuspect('s0');
      notifier.tapCell(fixedCase.solution['s0']!);
      notifier.startDaily('2026-12-05');
      await Future<void>.delayed(Duration.zero);

      final history = repo.loadHistory();
      expect(totalEntries(history), 1);
      final entry = history.byDifficulty[Difficulty.easy]!.single;
      expect(entry.finished, isFalse);
      expect(entry.game.board.placed, {'s0': fixedCase.solution['s0']});
    });

    test('a new case replacing only a stored save archives it once', () async {
      final container = await makeContainer(clock: () => pinnedNow);
      addTearDown(container.dispose);
      final repo = container.read(prefsRepositoryProvider);
      final notifier = container.read(gameControllerProvider.notifier);
      final stored = SavedGame(
        murderCase: fixedCase,
        isDaily: false,
        dailyDate: '',
        board: BoardSnapshot(
          placed: {'s1': fixedCase.solution['s1']!},
          xMarks: {p(4, 0)},
          elapsed: const Duration(seconds: 30),
          hintsUsed: 0,
          wrongAccusations: 0,
          eliminatedSuspects: {},
          notes: {},
        ),
      );
      await repo.saveActiveGame(stored);
      expect(container.read(gameControllerProvider), isNull);

      notifier.startNewCase(Difficulty.easy, seed: 3);
      await Future<void>.delayed(Duration.zero);

      final history = repo.loadHistory();
      expect(totalEntries(history), 1);
      final entry = history.byDifficulty[Difficulty.easy]!.single;
      expect(entry.finished, isFalse);
      expect(entry.game, stored);
    });

    test(
      'the daily case replacing only a stored save archives it once',
      () async {
        final container = await makeContainer(clock: () => pinnedNow);
        addTearDown(container.dispose);
        final repo = container.read(prefsRepositoryProvider);
        final notifier = container.read(gameControllerProvider.notifier);
        final stored = SavedGame(
          murderCase: fixedCase,
          isDaily: true,
          dailyDate: '2026-12-04',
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
        await repo.saveActiveGame(stored);
        expect(container.read(gameControllerProvider), isNull);

        notifier.startDaily('2026-12-05');
        await Future<void>.delayed(Duration.zero);

        final history = repo.loadHistory();
        expect(totalEntries(history), 1);
        expect(history.byDifficulty[Difficulty.easy]!.single.game, stored);
      },
    );

    test(
      'a game in play plus a stored save archives exactly one entry',
      () async {
        final container = await makeContainer(clock: () => pinnedNow);
        addTearDown(container.dispose);
        final repo = container.read(prefsRepositoryProvider);
        final notifier = container.read(gameControllerProvider.notifier);

        notifier.startNewCase(Difficulty.easy, seed: 3);
        await Future<void>.delayed(Duration.zero);
        expect(repo.loadActiveGame(), isNotNull);

        notifier.startNewCase(Difficulty.easy, seed: 3);
        await Future<void>.delayed(Duration.zero);
        expect(totalEntries(repo.loadHistory()), 1);
      },
    );

    test('starting with nothing to replace archives nothing', () async {
      final container = await makeContainer(clock: () => pinnedNow);
      addTearDown(container.dispose);
      final repo = container.read(prefsRepositoryProvider);
      final notifier = container.read(gameControllerProvider.notifier);

      notifier.startNewCase(Difficulty.easy, seed: 3);
      await Future<void>.delayed(Duration.zero);
      expect(totalEntries(repo.loadHistory()), 0);
    });

    test('resuming a game archives nothing', () async {
      final container = await makeContainer(clock: () => pinnedNow);
      addTearDown(container.dispose);
      final repo = container.read(prefsRepositoryProvider);
      final notifier = container.read(gameControllerProvider.notifier);
      final stored = SavedGame(
        murderCase: fixedCase,
        isDaily: false,
        dailyDate: '',
        board: BoardSnapshot(
          placed: {'s0': fixedCase.solution['s0']!},
          xMarks: {},
          elapsed: const Duration(seconds: 5),
          hintsUsed: 0,
          wrongAccusations: 0,
          eliminatedSuspects: {},
          notes: {},
        ),
      );
      await repo.saveActiveGame(stored);

      notifier.resume(stored);
      await Future<void>.delayed(Duration.zero);
      expect(totalEntries(repo.loadHistory()), 0);
    });

    test('starting a case after a win archives no second entry', () async {
      final container = await makeContainer(clock: () => pinnedNow);
      addTearDown(container.dispose);
      final repo = container.read(prefsRepositoryProvider);
      final notifier = container.read(gameControllerProvider.notifier);

      notifier.startNewCase(Difficulty.easy, seed: 3);
      notifier.accuse(fixedCase.murdererId);
      await Future<void>.delayed(Duration.zero);
      notifier.startNewCase(Difficulty.easy, seed: 3);
      await Future<void>.delayed(Duration.zero);

      expect(totalEntries(repo.loadHistory()), 1);
    });

    test('starting a case after a reveal archives no second entry', () async {
      final container = await makeContainer(clock: () => pinnedNow);
      addTearDown(container.dispose);
      final repo = container.read(prefsRepositoryProvider);
      final notifier = container.read(gameControllerProvider.notifier);

      notifier.startNewCase(Difficulty.easy, seed: 3);
      notifier.revealSolution();
      await Future<void>.delayed(Duration.zero);
      notifier.startNewCase(Difficulty.easy, seed: 3);
      await Future<void>.delayed(Duration.zero);

      expect(totalEntries(repo.loadHistory()), 1);
    });

    test('quitting with no game archives nothing', () async {
      final container = await makeContainer(clock: () => pinnedNow);
      addTearDown(container.dispose);
      final repo = container.read(prefsRepositoryProvider);
      final notifier = container.read(gameControllerProvider.notifier);

      notifier.quit();
      await Future<void>.delayed(Duration.zero);
      expect(totalEntries(repo.loadHistory()), 0);
    });

    test('quitting after a win (the review-screen exit) archives no second '
        'entry', () async {
      final container = await makeContainer(clock: () => pinnedNow);
      addTearDown(container.dispose);
      final repo = container.read(prefsRepositoryProvider);
      final notifier = container.read(gameControllerProvider.notifier);

      notifier.startNewCase(Difficulty.easy, seed: 3);
      notifier.accuse(fixedCase.murdererId);
      await Future<void>.delayed(Duration.zero);
      notifier.quit();
      await Future<void>.delayed(Duration.zero);

      expect(totalEntries(repo.loadHistory()), 1);
    });

    test('a stored save that does not parse is not archived', () async {
      final container = await makeContainer(clock: () => pinnedNow);
      addTearDown(container.dispose);
      final repo = container.read(prefsRepositoryProvider);
      final notifier = container.read(gameControllerProvider.notifier);
      await repo.saveActiveGame(
        SavedGame(
          murderCase: fixedCase,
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
        ),
      );

      // Corrupt the stored envelope behind the repository's back.
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('murdoku.activeGame', '{"v": 99, "caseData": {}}');
      expect(container.read(gameControllerProvider), isNull);

      notifier.startNewCase(Difficulty.easy, seed: 3);
      await Future<void>.delayed(Duration.zero);
      expect(totalEntries(repo.loadHistory()), 0);
    });
  });
}
