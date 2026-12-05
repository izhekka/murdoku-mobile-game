import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:murdoku/core/item_sets.dart';
import 'package:murdoku/domain/generator/case_factory.dart'
    show casePoolGeneratorTag;
import 'package:murdoku/domain/models.dart';
import 'package:murdoku/storage/prefs_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

Pos p(int row, int col) => (row: row, col: col);

/// Compact 5x5 case fixture with every clue subtype.
MurderCase fixtureCase() => MurderCase(
  seed: 42,
  difficulty: Difficulty.easy,
  rooms: [
    RoomDef(
      id: 'r0',
      name: 'Hall',
      cells: [p(0, 0), p(0, 1), p(0, 2), p(1, 0), p(1, 1)],
    ),
    RoomDef(
      id: 'r1',
      name: 'Library',
      cells: [p(0, 3), p(0, 4), p(1, 2), p(1, 3), p(1, 4)],
    ),
    RoomDef(
      id: 'r2',
      name: 'Kitchen',
      cells: [p(2, 0), p(2, 1), p(2, 2), p(3, 0), p(3, 1)],
    ),
    RoomDef(
      id: 'r3',
      name: 'Cellar',
      cells: [p(2, 3), p(2, 4), p(3, 2), p(3, 3), p(3, 4)],
    ),
    RoomDef(
      id: 'r4',
      name: 'Study',
      cells: [p(4, 0), p(4, 1), p(4, 2), p(4, 3), p(4, 4)],
    ),
  ],
  objects: [
    ObjectDef(id: 'o0', kind: ObjectKind.piano, pos: p(0, 1)),
    ObjectDef(id: 'o1', kind: ObjectKind.clock, pos: p(4, 4)),
  ],
  suspects: List.generate(5, (i) => Suspect(id: 's$i', name: 'Guest $i')),
  victimPos: p(2, 2),
  murdererId: 's2',
  clues: [
    InRoom(suspectId: 's0', roomId: 'r0', negated: false),
    InRoom(suspectId: 's1', roomId: 'r1', negated: true),
    SameRow(suspectId: 's2', targetId: 'V', negated: false),
    SameRow(suspectId: 's0', targetId: 's4', negated: true),
    SameCol(suspectId: 's1', targetId: 's3', negated: false),
    SameCol(suspectId: 's2', targetId: 'V', negated: true),
    DirectionClue(
      suspectId: 's3',
      targetId: 'V',
      direction: Direction.north,
      negated: false,
    ),
    DirectionClue(
      suspectId: 's4',
      targetId: 's0',
      direction: Direction.west,
      negated: true,
    ),
    Beside(suspectId: 's0', targetId: 's1', negated: false),
    Beside(suspectId: 's3', targetId: 's4', negated: true),
    BesideObject(suspectId: 's2', objectId: 'o0', negated: false),
    BesideObject(suspectId: 's4', objectId: 'o1', negated: true),
  ],
  solution: {
    's0': p(0, 0),
    's1': p(1, 4),
    's2': p(2, 1),
    's3': p(3, 3),
    's4': p(4, 2),
  },
);

SavedGame fixtureGame() => SavedGame(
  murderCase: fixtureCase(),
  isDaily: true,
  dailyDate: '2026-11-19',
  board: BoardSnapshot(
    placed: {'s0': p(0, 0), 's2': p(2, 1)},
    xMarks: {p(3, 3), p(4, 4)},
    elapsed: const Duration(seconds: 125),
    hintsUsed: 1,
    wrongAccusations: 2,
    eliminatedSuspects: {'s1'},
  ),
);

void main() {
  late SharedPreferences prefs;
  late PrefsRepository repo;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    return SharedPreferences.getInstance().then((value) {
      prefs = value;
      repo = PrefsRepository(value);
    });
  });

  test('defaults on empty storage', () async {
    expect(repo.loadSettings().themeMode, ThemeMode.system);
    expect(repo.loadSettings().haptics, isTrue);
    expect(repo.loadActiveGame(), isNull);
    final stats = repo.loadStats();
    expect(stats.totalCases, 0);
    expect(stats.solved[Difficulty.easy] ?? 0, 0);
    expect(stats.bestTime[Difficulty.hard] ?? Duration.zero, Duration.zero);
    expect(repo.loadDailyState().lastCompletedDate, '');
    expect(repo.loadDailyState().streak, 0);
  });

  test('settings round-trip', () async {
    await repo.saveSettings(
      const Settings(themeMode: ThemeMode.dark, haptics: false),
    );
    expect(
      repo.loadSettings(),
      const Settings(themeMode: ThemeMode.dark, haptics: false),
    );
  });

  test('skin defaults to sticker on empty storage (issue 23)', () {
    expect(repo.loadSettings().skin, SkinSetting.sticker);
  });

  test('skin JSON round-trip (issue 23)', () async {
    await repo.saveSettings(const Settings(skin: SkinSetting.candy));
    expect(repo.loadSettings(), const Settings(skin: SkinSetting.candy));
    expect(prefs.getString('murdoku.settings'), contains('"skin":"candy"'));
  });

  test('item set defaults to classic and round-trips (issue 137)', () async {
    expect(repo.loadSettings().itemSet, ItemSetSetting.classic);
    await repo.saveSettings(const Settings(itemSet: ItemSetSetting.cozy));
    expect(repo.loadSettings(), const Settings(itemSet: ItemSetSetting.cozy));
    expect(prefs.getString('murdoku.settings'), contains('"itemSet":"cozy"'));
  });

  test('settings json without a known itemSet loads classic (issue 137)', () {
    // Hand-written legacy payload: pre-137 writes carry no 'itemSet' key;
    // an unknown name must degrade, never throw.
    prefs.setString(
      'murdoku.settings',
      '{"themeMode":"dark","haptics":false,"language":"russian",'
          '"skin":"candy","itemSet":"nope"}',
    );
    final s = repo.loadSettings();
    expect(s.itemSet, ItemSetSetting.classic);
    expect(s.skin, SkinSetting.candy);
  });

  test(
    'legacy settings without a skin key resolve to sticker (issue 23)',
    () async {
      const key = 'murdoku.settings';
      await prefs.setString(
        key,
        '{"themeMode":"dark","haptics":true,"language":"russian"}',
      );
      final settings = repo.loadSettings();
      expect(settings.skin, SkinSetting.sticker);
      expect(settings.themeMode, ThemeMode.dark);
      expect(settings.haptics, isTrue);
      expect(settings.language, LanguageSetting.russian);
    },
  );

  test('stats round-trip', () async {
    final stats = Stats()
      ..solved[Difficulty.easy] = 3
      ..bestTime[Difficulty.easy] = const Duration(seconds: 95)
      ..totalTime[Difficulty.easy] = const Duration(minutes: 7)
      ..totalCases = 4;
    await repo.saveStats(stats);
    final loaded = repo.loadStats();
    expect(loaded.solved[Difficulty.easy], 3);
    expect(loaded.bestTime[Difficulty.easy], const Duration(seconds: 95));
    expect(loaded.totalTime[Difficulty.easy], const Duration(minutes: 7));
    expect(loaded.totalCases, 4);
  });

  test('daily state round-trip', () async {
    await repo.saveDailyState(
      const DailyState(lastCompletedDate: '2026-11-18', streak: 7),
    );
    expect(
      repo.loadDailyState(),
      const DailyState(lastCompletedDate: '2026-11-18', streak: 7),
    );
  });

  test('saved game round-trip with full case and board snapshot', () async {
    await repo.saveActiveGame(fixtureGame());
    final loaded = repo.loadActiveGame();
    expect(loaded, isNotNull);
    expect(loaded!.murderCase, fixtureCase());
    expect(loaded.isDaily, isTrue);
    expect(loaded.dailyDate, '2026-11-19');
    expect(loaded.board.placed, fixtureGame().board.placed);
    expect(loaded.board.xMarks, fixtureGame().board.xMarks);
    expect(loaded.board.elapsed, const Duration(seconds: 125));
    expect(loaded.board.hintsUsed, 1);
    expect(loaded.board.wrongAccusations, 2);
    expect(loaded.board.eliminatedSuspects, {'s1'});
  });

  test('clearActiveGame removes the save', () async {
    await repo.saveActiveGame(fixtureGame());
    await repo.clearActiveGame();
    expect(repo.loadActiveGame(), isNull);
  });

  test('saved game round-trips its notes marks (issue 131)', () async {
    final notes = <String, Set<Pos>>{
      's2': {p(1, 1), p(2, 3)},
      's4': {p(0, 2)},
    };
    final game = SavedGame(
      murderCase: fixtureCase(),
      isDaily: false,
      dailyDate: '',
      board: BoardSnapshot(
        placed: {'s0': p(0, 0)},
        xMarks: {},
        elapsed: const Duration(seconds: 10),
        hintsUsed: 0,
        wrongAccusations: 0,
        notes: notes,
      ),
    );
    await repo.saveActiveGame(game);
    expect(repo.loadActiveGame()!.board.notes, notes);
  });

  test(
    'a stored save without a notes key loads with no marks (issue 131)',
    () async {
      final legacy = fixtureGame().toJson();
      (legacy['board'] as Map<String, Object?>).remove('notes');
      await prefs.setString('murdoku.activeGame', jsonEncode(legacy));
      expect(repo.loadActiveGame()!.board.notes, isEmpty);
    },
  );

  test('corrupt settings JSON returns defaults instead of throwing', () async {
    const key = 'murdoku.settings';
    await prefs.setString(key, '{not json');
    expect(repo.loadSettings(), const Settings());
    await prefs.setString(key, '{"themeMode": 42}');
    expect(repo.loadSettings(), const Settings());
    await prefs.setString(key, '[]');
    expect(repo.loadSettings(), const Settings());
  });

  test('corrupt payloads return null instead of throwing', () async {
    const key = 'murdoku.activeGame';
    await prefs.setString(key, '{not json');
    expect(repo.loadActiveGame(), isNull);
    await prefs.setString(key, '{}');
    expect(repo.loadActiveGame(), isNull);
    await prefs.setString(key, '{"v": 99, "caseData": {}}');
    expect(repo.loadActiveGame(), isNull);
  });

  test('saved payload carries version key v: 1', () async {
    await repo.saveActiveGame(fixtureGame());
    expect(prefs.getString('murdoku.activeGame'), contains('"v":1'));
  });

  test(
    'malformed murderCase degrades to null via the catch guard (issue 35)',
    () {
      final payload = <String, Object?>{
        'v': 1,
        'caseData': {'difficulty': 'nope'},
        'board': fixtureGame().board.toJson(),
      };
      expect(SavedGame.tryFromJson(payload), isNull);
    },
  );

  test('missing isDaily/dailyDate keys degrade to the defaults (issue 35)', () {
    final payload = <String, Object?>{
      'v': 1,
      'caseData': fixtureCase().toJson(),
      'board': fixtureGame().board.toJson(),
    };
    final game = SavedGame.tryFromJson(payload);
    expect(game, isNotNull);
    expect(game!.isDaily, isFalse);
    expect(game.dailyDate, '');
  });

  test('SavedGame equality compares every field (issue 35)', () {
    final game = fixtureGame();
    final copy = fixtureGame();
    expect(game, copy);
    expect(game.hashCode, copy.hashCode);
    expect(game, isNot(equals(Object())));

    SavedGame withSeed(SavedGame g, int seed) => SavedGame(
      murderCase: g.murderCase.copyWith(seed: seed),
      isDaily: g.isDaily,
      dailyDate: g.dailyDate,
      board: g.board,
    );
    expect(game, isNot(withSeed(game, 43)));

    SavedGame withDaily(SavedGame g, bool isDaily) => SavedGame(
      murderCase: g.murderCase,
      isDaily: isDaily,
      dailyDate: g.dailyDate,
      board: g.board,
    );
    expect(game, isNot(withDaily(game, !game.isDaily)));

    SavedGame withDate(SavedGame g, String date) => SavedGame(
      murderCase: g.murderCase,
      isDaily: g.isDaily,
      dailyDate: date,
      board: g.board,
    );
    expect(game, isNot(withDate(game, '2026-12-01')));

    SavedGame withHints(SavedGame g, int hints) => SavedGame(
      murderCase: g.murderCase,
      isDaily: g.isDaily,
      dailyDate: g.dailyDate,
      board: BoardSnapshot(
        placed: g.board.placed,
        xMarks: g.board.xMarks,
        elapsed: g.board.elapsed,
        hintsUsed: hints,
        wrongAccusations: g.board.wrongAccusations,
      ),
    );
    expect(game, isNot(withHints(game, game.board.hintsUsed + 1)));
  });

  group('case pool (issue 108)', () {
    test('defaults to the empty pool on empty storage', () {
      expect(repo.loadCasePool(), CasePool.empty);
    });

    test('envelope round-trips with v and gen tags', () async {
      final easy = fixtureCase();
      final standard = fixtureCase().copyWith(
        seed: 43,
        difficulty: Difficulty.standard,
      );
      await repo.saveCasePool(
        CasePool(
          byDifficulty: {
            Difficulty.easy: [easy],
            Difficulty.standard: [standard],
          },
        ),
      );
      final loaded = repo.loadCasePool();
      expect(loaded.byDifficulty[Difficulty.easy], [easy]);
      expect(loaded.byDifficulty[Difficulty.standard], [standard]);
      expect(loaded.byDifficulty[Difficulty.hard] ?? const [], isEmpty);
      final raw = prefs.getString('murdoku.casePool')!;
      expect(raw, contains('"v":1'));
      expect(raw, contains('"gen":$casePoolGeneratorTag'));
    });

    test('corrupt payloads degrade to the empty pool', () async {
      const key = 'murdoku.casePool';
      await prefs.setString(key, '{not json');
      expect(repo.loadCasePool(), CasePool.empty);
      await prefs.setString(key, '[]');
      expect(repo.loadCasePool(), CasePool.empty);
      await prefs.setString(key, '{}');
      expect(repo.loadCasePool(), CasePool.empty);
    });

    test('unknown schema version degrades to the empty pool', () async {
      await prefs.setString(
        'murdoku.casePool',
        '{"v": 99, "gen": $casePoolGeneratorTag, "easy": []}',
      );
      expect(repo.loadCasePool(), CasePool.empty);
    });

    test('foreign generator tag discards the pool', () async {
      final envelope = CasePool(
        byDifficulty: {
          Difficulty.easy: [fixtureCase()],
        },
      ).toJson();
      envelope['gen'] = casePoolGeneratorTag + 1;
      await prefs.setString('murdoku.casePool', jsonEncode(envelope));
      expect(repo.loadCasePool(), CasePool.empty);
    });

    test('malformed case entry degrades to the empty pool', () async {
      final envelope = CasePool(
        byDifficulty: {
          Difficulty.easy: [fixtureCase()],
        },
      ).toJson();
      envelope['easy'] = [
        {'difficulty': 'nope'},
      ];
      await prefs.setString('murdoku.casePool', jsonEncode(envelope));
      expect(repo.loadCasePool(), CasePool.empty);
    });

    test('pools with different case lists compare unequal', () {
      final a = CasePool(
        byDifficulty: {
          Difficulty.easy: [fixtureCase()],
        },
      );
      final b = CasePool(
        byDifficulty: {
          Difficulty.easy: [fixtureCase().copyWith(seed: 43)],
        },
      );
      final missingPool = CasePool.empty;
      expect(a, isNot(b));
      expect(a, isNot(missingPool));
      // A missing key equals an explicitly empty list for that difficulty.
      expect(
        CasePool(byDifficulty: {Difficulty.easy: const <MurderCase>[]}),
        missingPool,
      );
    });

    test('equal pools hash equal regardless of key insertion order', () {
      // == is order-insensitive (_poolsEqual walks Difficulty.values), so
      // the hash must be too — canonical difficulty order, not map order.
      final easy = [fixtureCase()];
      final standard = [fixtureCase().copyWith(seed: 43)];
      final a = CasePool(
        byDifficulty: {Difficulty.easy: easy, Difficulty.standard: standard},
      );
      final b = CasePool(
        byDifficulty: {
          Difficulty.standard: [...standard],
          Difficulty.easy: [...easy],
        },
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    test(
      'an envelope stored for a foreign item set is rejected (issue 137)',
      () async {
        final pool = CasePool(
          byDifficulty: {
            Difficulty.easy: [fixtureCase()],
          },
        );
        await repo.saveCasePool(pool);
        // The classic default matches a legacy envelope with no 'set' key.
        expect(repo.loadCasePool(), pool);
        expect(repo.loadCasePool(itemSet: ItemSetSetting.cozy), CasePool.empty);

        await repo.saveCasePool(pool, itemSet: ItemSetSetting.cozy);
        expect(prefs.getString('murdoku.casePool'), contains('"set":"cozy"'));
        expect(repo.loadCasePool(itemSet: ItemSetSetting.cozy), pool);
        expect(repo.loadCasePool(), CasePool.empty);
      },
    );

    test(
      'a legacy pool envelope without the set key loads classic (137)',
      () async {
        final c = fixtureCase();
        await prefs.setString(
          'murdoku.casePool',
          '{"v":1,"gen":$casePoolGeneratorTag,'
              '"easy":[${jsonEncode(c.toJson())}]}',
        );
        expect(
          repo.loadCasePool(),
          CasePool(
            byDifficulty: {
              Difficulty.easy: [c],
            },
          ),
        );
      },
    );
  });

  group('daily case cache (issue 136)', () {
    test('defaults to null on empty storage', () {
      expect(repo.loadDailyCase(), isNull);
    });

    test('envelope round-trips with v and gen tags', () async {
      final cached = DailyCaseCache(
        date: '2026-11-19',
        murderCase: fixtureCase(),
      );
      await repo.saveDailyCase(cached);
      expect(repo.loadDailyCase(), cached);
      final raw = prefs.getString('murdoku.dailyCase')!;
      expect(raw, contains('"v":1'));
      expect(raw, contains('"gen":$casePoolGeneratorTag'));
      expect(raw, contains('"date":"2026-11-19"'));
    });

    test(
      'an envelope stored for a foreign item set is rejected (issue 137)',
      () async {
        final cached = DailyCaseCache(
          date: '2026-11-19',
          murderCase: fixtureCase(),
        );
        await repo.saveDailyCase(cached);
        // The classic default matches a legacy envelope with no 'set' key.
        expect(repo.loadDailyCase(), cached);
        expect(repo.loadDailyCase(itemSet: ItemSetSetting.cozy), isNull);

        await repo.saveDailyCase(cached, itemSet: ItemSetSetting.cozy);
        expect(prefs.getString('murdoku.dailyCase'), contains('"set":"cozy"'));
        expect(repo.loadDailyCase(itemSet: ItemSetSetting.cozy), cached);
        expect(repo.loadDailyCase(), isNull);
      },
    );

    test(
      'a legacy daily envelope without the set key loads classic (137)',
      () async {
        final c = fixtureCase();
        await prefs.setString(
          'murdoku.dailyCase',
          '{"v":1,"gen":$casePoolGeneratorTag,"date":"2026-11-19",'
              '"caseData":${jsonEncode(c.toJson())}}',
        );
        expect(
          repo.loadDailyCase(),
          DailyCaseCache(date: '2026-11-19', murderCase: c),
        );
      },
    );

    test('corrupt payloads degrade to null', () async {
      const key = 'murdoku.dailyCase';
      await prefs.setString(key, '{not json');
      expect(repo.loadDailyCase(), isNull);
      await prefs.setString(key, '[]');
      expect(repo.loadDailyCase(), isNull);
      await prefs.setString(key, '{}');
      expect(repo.loadDailyCase(), isNull);
    });

    test('unknown schema version degrades to null', () async {
      await prefs.setString(
        'murdoku.dailyCase',
        '{"v": 99, "gen": $casePoolGeneratorTag, '
            '"date": "2026-11-19", "caseData": {}}',
      );
      expect(repo.loadDailyCase(), isNull);
    });

    test('foreign generator tag discards the cache', () async {
      final envelope = DailyCaseCache(
        date: '2026-11-19',
        murderCase: fixtureCase(),
      ).toJson();
      envelope['gen'] = casePoolGeneratorTag + 1;
      await prefs.setString('murdoku.dailyCase', jsonEncode(envelope));
      expect(repo.loadDailyCase(), isNull);
    });

    test('malformed murderCase degrades to null', () async {
      final envelope = DailyCaseCache(
        date: '2026-11-19',
        murderCase: fixtureCase(),
      ).toJson();
      envelope['caseData'] = {'difficulty': 'nope'};
      expect(DailyCaseCache.tryFromJson(envelope), isNull);
    });

    test('non-string date degrades to null', () async {
      final envelope = DailyCaseCache(
        date: '2026-11-19',
        murderCase: fixtureCase(),
      ).toJson();
      envelope['date'] = 5;
      expect(DailyCaseCache.tryFromJson(envelope), isNull);
    });

    test('empty date degrades to null', () async {
      final envelope = DailyCaseCache(
        date: '2026-11-19',
        murderCase: fixtureCase(),
      ).toJson();
      envelope['date'] = '';
      expect(DailyCaseCache.tryFromJson(envelope), isNull);
    });

    test('equality compares date and case', () {
      final a = DailyCaseCache(date: '2026-11-19', murderCase: fixtureCase());
      final copy = DailyCaseCache(
        date: '2026-11-19',
        murderCase: fixtureCase(),
      );
      final otherDate = DailyCaseCache(
        date: '2026-11-20',
        murderCase: fixtureCase(),
      );
      final otherCase = DailyCaseCache(
        date: '2026-11-19',
        murderCase: fixtureCase().copyWith(seed: 43),
      );
      expect(a, copy);
      expect(a.hashCode, copy.hashCode);
      expect(a, isNot(otherDate));
      expect(a, isNot(otherCase));
    });
  });

  group('game history (issue 135)', () {
    HistoryEntry entry(int id, {bool finished = false}) => HistoryEntry(
      id: id,
      endedAtUtc: '2026-12-04T10:0$id:00.000Z',
      finished: finished,
      game: fixtureGame(),
    );

    test('defaults to an empty history on empty storage', () {
      expect(repo.loadHistory(), GameHistory.empty);
    });

    test('round-trips one entry per difficulty', () async {
      final history = GameHistory(
        byDifficulty: {
          Difficulty.easy: [entry(1, finished: true)],
          Difficulty.standard: [entry(2)],
          Difficulty.hard: [entry(3), entry(4, finished: true)],
        },
      );
      await repo.saveHistory(history);
      final fresh = PrefsRepository(prefs);
      final loaded = fresh.loadHistory();
      expect(loaded.byDifficulty[Difficulty.easy]!.single.id, 1);
      expect(loaded.byDifficulty[Difficulty.easy]!.single.finished, isTrue);
      expect(loaded.byDifficulty[Difficulty.easy]!.single.game, fixtureGame());
      expect(
        loaded.byDifficulty[Difficulty.easy]!.single.endedAtUtc,
        '2026-12-04T10:01:00.000Z',
      );
      expect(loaded.byDifficulty[Difficulty.standard]!.single.id, 2);
      expect(loaded.byDifficulty[Difficulty.hard]!.map((e) => e.id), [3, 4]);
      expect(prefs.getString('murdoku.history'), contains('"v":1'));
    });

    test('maxId scans every difficulty', () {
      expect(GameHistory.empty.maxId, 0);
      final history = GameHistory(
        byDifficulty: {
          Difficulty.easy: [entry(3)],
          Difficulty.hard: [entry(9)],
        },
      );
      expect(history.maxId, 9);
    });

    test('corrupt payloads degrade to an empty history', () async {
      const key = 'murdoku.history';
      await prefs.setString(key, '{not json');
      expect(repo.loadHistory(), GameHistory.empty);
      await prefs.setString(key, '[]');
      expect(repo.loadHistory(), GameHistory.empty);
      await prefs.setString(key, '{}');
      expect(repo.loadHistory(), GameHistory.empty);
    });

    test('unknown schema version degrades to an empty history', () async {
      await prefs.setString('murdoku.history', '{"v": 99, "easy": []}');
      expect(repo.loadHistory(), GameHistory.empty);
    });

    test(
      'an all-empty known-version payload degrades to an empty history',
      () async {
        await prefs.setString(
          'murdoku.history',
          '{"v": 1, "easy": [], "standard": [], "hard": []}',
        );
        expect(repo.loadHistory(), GameHistory.empty);
      },
    );

    test('an entry with a malformed game is skipped, the rest loads', () async {
      final good = HistoryEntry(
        id: 5,
        endedAtUtc: '2026-12-04T10:00:00.000Z',
        finished: false,
        game: fixtureGame(),
      ).toJson();
      final bad = HistoryEntry(
        id: 6,
        endedAtUtc: '2026-12-04T11:00:00.000Z',
        finished: false,
        game: fixtureGame(),
      ).toJson()..['game'] = {'difficulty': 'nope'};
      await prefs.setString(
        'murdoku.history',
        jsonEncode({
          'v': 1,
          'easy': [good, bad],
        }),
      );
      final loaded = repo.loadHistory();
      expect(loaded.byDifficulty[Difficulty.easy]!.single.id, 5);
    });

    test('resetProgress removes the history key', () async {
      await repo.saveHistory(
        GameHistory(
          byDifficulty: {
            Difficulty.easy: [entry(1)],
          },
        ),
      );
      await repo.resetProgress();
      expect(repo.loadHistory(), GameHistory.empty);
    });
  });

  test('Stats equality compares counters, maps and lengths (issue 35)', () {
    final a = Stats();
    final b = Stats();
    expect(a, b);

    a.solved[Difficulty.easy] = 3;
    expect(a, isNot(b));
    b.solved[Difficulty.easy] = 3;
    expect(a, b);

    a.bestTime[Difficulty.easy] = const Duration(seconds: 40);
    expect(a, isNot(b));
    b.bestTime[Difficulty.easy] = const Duration(seconds: 41);
    expect(a, isNot(b));
    b.bestTime[Difficulty.easy] = const Duration(seconds: 40);
    expect(a, b);

    // A duration map with a different key count is never equal (the length
    // guard fires before any value comparison).
    final c = Stats();
    c.solved[Difficulty.easy] = 3;
    expect(c.bestTime.length, isNot(a.bestTime.length));
    expect(c, isNot(a));

    a.totalCases = 7;
    expect(a, isNot(b));
  });
}
// RED (I-3): corrupt settings JSON must return defaults, never throw.
