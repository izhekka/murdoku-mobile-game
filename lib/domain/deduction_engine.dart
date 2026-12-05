/// Pure-Dart deduction engine for Murdoku cases (issue #106).
///
/// Verifies — and lets the generator require — that the shipped clue cards,
/// applied step by step, force every guest's exact cell: a chain of
/// deductions from the visible cards alone, never trial-and-error search.
/// The engine keeps a candidate cell set per suspect (a two-word bitmask
/// over g² ≤ 81 cells) and drives it to a fixpoint with:
///
/// 1. clue filters for all nine kinds — the room-, item-room- and target-
///    bearing kinds in both polarities (arc-consistent on the relation: a
///    binary clue filters BOTH involved guests, including while both are
///    unplaced), the object-cell kinds positive-only (negated
///    SoleNearObject is rejected);
/// 2. structural propagation — a placed guest's cell, row and column leave
///    every other unplaced guest's candidates; rooms follow the case shape
///    (issue #118): legacy cases remove the placed guest's room (one guest
///    per room), new cases remove the whole victim's room once someone is
///    placed in it, since that room must hold exactly one guest — the
///    murderer;
/// 3. tiered placement rules ([DeductionTier]): easy = naked + hidden singles;
///    standard/hard add uniqueness probes (a hypothesized placement that
///    leads to a contradiction eliminates that cell).
///
/// Every step is a sound elimination (only entailed conclusions), so a full
/// trace implies a unique solution (`countSolutions == 1`). The engine is
/// deterministic: same input → same trace (fixed iteration order, no rng).
/// The trace is the written solution-hint algorithm; it drives the position
/// hint's order (issue #133) and is still NOT stored in `MurderCase` — it is
/// recomputed where needed. Imports only `models.dart`, so it stays
/// testable in isolation and issue #98 can build on it.
library;

import 'package:murdoku/domain/models.dart';

/// Which placement rules the engine may use (owner-picked tiers, issue #106).
enum DeductionTier {
  /// Tier 1 — naked and hidden singles only (easy). A stall means the case
  /// is not chain-solvable under this tier.
  singles,

  /// Tier 3 — tier 1 plus uniqueness probes when propagation stalls
  /// (standard and hard).
  probes,
}

/// The tier a difficulty generates under: easy stays on the strict tier 1,
/// standard and hard may use uniqueness probes.
DeductionTier deductionTierFor(Difficulty difficulty) =>
    difficulty == Difficulty.easy
    ? DeductionTier.singles
    : DeductionTier.probes;

/// The case's deduction-chain guest order — the position hint's walk order
/// (issue #133): the guest ids of [DeductionEngine] `solve()`'s placement trace,
/// built exactly the way the generator's `_chainSolvable` gate does.
/// Null when the case has no computable chain (`solve()` stalls or the
/// engine rejects the input — a hint must never crash the game, including
/// on saves written by older app versions). The engine is deterministic,
/// so the order is stable; it is computed at hint time, never stored.
List<String>? deductionChainOrder(MurderCase murderCase) {
  try {
    final trace = DeductionEngine(
      gridSize: murderCase.gridSize,
      rooms: murderCase.rooms,
      clues: murderCase.clues,
      suspectIds: [for (final s in murderCase.suspects) s.id],
      victimPos: murderCase.victimPos,
      objects: murderCase.objects,
      tier: deductionTierFor(murderCase.difficulty),
    ).solve();
    return trace?.map((step) => step.guestId).toList();
  } on ArgumentError {
    // The documented rejections: a victim in no room, a negated
    // soleNearObject.
    return null;
  } on StateError {
    // An uncovered grid cell trips a firstWhere inside the environment
    // build, before the ArgumentError victim check runs.
    return null;
  }
}

/// Which rule placed a guest — the trace step's "because".
enum DeductionRule {
  /// The guest's candidate set had shrunk to exactly one cell.
  nakedSingle,

  /// A row/column/room only this unplaced guest could still take.
  hiddenSingle,
}

/// One placed guest in the ordered placement trace.
class DeductionStep {
  const DeductionStep({
    required this.guestId,
    required this.cell,
    required this.rule,
  });

  final String guestId;
  final Pos cell;
  final DeductionRule rule;

  @override
  bool operator ==(Object other) =>
      other is DeductionStep &&
      other.guestId == guestId &&
      other.cell == cell &&
      other.rule == rule;

  @override
  int get hashCode => Object.hash(DeductionStep, guestId, cell, rule);

  @override
  String toString() => '$guestId→(${cell.row},${cell.col}) ${rule.name}';
}

/// Two-word bitmask over g² ≤ 81 candidate cells: bits 0..62 live in [lo],
/// bits 63..80 in [hi] as bit i−63. Cell index = row·g + col. Mutating value
/// ops (intersect/subtract return whether anything changed) so the fixpoint
/// loop can stop exactly when propagation is done.
class _CandidateMask {
  _CandidateMask();

  _CandidateMask._(this.lo, this.hi);

  int lo = 0;
  int hi = 0;

  _CandidateMask copy() => _CandidateMask._(lo, hi);

  bool contains(int i) =>
      i < 63 ? (lo >> i) & 1 == 1 : (hi >> (i - 63)) & 1 == 1;

  void set(int i) {
    if (i < 63) {
      lo |= 1 << i;
    } else {
      hi |= 1 << (i - 63);
    }
  }

  void clear(int i) {
    if (i < 63) {
      lo &= ~(1 << i);
    } else {
      hi &= ~(1 << (i - 63));
    }
  }

  bool get isEmpty => lo == 0 && hi == 0;

  int get length => _popcount(lo) + _popcount(hi);

  /// Intersects in place with [other]; true when anything changed.
  bool intersect(_CandidateMask other) {
    final nLo = lo & other.lo;
    final nHi = hi & other.hi;
    final changed = nLo != lo || nHi != hi;
    lo = nLo;
    hi = nHi;
    return changed;
  }

  /// Removes [other]'s bits in place; true when anything changed.
  bool subtract(_CandidateMask other) {
    final nLo = lo & ~other.lo;
    final nHi = hi & ~other.hi;
    final changed = nLo != lo || nHi != hi;
    lo = nLo;
    hi = nHi;
    return changed;
  }

  /// Set cell indices, ascending.
  List<int> cells(int total) => [
    for (var i = 0; i < total; i++)
      if (contains(i)) i,
  ];
}

/// True when [other] and [cands] share at least one cell.
bool _hits(_CandidateMask cands, _CandidateMask other) =>
    (cands.lo & other.lo) != 0 || (cands.hi & other.hi) != 0;

/// Parallel bit count over a non-negative 64-bit word.
int _popcount(int x) {
  x = x - ((x >> 1) & 0x5555555555555555);
  x = (x & 0x3333333333333333) + ((x >> 2) & 0x3333333333333333);
  x = (x + (x >> 4)) & 0x0f0f0f0f0f0f0f0f;
  return (x * 0x0101010101010101) >>> 56;
}

/// Immutable per-case precomputation: house masks, row/column strip masks,
/// neighbor masks and the init candidate mask. Built once per [DeductionEngine];
/// states are cheap masks over it.
class _CaseEnvironment {
  _CaseEnvironment({
    required int gridSize,
    required List<RoomDef> rooms,
    required this.clues,
    required this.suspectIds,
    required Pos victimPos,
    required List<ObjectDef> objects,
  }) : g = gridSize,
       n = gridSize * gridSize,
       suspectCount = suspectIds.length,
       legacyRooms = rooms.length == gridSize {
    _buildLookups(suspectIds, rooms, objects);
    _buildHouseMasks(rooms);
    final victimRoomIdOf = roomOf(rooms, victimPos);
    if (victimRoomIdOf == null) {
      // A malformed fixture (the generator always seats the victim inside
      // a room) fails loudly instead of with an opaque StateError.
      throw ArgumentError('the victim at $victimPos stands in no room');
    }
    victimRoomMask = roomMask[roomIndexOf[victimRoomIdOf]!];
    _buildRowStrips();
    _buildColStrips();
    _buildNeighborMasks();
    _buildKindMasks();
    _buildCluesAbout();
    _buildInitMask(objects, victimPos);
    _buildCornerMask(rooms);
    victimRow = victimPos.row;
    victimCol = victimPos.col;
    victimBesideMask = neighborMask[victimPos.row * g + victimPos.col];
  }

  final int g;
  final int n;
  final int suspectCount;
  final List<Clue> clues;
  final List<String> suspectIds;

  late final Map<String, int> indexOf;
  late final Map<String, int> roomIndexOf;
  late final Map<String, ObjectDef> objectById;
  late final Map<ObjectKind, List<ObjectDef>> objectsByKind;
  late final List<_CandidateMask> rowMask;
  late final List<_CandidateMask> colMask;
  late final List<_CandidateMask> roomMask;
  late final List<_CandidateMask> cellRowMask;
  late final List<_CandidateMask> cellColMask;
  late final List<_CandidateMask> cellRoomMask;

  /// The victim's room as one mask — the NEW-shape pseudo-house (issue #118).
  late final _CandidateMask victimRoomMask;

  /// True on LEGACY cases (`rooms.length == gridSize`): rooms stayed quota
  /// houses. False on NEW cases: rooms are free except the victim's room,
  /// which holds exactly one guest (issue #118).
  final bool legacyRooms;
  late final List<_CandidateMask> rowsBelow;
  late final List<_CandidateMask> rowsAbove;
  late final List<_CandidateMask> rowsFrom;
  late final List<_CandidateMask> rowsTo;
  late final List<_CandidateMask> colsBelow;
  late final List<_CandidateMask> colsAbove;
  late final List<_CandidateMask> colsFrom;
  late final List<_CandidateMask> colsTo;
  late final List<_CandidateMask> neighborMask;
  late final _CandidateMask initMask;

  /// The cells that are a corner of their room ([isRoomCorner], issue 129).
  late final _CandidateMask cornerMask;
  late final int victimRow;
  late final int victimCol;
  late final _CandidateMask victimBesideMask;

  /// The unary masks of the item kinds and of the seats (issue #113 type
  /// reading): built once per case instead of once per application (issue
  /// #98: a 9×9 generation applied them millions of times).
  late final Map<ObjectKind, _CandidateMask> cellsOfKind;
  late final Map<ObjectKind, _CandidateMask> nearOfKind;
  late final Map<ObjectKind, _CandidateMask> roomsOfKind;
  late final _CandidateMask seatedMask;

  /// Per suspect index, the clues whose application can change once that
  /// guest's candidate cells did (issue #98: a probe's first pass).
  late final List<List<Clue>> cluesAbout;

  Pos posOf(int cell) => (row: cell ~/ g, col: cell % g);

  int cellOf(Pos p) => p.row * g + p.col;

  void _buildLookups(
    List<String> suspectIds,
    List<RoomDef> rooms,
    List<ObjectDef> objects,
  ) {
    indexOf = {for (var i = 0; i < suspectIds.length; i++) suspectIds[i]: i};
    roomIndexOf = {for (var i = 0; i < rooms.length; i++) rooms[i].id: i};
    objectById = {for (final o in objects) o.id: o};
    // Issue 113: object masks are unions over the witness object's KIND, so
    // the instances are grouped once (insertion-ordered — deterministic).
    objectsByKind = <ObjectKind, List<ObjectDef>>{};
    for (final o in objects) {
      objectsByKind.putIfAbsent(o.kind, () => []).add(o);
    }
  }

  /// Full row/column/room masks plus the per-cell house masks the clue
  /// filters and the structural pass use.
  void _buildHouseMasks(List<RoomDef> rooms) {
    rowMask = List.generate(g, (_) => _CandidateMask());
    colMask = List.generate(g, (_) => _CandidateMask());
    roomMask = List.generate(rooms.length, (_) => _CandidateMask());
    cellRowMask = List.generate(n, (_) => _CandidateMask());
    cellColMask = List.generate(n, (_) => _CandidateMask());
    cellRoomMask = List.generate(n, (_) => _CandidateMask());
    for (var cell = 0; cell < n; cell++) {
      final p = posOf(cell);
      rowMask[p.row].set(cell);
      colMask[p.col].set(cell);
      cellRowMask[cell] = rowMask[p.row];
      cellColMask[cell] = colMask[p.col];
      final room = roomIndexOf[rooms.firstWhere((r) => r.contains(p)).id]!;
      roomMask[room].set(cell);
      cellRoomMask[cell] = roomMask[room];
    }
  }

  /// The union of the [take]-selected row masks — a strip along the rows.
  static _CandidateMask _unionOf(
    List<_CandidateMask> houses,
    bool Function(int i) take,
  ) {
    final m = _CandidateMask();
    for (var i = 0; i < houses.length; i++) {
      if (take(i)) {
        m.lo |= houses[i].lo;
        m.hi |= houses[i].hi;
      }
    }
    return m;
  }

  void _buildRowStrips() {
    rowsBelow = [for (var r = 0; r < g; r++) _unionOf(rowMask, (i) => i < r)];
    rowsAbove = [for (var r = 0; r < g; r++) _unionOf(rowMask, (i) => i > r)];
    rowsFrom = [for (var r = 0; r < g; r++) _unionOf(rowMask, (i) => i >= r)];
    rowsTo = [for (var r = 0; r < g; r++) _unionOf(rowMask, (i) => i <= r)];
  }

  void _buildColStrips() {
    colsBelow = [for (var c = 0; c < g; c++) _unionOf(colMask, (i) => i < c)];
    colsAbove = [for (var c = 0; c < g; c++) _unionOf(colMask, (i) => i > c)];
    colsFrom = [for (var c = 0; c < g; c++) _unionOf(colMask, (i) => i >= c)];
    colsTo = [for (var c = 0; c < g; c++) _unionOf(colMask, (i) => i <= c)];
  }

  /// Orthogonal in-grid neighbors per cell (the Manhattan-1 relation).
  void _buildNeighborMasks() {
    neighborMask = List.generate(n, (_) => _CandidateMask());
    for (var row = 0; row < g; row++) {
      for (var col = 0; col < g; col++) {
        final m = neighborMask[row * g + col];
        _link(m, row - 1, col);
        _link(m, row + 1, col);
        _link(m, row, col - 1);
        _link(m, row, col + 1);
      }
    }
  }

  void _link(_CandidateMask m, int r, int c) {
    if (r >= 0 && r < g && c >= 0 && c < g) m.set(r * g + c);
  }

  /// The per-kind masks and the seat mask; needs the room and neighbour
  /// masks.
  void _buildKindMasks() {
    cellsOfKind = {};
    nearOfKind = {};
    roomsOfKind = {};
    for (final entry in objectsByKind.entries) {
      cellsOfKind[entry.key] = _instanceCells(entry.value);
      nearOfKind[entry.key] = _nearCells(entry.value);
      roomsOfKind[entry.key] = _roomsOf(entry.value);
    }
    seatedMask = _CandidateMask();
    for (final o in objectById.values) {
      if (o.occupiable) seatedMask.set(cellOf(o.pos));
    }
  }

  /// The union of a kind's instance cells (issue 113).
  _CandidateMask _instanceCells(List<ObjectDef> instances) {
    final m = _CandidateMask();
    for (final obj in instances) {
      m.set(cellOf(obj.pos));
    }
    return m;
  }

  /// The NearObject neighbourhood of a KIND (issue 113): the union over the
  /// instances of their same-room orthogonal neighbours — behind a wall is
  /// not near, and the instance's own cell is not near (that is OnObject).
  _CandidateMask _nearCells(List<ObjectDef> instances) {
    final m = _CandidateMask();
    for (final obj in instances) {
      final cell = cellOf(obj.pos);
      final room = cellRoomMask[cell];
      final nb = neighborMask[cell];
      m.lo |= nb.lo & room.lo;
      m.hi |= nb.hi & room.hi;
    }
    return m;
  }

  /// The union of a kind's rooms (ADR 0004).
  _CandidateMask _roomsOf(List<ObjectDef> instances) {
    final m = _CandidateMask();
    for (final obj in instances) {
      final room = cellRoomMask[cellOf(obj.pos)];
      m.lo |= room.lo;
      m.hi |= room.hi;
    }
    return m;
  }

  void _buildCluesAbout() {
    cluesAbout = [
      for (var i = 0; i < suspectIds.length; i++)
        [
          for (final clue in clues)
            if (_readsCellsOf(clue, suspectIds[i])) clue,
        ],
    ];
  }

  void _buildCornerMask(List<RoomDef> rooms) {
    cornerMask = _CandidateMask();
    for (var i = 0; i < n; i++) {
      if (isRoomCorner(rooms, posOf(i))) cornerMask.set(i);
    }
  }

  /// Init candidates: every cell except the victim's and blocking cells
  /// (occupiable furniture keeps its cell — a guest may sit there).
  void _buildInitMask(List<ObjectDef> objects, Pos victimPos) {
    initMask = _CandidateMask();
    for (var i = 0; i < n; i++) {
      initMask.set(i);
    }
    initMask.clear(victimPos.row * g + victimPos.col);
    for (final o in objects) {
      if (!o.occupiable) initMask.clear(o.pos.row * g + o.pos.col);
    }
  }
}

/// Mutable deduction state: candidate masks per suspect, placed flags and
/// the ordered trace. Placed guests keep their single-cell mask, so later
/// clue-filter passes can still test a placement against relational clues
/// (a conflict surfaces as an empty mask — a contradiction).
class _DeductionState {
  _DeductionState(this.environment)
    : cands = [
        for (var i = 0; i < environment.suspectCount; i++)
          environment.initMask.copy(),
      ],
      placed = List<bool>.filled(environment.suspectCount, false),
      placedCell = List<int>.filled(environment.suspectCount, -1),
      trace = [];

  final _CaseEnvironment environment;
  final List<_CandidateMask> cands;
  final List<bool> placed;
  final List<int> placedCell;
  final List<DeductionStep> trace;
  int placedCount = 0;

  _DeductionState copy() {
    final copy = _DeductionState(environment);
    for (var i = 0; i < environment.suspectCount; i++) {
      copy.cands[i] = cands[i].copy();
      copy.placed[i] = placed[i];
      copy.placedCell[i] = placedCell[i];
    }
    copy.placedCount = placedCount;
    return copy;
  }
}

/// The row/column strip masks along one axis, bundled for the direction
/// filters.
typedef _AxisStrips = ({
  List<_CandidateMask> below,
  List<_CandidateMask> above,
  List<_CandidateMask> from,
  List<_CandidateMask> to,
});

/// True when applying [clue] can change once [guest]'s candidate cells did:
/// his own card, a card naming him as target, or an all-guests kind.
bool _readsCellsOf(Clue clue, String guest) =>
    clue.suspectId == guest ||
    clue is AloneInRoom ||
    clue is SoleNearObject ||
    _targetOf(clue) == guest;

/// The target id of the target-bearing kinds; null for the rest.
String? _targetOf(Clue clue) => clue.targetId;

/// The deduction engine: pure input → trace | null (issue #106). One
/// instance precomputes its environment once; [filter] and [solve] start
/// from fresh state each call and never share mutable data.
class DeductionEngine {
  DeductionEngine({
    required int gridSize,
    required List<RoomDef> rooms,
    required List<Clue> clues,
    required List<String> suspectIds,
    required Pos victimPos,
    required List<ObjectDef> objects,
    required this.tier,
  }) : _environment = _CaseEnvironment(
         gridSize: gridSize,
         rooms: rooms,
         clues: clues,
         suspectIds: suspectIds,
         victimPos: victimPos,
         objects: objects,
       );

  final DeductionTier tier;
  final _CaseEnvironment _environment;

  /// The init + clue-filter fixpoint without any placement rule — the
  /// observability seam the filter unit tests assert against (plainly
  /// public, like `ensureCoverage` in case_factory.dart).
  Map<String, Set<Pos>> filter() {
    final state = _DeductionState(_environment);
    var changed = true;
    while (changed) {
      changed = _applyClues(state);
    }
    return {
      for (var i = 0; i < _environment.suspectCount; i++)
        _environment.suspectIds[i]: {
          for (final cell in state.cands[i].cells(_environment.n))
            _environment.posOf(cell),
        },
    };
  }

  /// The tier-1 fixpoint only (clue filters, structural propagation, naked
  /// and hidden singles) — no probes, whatever [tier] says. Returns the
  /// surviving candidate cells per guest and the ids of guests the pass
  /// placed, or null on a contradiction. The observability seam of the
  /// murderer-ambiguity gate (issue 121, ADR 0016).
  ({Map<String, Set<Pos>> candidates, Set<String> placed})? singlesPass() {
    final state = _DeductionState(_environment);
    if (!_propagate(state)) return null;
    return (candidates: _candidateCells(state), placed: _placedIds(state));
  }

  Map<String, Set<Pos>> _candidateCells(_DeductionState state) => {
    for (var i = 0; i < _environment.suspectCount; i++)
      _environment.suspectIds[i]: {
        for (final cell in state.cands[i].cells(_environment.n))
          _environment.posOf(cell),
      },
  };

  Set<String> _placedIds(_DeductionState state) => {
    for (var i = 0; i < _environment.suspectCount; i++)
      if (state.placed[i]) _environment.suspectIds[i],
  };

  /// Solves the case by a chain of deductions under [tier]. Returns the
  /// ordered placement trace — one [DeductionStep] per guest, in placement
  /// order — or null when propagation stalls (or contradicts) before every
  /// guest is placed. Under [DeductionTier.probes] a stall runs uniqueness
  /// probes ([_probeRound]) and the loop repeats while they eliminate
  /// anything. Deterministic.
  List<DeductionStep>? solve() {
    final state = _DeductionState(_environment);
    while (state.placedCount < _environment.suspectCount) {
      if (!_propagate(state) || _stalled(state)) return null;
    }
    return state.trace;
  }

  /// Stalled: guests remain and propagation cannot go on — tier 1 has no
  /// further rule, tier 3 ran one probe round without an elimination
  /// ([_probeRound] is skipped on a just-solved state).
  bool _stalled(_DeductionState state) =>
      state.placedCount < _environment.suspectCount &&
      (tier == DeductionTier.singles || !_probeRound(state));

  // -- propagation ----------------------------------------------------

  /// Drives clue filters, structural propagation and the tier-1 placement
  /// rules to a fixpoint. False = contradiction (an empty candidate mask or
  /// an unfilled house no unplaced guest can cover).
  bool _propagate(_DeductionState state) {
    var changed = true;
    while (changed) {
      changed = _applyClues(state);
      changed = _applyStructural(state) || changed;
      changed = _applySingles(state) || changed;
      if (_dead(state)) return false;
    }
    return true;
  }

  /// A uniqueness probe's propagation (issue #98). The hypothesis state is
  /// a copy of a fixpoint, so its first pass applies only the clues that
  /// read the hypothesized [guest]; when that moves nothing the hypothesis
  /// is consistent, else [_propagate] takes over. The rules are the same
  /// monotone ones, so the fixpoint and every contradiction are those of a
  /// full first pass.
  bool _propagateHypothesis(_DeductionState state, int guest) =>
      !_hypothesisPass(state, guest) ? !_dead(state) : _propagate(state);

  /// One pass over the [cluesAbout] the guest, then structural and singles.
  bool _hypothesisPass(_DeductionState state, int guest) {
    var changed = false;
    for (final clue in _environment.cluesAbout[guest]) {
      changed = _applyClue(state, clue) || changed;
    }
    changed = _applyStructural(state) || changed;
    return _applySingles(state) || changed;
  }

  // -- clue filters ---------------------------------------------------

  /// One full pass over every clue, each applied arc-consistently; true
  /// when any candidate mask changed. Relational clues filter BOTH involved
  /// guests, including while both are unplaced.
  bool _applyClues(_DeductionState state) {
    var changed = false;
    for (final clue in _environment.clues) {
      changed = _applyClue(state, clue) || changed;
    }
    return changed;
  }

  bool _applyClue(_DeductionState state, Clue clue) {
    // Room- and object-anchored kinds are unary masks; the target-bearing
    // kinds resolve their target (victim = known strip, suspect = relation).
    if (clue is InRoom || clue is BesideObject) {
      return _roomAnchored(state, clue);
    }
    final unary = _lineOrSeated(state, clue);
    if (unary != null) return unary;
    final objectCell = _objectCellAnchored(state, clue);
    if (objectCell != null) return objectCell;
    return _targetAnchored(state, clue);
  }

  /// The issue-111 object-cell kinds' deduction; null when [clue] is none
  /// of them, so the caller falls through to the target anchors.
  bool? _objectCellAnchored(_DeductionState state, Clue clue) {
    if (clue is OnObject) return _onObjectAnchored(state, clue);
    if (clue is NearObject) return _nearObjectAnchored(state, clue);
    if (clue is SoleNearObject) return _soleNearAnchored(state, clue);
    return null;
  }

  bool _roomAnchored(_DeductionState state, Clue clue) {
    final si = _environment.indexOf[clue.suspectId]!;
    if (clue is InRoom) {
      return _keep(
        state,
        si,
        _environment.roomMask[_environment.roomIndexOf[clue.roomId]!],
        clue.negated,
      );
    }
    clue as BesideObject;
    // ADR 0004, type-anchored per issue 113: the guest's room must hold
    // some instance of the item's kind — the union of the instances' room
    // masks.
    final kind = _environment.objectById[clue.objectId]!.kind;
    return _keep(state, si, _environment.roomsOfKind[kind]!, clue.negated);
  }

  /// OnObject keeps the union of the kind's instance cells (issue 113) — a
  /// unary mask like the room anchors, negated the same way.
  bool _onObjectAnchored(_DeductionState state, OnObject clue) {
    final si = _environment.indexOf[clue.suspectId]!;
    return _keep(
      state,
      si,
      _environment.cellsOfKind[_kindOf(clue.objectId)]!,
      clue.negated,
    );
  }

  /// NearObject keeps the kind's same-room-neighbour union (issue 113).
  bool _nearObjectAnchored(_DeductionState state, NearObject clue) {
    final si = _environment.indexOf[clue.suspectId]!;
    return _keep(
      state,
      si,
      _environment.nearOfKind[_kindOf(clue.objectId)]!,
      clue.negated,
    );
  }

  /// SoleNearObject (positive only, type reading per issue 113): the card's
  /// guest keeps the kind's NearObject union, every other guest loses
  /// (NearObject union ∪ instance cells). The negated form never ships —
  /// the engine rejects it loudly instead of applying an unsound per-guest
  /// inversion.
  bool _soleNearAnchored(_DeductionState state, SoleNearObject clue) {
    if (clue.negated) {
      throw ArgumentError('negated soleNearObject never ships: $clue');
    }
    final si = _environment.indexOf[clue.suspectId]!;
    final kind = _kindOf(clue.objectId);
    final near = _environment.nearOfKind[kind]!;
    final blocked = _environment.cellsOfKind[kind]!.copy();
    blocked.lo |= near.lo;
    blocked.hi |= near.hi;
    var changed = _keep(state, si, near, false);
    for (var i = 0; i < _environment.suspectCount; i++) {
      if (i == si) continue;
      changed = state.cands[i].subtract(blocked) || changed;
    }
    return changed;
  }

  /// The witness object's kind — the anchor every object mask reads
  /// (issue 113: object cards mean the item type).
  ObjectKind _kindOf(String objectId) =>
      _environment.objectById[objectId]!.kind;

  /// The issue-119 unary kinds ([Seated], [InLine]) and the issue-129
  /// [InCorner] / [AloneInRoom]; null for any other kind. The first three are
  /// plain masks through [_keep]; none narrows rooms.
  bool? _lineOrSeated(_DeductionState state, Clue clue) {
    if (clue is Seated) return _seatedAnchored(state, clue);
    if (clue is InLine) return _lineAnchored(state, clue);
    return _cornerOrAlone(state, clue);
  }

  bool _lineAnchored(_DeductionState state, InLine clue) {
    final houses = clue.isCol ? _environment.colMask : _environment.rowMask;
    return _keep(
      state,
      _environment.indexOf[clue.suspectId]!,
      houses[clue.index],
      clue.negated,
    );
  }

  /// The issue-129 kinds; null for any other kind.
  bool? _cornerOrAlone(_DeductionState state, Clue clue) => switch (clue) {
    InCorner() => _cornerAnchored(state, clue),
    AloneInRoom() => _aloneAnchored(state, clue),
    _ => null,
  };

  bool _cornerAnchored(_DeductionState state, InCorner clue) => _keep(
    state,
    _environment.indexOf[clue.suspectId]!,
    _environment.cornerMask,
    clue.negated,
  );

  /// Arc-consistent AloneInRoom. Positive: a cell of the card's guest
  /// survives while every other guest still has a cell outside its room, and
  /// another guest's cell survives while the card's guest still has a cell
  /// outside that room. Negated: the card's guest keeps the cells whose room
  /// some other guest can still take.
  bool _aloneAnchored(_DeductionState state, AloneInRoom clue) {
    final si = _environment.indexOf[clue.suspectId]!;
    final others = [
      for (var i = 0; i < _environment.suspectCount; i++)
        if (i != si) i,
    ];
    final changed = _aloneSelf(state, si, others, clue.negated);
    return clue.negated ? changed : _aloneOthers(state, si, others) || changed;
  }

  /// The card guest's own cells: drops every cell whose room fails
  /// [_aloneCellOk].
  bool _aloneSelf(
    _DeductionState state,
    int si,
    List<int> others,
    bool negated,
  ) {
    var changed = false;
    for (final c in state.cands[si].cells(_environment.n)) {
      if (_aloneCellOk(state, others, _environment.cellRoomMask[c], negated)) {
        continue;
      }
      state.cands[si].clear(c);
      changed = true;
    }
    return changed;
  }

  /// A card-guest cell in [room] survives when some other guest can still
  /// share the room (negated) or every other guest can still stay out of it.
  bool _aloneCellOk(
    _DeductionState state,
    List<int> others,
    _CandidateMask room,
    bool negated,
  ) => negated
      ? others.any((u) => _hits(state.cands[u], room))
      : others.every((u) => _outside(state.cands[u], room));

  /// Positive AloneInRoom, the other guests' side: a cell survives while the
  /// card's guest still has a cell outside its room.
  bool _aloneOthers(_DeductionState state, int si, List<int> others) {
    var changed = false;
    for (final u in others) {
      for (final c in state.cands[u].cells(_environment.n)) {
        if (_outside(state.cands[si], _environment.cellRoomMask[c])) continue;
        state.cands[u].clear(c);
        changed = true;
      }
    }
    return changed;
  }

  /// True when [cands] holds a cell outside [room].
  bool _outside(_CandidateMask cands, _CandidateMask room) =>
      (cands.lo & ~room.lo) != 0 || (cands.hi & ~room.hi) != 0;

  /// Seated keeps (or, negated, drops) the occupiable cells.
  bool _seatedAnchored(_DeductionState state, Seated clue) => _keep(
    state,
    _environment.indexOf[clue.suspectId]!,
    _environment.seatedMask,
    clue.negated,
  );

  /// Arc-consistent SameRoomAs: a cell survives positive when the other
  /// guest can still take a cell of the same room, negated when the other
  /// guest can still take a cell outside that room.
  bool _relSameRoom(_DeductionState state, int si, int ti, bool negated) {
    final changed = _sameRoomPass(state, si, ti, negated);
    return _sameRoomPass(state, ti, si, negated) || changed;
  }

  bool _sameRoomPass(_DeductionState state, int i, int other, bool negated) {
    final t = state.cands[other];
    var changed = false;
    for (final c in state.cands[i].cells(_environment.n)) {
      final room = _environment.cellRoomMask[c];
      final supported = negated
          ? (t.lo & ~room.lo) != 0 || (t.hi & ~room.hi) != 0
          : _hits(t, room);
      if (!supported) {
        state.cands[i].clear(c);
        changed = true;
      }
    }
    return changed;
  }

  bool _targetAnchored(_DeductionState state, Clue clue) {
    final si = _environment.indexOf[clue.suspectId]!;
    if (clue is SameRoomAs) {
      return _relSameRoom(
        state,
        si,
        _environment.indexOf[clue.targetId]!,
        clue.negated,
      );
    }
    if (clue is SameRow) {
      return _targetRowCol(state, si, clue.targetId, clue.negated, cols: false);
    }
    if (clue is SameCol) {
      return _targetRowCol(state, si, clue.targetId, clue.negated, cols: true);
    }
    if (clue is DirectionClue) {
      return _directionClue(
        state,
        si,
        clue.targetId,
        clue.direction,
        clue.negated,
      );
    }
    clue as Beside;
    return _besideClue(state, si, clue.targetId, clue.negated);
  }

  /// SameRow/SameColumn: the victim's position is known, so the clue
  /// collapses to a unary strip; a suspect target makes it a relational
  /// filter on rows or columns.
  bool _targetRowCol(
    _DeductionState state,
    int si,
    String targetId,
    bool negated, {
    required bool cols,
  }) {
    if (targetId == victimId) {
      final mask = cols
          ? _environment.colMask[_environment.victimCol]
          : _environment.rowMask[_environment.victimRow];
      return _keep(state, si, mask, negated);
    }
    return _relRowCol(
      state,
      si,
      _environment.indexOf[targetId]!,
      negated: negated,
      cols: cols,
    );
  }

  bool _directionClue(
    _DeductionState state,
    int si,
    String targetId,
    Direction d,
    bool negated,
  ) {
    if (targetId == victimId) return _keep(state, si, _victimStrip(d), negated);
    return _relDirection(
      state,
      si,
      _environment.indexOf[targetId]!,
      d,
      negated,
    );
  }

  /// Cells strictly north/south/west/east of the victim.
  _CandidateMask _victimStrip(Direction d) => switch (d) {
    Direction.north => _environment.rowsBelow[_environment.victimRow],
    Direction.south => _environment.rowsAbove[_environment.victimRow],
    Direction.west => _environment.colsBelow[_environment.victimCol],
    Direction.east => _environment.colsAbove[_environment.victimCol],
  };

  bool _besideClue(
    _DeductionState state,
    int si,
    String targetId,
    bool negated,
  ) {
    if (targetId == victimId) {
      return _keep(state, si, _environment.victimBesideMask, negated);
    }
    return _relBeside(state, si, _environment.indexOf[targetId]!, negated);
  }

  /// Positive keeps [mask], negated removes it.
  bool _keep(_DeductionState state, int i, _CandidateMask mask, bool negated) =>
      negated ? state.cands[i].subtract(mask) : state.cands[i].intersect(mask);

  /// The union of the rows (or columns) guest [i] can still take, and how
  /// many distinct houses that is. Empty mask → an empty union, count 0.
  ({_CandidateMask mask, int count}) _span(
    _DeductionState state,
    int i, {
    required bool cols,
  }) {
    final houses = cols ? _environment.colMask : _environment.rowMask;
    final m = _CandidateMask();
    var count = 0;
    for (var h = 0; h < _environment.g; h++) {
      if (_hits(state.cands[i], houses[h])) {
        m.lo |= houses[h].lo;
        m.hi |= houses[h].hi;
        count++;
      }
    }
    return (mask: m, count: count);
  }

  /// First house index guest [i] can still take along an axis; null on an
  /// empty mask (empty spans simply have no strip to keep).
  int? _minHouse(_DeductionState state, int i, bool alongCol) {
    final houses = alongCol ? _environment.colMask : _environment.rowMask;
    for (var h = 0; h < _environment.g; h++) {
      if (_hits(state.cands[i], houses[h])) return h;
    }
    return null;
  }

  /// Last house index guest [i] can still take along an axis; null on an
  /// empty mask.
  int? _maxHouse(_DeductionState state, int i, bool alongCol) {
    final houses = alongCol ? _environment.colMask : _environment.rowMask;
    for (var h = _environment.g - 1; h >= 0; h--) {
      if (_hits(state.cands[i], houses[h])) return h;
    }
    return null;
  }

  /// Arc-consistent SameRow/SameColumn over a suspect pair. Positive: both
  /// guests keep the rows/columns the other can still take. Negated: only a
  /// single-row/column target forbids that house — a target spanning
  /// several houses forbids nothing (every cell keeps a support). Empty
  /// spans eliminate naturally (no support left anywhere).
  bool _relRowCol(
    _DeductionState state,
    int si,
    int ti, {
    required bool negated,
    required bool cols,
  }) {
    final tSpan = _span(state, ti, cols: cols);
    final sSpan = _span(state, si, cols: cols);
    return negated
        ? _rowColNegated(state, si, ti, tSpan, sSpan)
        : _rowColPositive(state, si, ti, tSpan, sSpan);
  }

  bool _rowColPositive(
    _DeductionState state,
    int si,
    int ti,
    ({_CandidateMask mask, int count}) tSpan,
    ({_CandidateMask mask, int count}) sSpan,
  ) {
    final a = _keep(state, si, tSpan.mask, false);
    final b = _keep(state, ti, sSpan.mask, false);
    return a || b;
  }

  bool _rowColNegated(
    _DeductionState state,
    int si,
    int ti,
    ({_CandidateMask mask, int count}) tSpan,
    ({_CandidateMask mask, int count}) sSpan,
  ) {
    final a = tSpan.count == 1 ? _keep(state, si, tSpan.mask, true) : false;
    final b = sSpan.count == 1 ? _keep(state, ti, sSpan.mask, true) : false;
    return a || b;
  }

  /// Arc-consistent strict direction over a suspect pair. Normalized: a
  /// north/west clue means the suspect is strictly LESSER (row/col) than
  /// the target, a south/east clue GREATER — the greater case is the lesser
  /// case with the pair swapped.
  bool _relDirection(
    _DeductionState state,
    int si,
    int ti,
    Direction d,
    bool negated,
  ) {
    final (a, b) = _lesserHalf(si, ti, d);
    return negated
        ? _dirLesserNegated(state, a, b, _alongCol(d))
        : _dirLesserPositive(state, a, b, _alongCol(d));
  }

  /// True for the half-map directions whose strict form means "lesser"
  /// along the axis (north on rows, west on cols).
  bool _alongCol(Direction d) => d == Direction.west || d == Direction.east;

  /// The (lesser, greater) guest pair for [d]: north/west keep the clue's
  /// own suspect as the lesser side, south/east swap the pair.
  (int, int) _lesserHalf(int si, int ti, Direction d) =>
      (d == Direction.north || d == Direction.west) ? (si, ti) : (ti, si);

  _AxisStrips _strips(bool alongCol) => alongCol
      ? (
          below: _environment.colsBelow,
          above: _environment.colsAbove,
          from: _environment.colsFrom,
          to: _environment.colsTo,
        )
      : (
          below: _environment.rowsBelow,
          above: _environment.rowsAbove,
          from: _environment.rowsFrom,
          to: _environment.rowsTo,
        );

  /// Positive strict "a lesser than b": a keeps the cells strictly below
  /// b's span top, b keeps the cells strictly above a's span bottom.
  bool _dirLesserPositive(_DeductionState state, int a, int b, bool alongCol) {
    final maxB = _maxHouse(state, b, alongCol);
    final minA = _minHouse(state, a, alongCol);
    if (maxB == null || minA == null) return false;
    final strips = _strips(alongCol);
    final ca = _keep(state, a, strips.below[maxB], false);
    final cb = _keep(state, b, strips.above[minA], false);
    return ca || cb;
  }

  /// Negated "a lesser than b" — a is at or beyond b: a keeps the cells at
  /// or after b's span bottom, b keeps the cells at or before a's span top.
  bool _dirLesserNegated(_DeductionState state, int a, int b, bool alongCol) {
    final minB = _minHouse(state, b, alongCol);
    final maxA = _maxHouse(state, a, alongCol);
    if (minB == null || maxA == null) return false;
    final strips = _strips(alongCol);
    final ca = _keep(state, a, strips.from[minB], false);
    final cb = _keep(state, b, strips.to[maxA], false);
    return ca || cb;
  }

  /// Arc-consistent Manhattan-1 over a suspect pair, per candidate cell: a
  /// cell survives positive when the other guest can still take an adjacent
  /// cell, and survives negated when the other guest can still take a
  /// non-adjacent cell. Empty other-mask → no support anywhere.
  bool _relBeside(_DeductionState state, int si, int ti, bool negated) {
    final changed = _besidePass(state, si, ti, negated);
    return _besidePass(state, ti, si, negated) || changed;
  }

  bool _besidePass(_DeductionState state, int i, int other, bool negated) {
    final t = state.cands[other];
    var changed = false;
    for (final c in state.cands[i].cells(_environment.n)) {
      final nb = _environment.neighborMask[c];
      final supported = negated
          ? (t.lo & ~nb.lo) != 0 || (t.hi & ~nb.hi) != 0
          : _hits(t, nb);
      if (!supported) {
        state.cands[i].clear(c);
        changed = true;
      }
    }
    return changed;
  }

  // -- structural propagation ----------------------------------------

  /// A placed guest's cell, row and column leave every other guest's
  /// candidates (placed ones too: a clash empties the mask). Rooms follow
  /// the case shape (issue #118): LEGACY
  /// removes the placed guest's room (one guest per room); NEW removes the
  /// whole victim's room once someone is placed in it — nobody else may
  /// share the victim's room.
  bool _applyStructural(_DeductionState state) {
    var changed = false;
    for (var p = 0; p < _environment.suspectCount; p++) {
      if (!state.placed[p]) continue;
      changed = _removePlacedHouses(state, p, state.placedCell[p]) || changed;
    }
    return changed;
  }

  bool _removePlacedHouses(_DeductionState state, int p, int cell) {
    var changed = false;
    final houses = _placedHouses(cell);
    for (var u = 0; u < _environment.suspectCount; u++) {
      // Placed guests are filtered too (only [p] itself is spared): two
      // guests placed in one pass that clash on a house empty each other's
      // single-cell mask, which [_dead] reads as a contradiction (issue
      // 120: a probe once "solved" with two guests in the victim's room).
      if (u == p) continue;
      for (final house in houses) {
        changed = state.cands[u].subtract(house) || changed;
      }
    }
    return changed;
  }

  /// The house masks a placed guest at [cell] removes from everyone else's
  /// candidates (issue #118): cell/row/column always; on LEGACY cases the
  /// room (one guest per room); on NEW cases the whole victim's room once
  /// someone is placed in it. Split off [_removePlacedHouses] for the CRAP
  /// budget.
  List<_CandidateMask> _placedHouses(int cell) {
    final inVictimRoom =
        !_environment.legacyRooms && _environment.victimRoomMask.contains(cell);
    return [
      _CandidateMask()..set(cell),
      _environment.cellRowMask[cell],
      _environment.cellColMask[cell],
      if (_environment.legacyRooms) _environment.cellRoomMask[cell],
      if (inVictimRoom) _environment.victimRoomMask,
    ];
  }

  // -- tier-1 placement rules ----------------------------------------

  /// Naked singles (a guest down to one candidate is placed there) and
  /// hidden singles (an unfilled house only one unplaced guest can still
  /// take — intersect, and place when single).
  bool _applySingles(_DeductionState state) {
    var changed = false;
    for (var i = 0; i < _environment.suspectCount; i++) {
      if (!state.placed[i] && state.cands[i].length == 1) {
        _place(
          state,
          i,
          state.cands[i].cells(_environment.n).single,
          DeductionRule.nakedSingle,
        );
        changed = true;
      }
    }
    return _hiddenSingles(state) || changed;
  }

  /// The house list for the hidden rule and the dead check (issue #118):
  /// rows and columns always; on LEGACY cases every room (quota houses),
  /// on NEW cases only the victim's room — the exactly-one pseudo-house.
  List<_CandidateMask> _houses() => _environment.legacyRooms
      ? [
          ..._environment.rowMask,
          ..._environment.colMask,
          ..._environment.roomMask,
        ]
      : [
          ..._environment.rowMask,
          ..._environment.colMask,
          _environment.victimRoomMask,
        ];

  bool _hiddenSingles(_DeductionState state) {
    var changed = false;
    for (final house in _houses()) {
      final member = _soleCandidate(state, house);
      if (member == null) continue;
      if (!state.cands[member].intersect(house)) continue;
      changed = true;
      if (state.cands[member].length == 1) {
        _place(
          state,
          member,
          state.cands[member].cells(_environment.n).single,
          DeductionRule.hiddenSingle,
        );
      }
    }
    return changed;
  }

  /// The only unplaced guest that can still take [house]; null when the
  /// house is already filled, contested, or has no possible guest left.
  int? _soleCandidate(_DeductionState state, _CandidateMask house) {
    int? sole;
    for (var i = 0; i < _environment.suspectCount; i++) {
      if (!_hits(state.cands[i], house)) continue;
      if (state.placed[i]) return null;
      if (sole != null) return null;
      sole = i;
    }
    return sole;
  }

  /// Marks [i] placed at [cell] and records the trace step.
  void _place(_DeductionState state, int i, int cell, DeductionRule rule) {
    state.placed[i] = true;
    state.placedCell[i] = cell;
    state.placedCount++;
    state.trace.add(
      DeductionStep(
        guestId: _environment.suspectIds[i],
        cell: _environment.posOf(cell),
        rule: rule,
      ),
    );
  }

  // -- contradiction check -------------------------------------------

  /// Contradiction: any candidate mask (placed guests included — their
  /// single-cell mask empties when a later filter pass conflicts with the
  /// placement) is empty, or an unfilled house has no possible guest left.
  bool _dead(_DeductionState state) =>
      _anyEmptyMask(state) || _anyStarvedHouse(state);

  bool _anyEmptyMask(_DeductionState state) {
    for (var i = 0; i < _environment.suspectCount; i++) {
      if (state.cands[i].isEmpty) return true;
    }
    return false;
  }

  bool _anyStarvedHouse(_DeductionState state) {
    for (final house in _houses()) {
      if (_starved(state, house)) return true;
    }
    return false;
  }

  /// True when no placed guest holds a cell of [house] and no unplaced
  /// guest can take one either — the house can never be filled.
  bool _starved(_DeductionState state, _CandidateMask house) {
    var hasPlaced = false;
    var hasCover = false;
    for (var i = 0; i < _environment.suspectCount; i++) {
      if (!_hits(state.cands[i], house)) continue;
      if (state.placed[i]) {
        hasPlaced = true;
      } else {
        hasCover = true;
      }
    }
    return !hasPlaced && !hasCover;
  }

  // -- tier-3 uniqueness probes --------------------------------------

  /// One probe round: for every unplaced guest × candidate cell (fixed
  /// ascending order), hypothesize the placement on a state copy and
  /// propagate it; a contradiction (empty candidate mask, or a still-
  /// unfilled house no unplaced guest can cover) proves the cell cannot
  /// hold the guest in ANY solution, so it is eliminated in the real state.
  /// True when anything was eliminated — the solve loop re-propagates.
  bool _probeRound(_DeductionState state) {
    var eliminated = false;
    for (var i = 0; i < _environment.suspectCount; i++) {
      if (state.placed[i]) continue;
      for (final cell in state.cands[i].cells(_environment.n)) {
        final hypothesis = state.copy();
        hypothesis.cands[i] = _CandidateMask()..set(cell);
        if (!_propagateHypothesis(hypothesis, i)) {
          state.cands[i].clear(cell);
          eliminated = true;
        }
      }
    }
    return eliminated;
  }
}
