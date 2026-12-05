import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:murdoku/domain/board_rules.dart' show BoardTool, canPlace;
import 'package:murdoku/domain/deduction_engine.dart' show deductionChainOrder;
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/models.dart';
import 'package:murdoku/state/case_pool.dart';
import 'package:murdoku/state/history_controller.dart';
import 'package:murdoku/state/providers.dart';
import 'package:murdoku/state/settings_controller.dart';
import 'package:murdoku/storage/prefs_repository.dart';

enum GamePhase { playing, won, revealed }

class GameState {
  const GameState({
    required this.murderCase,
    required this.phase,
    required this.placed,
    required this.xMarks,
    required this.lockedSuspects,
    required this.selectedSuspectId,
    required this.tool,
    required this.notes,
    required this.elapsed,
    required this.hintsUsed,
    required this.wrongAccusations,
    required this.isDaily,
    required this.dailyDate,
    required this.eliminatedSuspects,
  });

  final MurderCase murderCase;
  final GamePhase phase;
  final Map<String, Pos> placed;
  final Set<Pos> xMarks;
  final Set<String> lockedSuspects; // Hint A placements cannot be moved
  final String? selectedSuspectId;
  final BoardTool tool;
  final Map<String, Set<Pos>> notes; // Notes mode: guest id -> marked cells
  final Duration elapsed;
  final int hintsUsed;
  final int wrongAccusations;
  final bool isDaily;
  final String? dailyDate; // the UTC date the daily was STARTED
  final Set<String> eliminatedSuspects;

  GameState copyWith({
    GamePhase? phase,
    String? selectedSuspectId,
    BoardTool? tool,
    Duration? elapsed,
  }) => GameState(
    murderCase: murderCase,
    phase: phase ?? this.phase,
    placed: placed,
    xMarks: xMarks,
    lockedSuspects: lockedSuspects,
    selectedSuspectId: selectedSuspectId ?? this.selectedSuspectId,
    tool: tool ?? this.tool,
    notes: notes,
    elapsed: elapsed ?? this.elapsed,
    hintsUsed: hintsUsed,
    wrongAccusations: wrongAccusations,
    isDaily: isDaily,
    dailyDate: dailyDate,
    eliminatedSuspects: eliminatedSuspects,
  );

  /// Explicit deselect path: copyWith treats a null `selectedSuspectId`
  /// argument as "keep the old value" (issue 44), so reaching a null
  /// selection goes through [clearSelection].
  GameState clearSelection() => GameState(
    murderCase: murderCase,
    phase: phase,
    placed: placed,
    xMarks: xMarks,
    lockedSuspects: lockedSuspects,
    selectedSuspectId: null,
    tool: tool,
    notes: notes,
    elapsed: elapsed,
    hintsUsed: hintsUsed,
    wrongAccusations: wrongAccusations,
    isDaily: isDaily,
    dailyDate: dailyDate,
    eliminatedSuspects: eliminatedSuspects,
  );
}

/// Drives one active case. Null state means no active game (home screen).
class GameNotifier extends Notifier<GameState?> {
  late MurderCase _case;
  Map<String, Pos> _placed = {};
  Set<Pos> _xMarks = {};
  Set<String> _locked = {};
  Set<String> _eliminated = {};
  Map<String, Set<Pos>> _notes = {};
  Duration _elapsed = Duration.zero;
  BoardTool _tool = BoardTool.place;
  int _hintsUsed = 0;
  int _wrongAccusations = 0;
  bool _isDaily = false;
  String _dailyDate = '';

  /// Deep copy of a notes map: the state must not alias the mutable
  /// backing fields (same discipline as `Map.of(_placed)`).
  Map<String, Set<Pos>> _notesCopyOf(Map<String, Set<Pos>> notes) => {
    for (final e in notes.entries) e.key: Set.of(e.value),
  };

  @override
  GameState? build() => null;

  GameState? get _state => state;

  /// Starts a fresh case on a runtime-drawn (or forced/test) seed. With no
  /// pinned seed and a stocked pool (issue 108), the start is served by a
  /// random pop from the pool; an empty pool keeps today's synchronous
  /// generation and triggers the background refill. Pinned seeds
  /// ([forcedSeedProvider], integration tests) bypass the pool entirely —
  /// determinism preserved. Both sync paths route through
  /// [generateCaseWithRecovery] so a seed the generator's budget cannot
  /// satisfy (issue 45) retries instead of crashing the start flow.
  void startNewCase(Difficulty difficulty, {int? seed}) {
    final forced = seed ?? ref.read(forcedSeedProvider);
    if (forced != null) {
      _startSync(difficulty, forced);
      return;
    }
    if (_takePooled(difficulty)) return;
    _startSync(difficulty, Random().nextInt(1 << 30));
    _refillInBackground();
  }

  /// Today's synchronous start, unchanged (issue 108 pool fallback). The
  /// case generates for the active item set (issue 137).
  void _startSync(Difficulty difficulty, int seed) {
    _start(
      generateCaseWithRecovery(
        difficulty: difficulty,
        seed: seed,
        itemSet: ref.read(settingsControllerProvider).itemSet,
      ),
      isDaily: false,
      dailyDate: '',
    );
  }

  /// Pool hop (issue 108): starts a stored case when the pool has one.
  /// Returns true when the start was served from the pool.
  bool _takePooled(Difficulty difficulty) {
    final pooled = ref
        .read(casePoolControllerProvider.notifier)
        .take(difficulty);
    if (pooled == null) return false;
    _start(pooled, isDaily: false, dailyDate: '');
    return true;
  }

  /// The empty-pool synchronous start just ran; top the pool up in the
  /// background (owner-specified fallback rule, issue 108).
  void _refillInBackground() {
    unawaited(ref.read(casePoolControllerProvider.notifier).maybeRefill());
  }

  /// Starts the daily case for [utcDate] (issue 136, on-demand daily): the
  /// first start of a UTC day generates one random-seeded case and stores
  /// the (date, case) pair in prefs; later starts that day replay the
  /// stored case. Date keying handles clock moves — a stored pair for any
  /// other date is replaced by a fresh generation, so each date gets its
  /// own case and at most the current day's pair remains. Recovery
  /// ([generateCaseWithRecovery]) absorbs the rare exhausted random seed
  /// (issue 45); the seed rides on the stored case ([MurderCase.seed]).
  void startDaily(
    String utcDate, {
    Difficulty difficulty = Difficulty.standard,
  }) {
    final repo = ref.read(prefsRepositoryProvider);
    final itemSet = ref.read(settingsControllerProvider).itemSet;
    final cached = repo.loadDailyCase(itemSet: itemSet);
    if (cached != null && cached.date == utcDate) {
      _start(cached.murderCase, isDaily: true, dailyDate: utcDate);
      return;
    }
    _start(
      generateCaseWithRecovery(
        difficulty: difficulty,
        seed: Random().nextInt(1 << 30),
        itemSet: itemSet,
      ),
      isDaily: true,
      dailyDate: utcDate,
    );
    // Storing the new pair replaces any other day's entry (the prune).
    unawaited(
      repo.saveDailyCase(
        DailyCaseCache(date: utcDate, murderCase: _case),
        itemSet: itemSet,
      ),
    );
  }

  void _start(
    MurderCase c, {
    required bool isDaily,
    required String dailyDate,
  }) {
    _archiveReplacedGame();
    _case = c;
    _placed = {};
    _xMarks = {};
    _locked = {};
    _eliminated = {};
    _notes = {};
    _elapsed = Duration.zero;
    _tool = BoardTool.place;
    _hintsUsed = 0;
    _wrongAccusations = 0;
    _isDaily = isDaily;
    _dailyDate = dailyDate;
    state = _compose(phase: GamePhase.playing);
    _persist();
  }

  GameState _compose({required GamePhase phase, String? selectedSuspectId}) =>
      GameState(
        murderCase: _case,
        phase: phase,
        placed: Map.of(_placed),
        xMarks: Set.of(_xMarks),
        lockedSuspects: Set.of(_locked),
        selectedSuspectId: selectedSuspectId,
        tool: _tool,
        notes: _notesCopyOf(_notes),
        elapsed: _elapsed,
        hintsUsed: _hintsUsed,
        wrongAccusations: _wrongAccusations,
        isDaily: _isDaily,
        dailyDate: _isDaily ? _dailyDate : null,
        eliminatedSuspects: Set.of(_eliminated),
      );

  void resume(SavedGame g) {
    _case = g.murderCase;
    _placed = Map.of(g.board.placed);
    _xMarks = Set.of(g.board.xMarks);
    _locked = {}; // hints are not persisted as locked; board positions are
    _eliminated = Set.of(g.board.eliminatedSuspects);
    _notes = _notesCopyOf(g.board.notes);
    _elapsed = g.board.elapsed;
    _hintsUsed = g.board.hintsUsed;
    _wrongAccusations = g.board.wrongAccusations;
    _isDaily = g.isDaily;
    _dailyDate = g.dailyDate;
    state = _compose(phase: GamePhase.playing);
  }

  void selectSuspect(String? id) {
    final s = _state;
    if (s == null || s.phase != GamePhase.playing) return;
    state = id == null ? s.clearSelection() : s.copyWith(selectedSuspectId: id);
  }

  void setTool(BoardTool tool) {
    final s = _state;
    if (s == null || s.phase != GamePhase.playing) return;
    _tool = tool;
    state = s.copyWith(tool: tool);
  }

  void tapCell(Pos p) {
    final s = _state;
    if (s == null || s.phase != GamePhase.playing) return;
    _tapWithTool(s, p);
  }

  /// Dispatches one board tap per active tool (issue 35 decomposition).
  void _tapWithTool(GameState s, Pos p) => switch (s.tool) {
    BoardTool.place => _tapPlace(s, p),
    BoardTool.markX => _toggleX(s, p),
    BoardTool.notes => _toggleNote(s, p),
  };

  void _tapPlace(GameState s, Pos p) {
    final selected = s.selectedSuspectId;
    if (selected == null) return;
    if (_locked.contains(selected)) return;
    if (_tapOccupied(s, selected, p)) return;
    if (_canPlaceFresh(selected, p)) {
      _xMarks.remove(p);
      // The placed guest's marks go everywhere and every mark in the taken
      // cell goes (issue 131).
      _notes.remove(selected);
      _clearMarksAt(p);
      _placed[selected] = p;
      _afterMove(s);
    }
  }

  /// Handles a tap onto an occupied cell: toggling the selected suspect off
  /// its own cell, no-op on another guest's cell. Returns true when the tap
  /// landed on an occupied cell (fully handled either way).
  bool _tapOccupied(GameState s, String selected, Pos p) {
    final suspectAt = _suspectAt(p);
    if (suspectAt == null) return false;
    if (suspectAt == selected) {
      // Toggle: remove the selected suspect from its own cell.
      _placed.remove(selected);
      _afterMove(s);
    }
    // Tapping a cell occupied by ANOTHER suspect is a no-op.
    return true;
  }

  /// A fresh placement needs the suspect currently unplaced and the cell
  /// legal (remove before re-placing otherwise).
  bool _canPlaceFresh(String selected, Pos p) =>
      !_placed.containsKey(selected) && canPlace(_case, _placed, selected, p);

  /// The suspect sitting at [p], or null when the cell is guest-free.
  String? _suspectAt(Pos p) {
    for (final entry in _placed.entries) {
      if (entry.value == p) return entry.key;
    }
    return null;
  }

  void _toggleX(GameState s, Pos p) {
    if (_placed.values.contains(p)) return; // never mark a suspect cell
    if (!_xMarks.remove(p)) {
      _xMarks.add(p);
      _clearMarksAt(p); // a mark and an X never share a cell (issue 131)
    }
    _afterMove(s);
  }

  /// Notes-mode toggle (issue 131): the selected unplaced guest's mark on
  /// [p] flips. Refused with no selection, a placed selected guest, on the
  /// victim cell and on a cell with a placed guest.
  void _toggleNote(GameState s, Pos p) {
    final selected = s.selectedSuspectId;
    if (selected == null) return;
    if (!_noteTargetable(selected, p)) return;
    if (_unmark(selected, p)) {
      _afterMove(s);
      return;
    }
    (_notes[selected] ??= {}).add(p);
    _xMarks.remove(p); // a mark and an X never share a cell
    _afterMove(s);
  }

  /// True when [p] may carry a mark for the unplaced guest [selected]:
  /// not the victim's cell, no placed guest there.
  bool _noteTargetable(String selected, Pos p) =>
      !_placed.containsKey(selected) &&
      p != _case.victimPos &&
      !_placed.values.contains(p);

  /// Removes [p] from [selected]'s marks; true when it was there. A guest
  /// left without marks loses its entry.
  bool _unmark(String selected, Pos p) {
    final marks = _notes[selected];
    if (marks == null || !marks.contains(p)) return false;
    marks.remove(p);
    if (marks.isEmpty) _notes.remove(selected);
    return true;
  }

  /// Drops every mark at [p]; guests left without marks lose their entry.
  void _clearMarksAt(Pos p) => _notes.removeWhere((_, marks) {
    marks.remove(p);
    return marks.isEmpty;
  });

  void hintPlacement() {
    final s = _state;
    if (s == null || s.phase != GamePhase.playing) return;
    if (_hintsUsed >= 2) return;
    final unplaced = _firstHintableId();
    if (unplaced == null) return; // board full or every target cell blocked
    final pos = _case.solution[unplaced]!;
    _xMarks.remove(pos);
    _notes.remove(unplaced); // hint placement clears marks like a hand one
    _clearMarksAt(pos);
    _placed[unplaced] = pos;
    _locked.add(unplaced);
    _hintsUsed++;
    _afterMove(s);
  }

  /// Only guests whose solution cell is free (never evict a wrongly placed
  /// guest — that would double-occupy a cell and corrupt the board). Walks
  /// the deduction chain (issue #133) so each hint is the next guest the
  /// clue cards force; case order when no chain is computable.
  String? _firstHintableId() {
    final order =
        deductionChainOrder(_case) ?? _case.suspects.map((x) => x.id).toList();
    for (final id in order) {
      final pos = _case.solution[id]!;
      if (!_placed.containsKey(id) && !_placed.values.contains(pos)) {
        return id;
      }
    }
    return null;
  }

  void hintEliminate() {
    final s = _state;
    if (s == null || s.phase != GamePhase.playing) return;
    if (_hintsUsed >= 2) return; // shared budget with Hint A
    final innocents = _innocentIds();
    if (innocents.isEmpty) return;
    innocents.shuffle();
    _eliminated.add(innocents.first);
    _hintsUsed++;
    _afterMove(s);
  }

  /// Guests that are neither the murderer nor already eliminated.
  List<String> _innocentIds() => _case.suspects
      .map((x) => x.id)
      .where((id) => id != _case.murdererId && !_eliminated.contains(id))
      .toList();

  /// Returns true when [suspectId] is the murderer (game won).
  bool accuse(String suspectId) {
    final s = _state;
    if (s == null || s.phase != GamePhase.playing) return false;
    if (suspectId == _case.murdererId) {
      // Issue 132: lay out the full solution so a win on an incomplete or
      // wrong board leaves something to review (same assignment as
      // revealSolution).
      _placed = Map.of(_case.solution);
      _xMarks = {};
      _notes = {};
      state = _compose(phase: GamePhase.won);
      _archive(finished: true, game: _saveOf());
      unawaited(ref.read(prefsRepositoryProvider).clearActiveGame());
      return true;
    }
    _wrongAccusations++;
    _afterMove(s);
    return false;
  }

  void revealSolution() {
    final s = _state;
    if (s == null || s.phase != GamePhase.playing) return;
    _placed = Map.of(_case.solution);
    _xMarks = {};
    _notes = {};
    state = _compose(phase: GamePhase.revealed);
    _archive(finished: false, game: _saveOf());
    unawaited(ref.read(prefsRepositoryProvider).clearActiveGame());
  }

  void quit() {
    // Archive only while playing: a won/revealed game was archived at its
    // ending and quitting it must not archive a second entry (issue 135).
    final save = currentSave();
    if (save != null) _archive(finished: false, game: save);
    unawaited(ref.read(prefsRepositoryProvider).clearActiveGame());
    state = null;
  }

  void tick() {
    final s = _state;
    if (s == null || s.phase != GamePhase.playing) return;
    _elapsed += const Duration(seconds: 1);
    state = s.copyWith(elapsed: _elapsed);
    _persist();
  }

  void _afterMove(GameState s) {
    state = _compose(phase: s.phase, selectedSuspectId: s.selectedSuspectId);
    _persist();
  }

  /// Synchronous snapshot of the active game for persistence and UI reads.
  /// Null when no game is running or it is no longer playable.
  SavedGame? currentSave() {
    final s = _state;
    if (s == null || s.phase != GamePhase.playing) return null;
    return _saveOf();
  }

  /// The notifier's current game as a [SavedGame] payload (the fields the
  /// winning/revealed compose leaves in place are the archived board).
  SavedGame _saveOf() => SavedGame(
    murderCase: _case,
    isDaily: _isDaily,
    dailyDate: _dailyDate,
    board: BoardSnapshot(
      placed: Map.of(_placed),
      xMarks: Set.of(_xMarks),
      elapsed: _elapsed,
      hintsUsed: _hintsUsed,
      wrongAccusations: _wrongAccusations,
      eliminatedSuspects: Set.of(_eliminated),
      notes: _notesCopyOf(_notes),
    ),
  );

  /// Archives one game through the history controller (issue 135, ADR
  /// 0022). [HistoryController.record] is synchronous and fires its own
  /// persist.
  void _archive({required bool finished, required SavedGame game}) {
    ref
        .read(historyControllerProvider.notifier)
        .record(
          difficulty: game.murderCase.difficulty,
          finished: finished,
          game: game,
        );
  }

  /// Archives the game [_start] replaces, before any field reset: the
  /// controller's game when it is playing, otherwise the stored save (the
  /// common post-restart path). A stored save that does not parse is not
  /// archived; nothing to replace adds nothing.
  void _archiveReplacedGame() {
    final playing = currentSave();
    if (playing != null) {
      _archive(finished: false, game: playing);
      return;
    }
    final stored = ref.read(prefsRepositoryProvider).loadActiveGame();
    if (stored != null) _archive(finished: false, game: stored);
  }

  void _persist() {
    final save = currentSave();
    if (save == null) return;
    unawaited(ref.read(prefsRepositoryProvider).saveActiveGame(save));
  }
}

final gameControllerProvider = NotifierProvider<GameNotifier, GameState?>(
  GameNotifier.new,
);
