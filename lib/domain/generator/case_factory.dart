import 'dart:math';

import 'package:murdoku/core/item_sets.dart';
import 'package:murdoku/domain/deduction_engine.dart';
import 'package:murdoku/domain/generator/furniture.dart';
import 'package:murdoku/domain/generator/rooms.dart';
import 'package:murdoku/domain/generator/victim_room_pin.dart';
import 'package:murdoku/domain/models.dart';

/// Curated name pools (content data, not UI strings).
const _suspectNames = [
  'Ash',
  'Blair',
  'Casey',
  'Drew',
  'Ellis',
  'Frank',
  'Gale',
  'Harper',
  'Iris',
  'Jack',
  'Kai',
  'Lane',
  'Morgan',
  'Noel',
  'Oakley',
  'Piper',
];

const _roomNames = [
  'Hall',
  'Library',
  'Kitchen',
  'Cellar',
  'Study',
  'Ballroom',
  'Conservatory',
  'Parlor',
  'Attic',
  'Pantry',
  'Gallery',
  'Chapel',
  'Solarium',
  'Den',
  'Foyer',
  'Observatory',
];

/// Budget of derived attempts per widening window in [generateCase].
const _retryBudget = 40;

/// Issue 121 / ADR 0016: the murderer gate rejects ~90% of standard and hard
/// attempts, so those difficulties draw more attempts per window. Easy keeps
/// [_retryBudget] (its output must not change).
const _gatedRetryBudget = 600;

int _budgetFor(Difficulty difficulty) =>
    difficulty == Difficulty.easy ? _retryBudget : _gatedRetryBudget;

/// Tag of the generator pipeline whose output lives in persisted stores
/// (issue 108): the case pools and, since issue 136, the on-demand daily
/// (date, case) cache. The envelopes store it alongside the cases; on
/// load a mismatching tag degrades the store to empty, so a changed
/// pipeline (e.g. ADR 0007 gating) never serves stale-quality cases.
/// BUMP PROTOCOL: bump by 1 whenever generation semantics change in a way
/// that makes previously generated cases differ from fresh output (clue
/// rules, gating, board shape) — the stored pools are then discarded on
/// next load and silently regenerated.
/// Re-pinned 2026-12-03 for issue #129 (ADR 0020 corner and alone clues,
/// hard clue mix): stored pools regenerate on next load.
/// Re-pinned 2026-11-28 for issue #113 (object cards mean the item TYPE,
/// same-room near, no tautology classes): stored pools regenerate on next
/// load.
/// Re-pinned 2026-11-29 for issue #114 (ADR 0011: the fill and negated
/// top-up skip cards entailed by the guest's own cards): stored pools
/// regenerate on next load.
/// Re-pinned 2026-11-29 for issue #115 (hard boards place 12 blocking
/// items from 3-6 repeated kinds): stored pools regenerate on next load.
/// Re-pinned 2026-11-29 for issue #116 (ADR 0012: the fill and negated
/// top-up also skip negated room cards the picked set plus the visible
/// map already force): stored pools regenerate on next load.
/// Re-pinned 2026-11-30 for issue #118 (rooms hold several guests; the
/// victim's room keeps exactly one — placement, engine, constraint split
/// and the standard negated-cap retune all change generation output;
/// the standing +1-from-main convention puts the tag 6 -> 7): stored
/// pools regenerate on next load.
/// Re-pinned 2026-11-30 for issue #117 (ADR 0013: room-level cards are
/// selected through the per-guest possible-room closure — the four forced
/// shapes never ship and an arriving item card displaces the picked
/// room-level cards it settles; the issue's "tag 6 -> 7" was superseded by
/// #118's landed state, so the +1-from-main rule puts the tag 7 -> 8):
/// stored pools regenerate on next load.
/// Re-pinned 2026-12-01 for issue #119 (ADR 0015: no victim-row cards, a
/// direct-pin cap of 2, the SameRoomAs/Seated/InLine kinds and a few-kinds
/// spread board): the +1-from-main rule puts the tag 8 -> 9; stored pools
/// regenerate on next load.
/// Re-pinned 2026-12-02 for issue #121 (ADR 0016: the murderer-ambiguity
/// gate on standard and hard, 200 attempts per window there): the tag 9 ->
/// 10; stored pools regenerate on next load.
/// Re-pinned 2026-12-02 for issue #122 (ADR 0017: the pool drops positive
/// cards that confine their guest to the victim's room): the tag 10 -> 11;
/// stored pools regenerate on next load.
/// Re-pinned 2026-12-02 for issue #123 (ADR 0018: compact rooms from
/// rectangle splitting): the tag 11 -> 12; stored pools regenerate on next
/// load. Again for issue #125 (item budget, grouped furniture, pin-pair
/// clue filter): 12 -> 13. Again for issue #128 (ADR 0019: natural,
/// themed furniture): 13 -> 14. Again for issue #130 (ADR 0021: candidate
/// gate on every level, positional cap): 15 -> 16. Again for issue #98
/// (hard boards at 9×9 with fresh widening windows): 16 -> 17.
const casePoolGeneratorTag = 17;

/// Issue 119 / ADR 0015: most guests a shipped set may pin to one room
/// DIRECTLY (a positive room card or a positive item card on a kind that
/// stands in one room only).
const _maxDirectPins = 2;

/// Issue 130 / ADR 0021: most `InLine`/`SameRow`/`SameCol` cards per case.
const _maxPositionalClues = 1;

/// The per-case cap on `DirectionClue` cards of any polarity (issue 111).
/// Only the positive side can approach it — negated directions are not
/// emitted at all — so no downstream cap check is needed.
const _maxDirectionCards = 2;

/// Recovery windows for [generateCaseWithRecovery]: how many extra 40-seed
/// strides the drawn-seed start path may consume past the exhausted one.
const _recoveredWindows = 8;

/// Keeps derived attempt seeds in [0, 0x7FFFFFFF] — positive, JSON-safe,
/// and in the same positive, 64-bit-safe class as the runtime-drawn seeds
/// (`Random().nextInt(1 << 30)` in game_controller.dart).
const _seedMask = 0x7FFFFFFF;

/// The rng seed for attempt [attempt] after a requested [requested] seed:
/// a splitmix64 stream step (advance by the golden-ratio constant per
/// attempt) followed by the splitmix64 finalizer, masked to 31 bits.
///
/// Deriving per attempt is issue 61, landing §13's "hash the seed per
/// attempt" option: under the old sequential `requested + attempt` mapping
/// the first successful attempt collapsed every requested seed inside one
/// failure basin onto the same stored seed (easy 1–4 → 5, standard 28–43
/// → 44, hard 26–44 → 45). Derived attempts spread nearby requested seeds
/// over decorrelated rng streams, so adjacent requested seeds return
/// distinct cases.
int _derivedSeed(int requested, int attempt) {
  var x = (requested & 0x7FFFFFFFFFFFFFFF) + attempt * 0x9E3779B97F4A7C15;
  x = (x ^ (x >>> 30)) * 0xBF58476D1CE4E5B9;
  x = (x ^ (x >>> 27)) * 0x94D049BB133111EB;
  return (x ^ (x >>> 31)) & _seedMask;
}

/// The rng seed of attempt [attempt] in widening window [widen] after a
/// requested [seed]. Easy and standard re-walk their first window's
/// layouts in every later window — widening only relaxes the clue window.
///
/// Issue #98: hard at 9×9 accepts about half a percent of its layouts, so
/// a seed whose whole first window failed used to exhaust (measured: 2 of
/// the first 50 seeds); hard draws a fresh window per widening instead.
///
/// Public seam (plainly public, like [placementFeasible]; no
/// @visibleForTesting so this pure-Dart file stays flutter/meta-free).
int attemptSeedFor(Difficulty difficulty, int seed, int widen, int attempt) {
  final fresh = difficulty == Difficulty.hard
      ? attempt + widen * _budgetFor(difficulty)
      : attempt;
  return _derivedSeed(seed, fresh);
}

/// Public aliases for tests: the localized pools in localized_names.dart are
/// index-aligned with these.
const suspectNamePool = _suspectNames;
const roomNamePool = _roomNames;

/// Deterministic: same [difficulty] and [seed] produce an identical case.
/// Tries the [seed]-derived attempt seeds of one 40-attempt window; if none
/// yields a chain-solvable puzzle (issue #106) inside the difficulty's clue
/// window, widens the window's max by +1 and retries the whole budget (up
/// to 4 widenings), then throws [StateError].
///
/// Each attempt derives its rng seed from (requested seed, attempt index)
/// via [_derivedSeed] (issue 61): nearby requested seeds spread their
/// attempts over decorrelated seeds instead of walking the same contiguous
/// window — the sequential mapping used before collapsed whole failure
/// basins onto one stored seed, so adjacent seeds returned the identical
/// case (§13: easy 1–4 → 5, standard 28–43 → 44, hard 26–44 → 45). The
/// derived mapping, the re-measured convergence table and the regenerated
/// golden digests landed together (issue 61) and are pinned by
/// test/domain/generator/seed_convergence_test.dart and
/// golden_digest_test.dart. Hard's widening windows hold fresh layouts
/// ([attemptSeedFor], issue #98).
///
/// [maxWiden] is a test-only exhaustion hook (issue #99): production widens
/// through windows 0..3 (the default); a negative value runs zero attempts
/// and throws the give-up [StateError] deterministically, re-covering the
/// give-up/rethrow lines the #93 take-all pool left without a natural
/// exhaust seed.
MurderCase generateCase({
  required Difficulty difficulty,
  required int seed,
  int maxWiden = 3,
  ItemSetSetting itemSet = ItemSetSetting.classic,
}) {
  for (var widen = 0; widen <= maxWiden; widen++) {
    for (var i = 0; i < _budgetFor(difficulty); i++) {
      final attempt = _attempt(
        difficulty,
        attemptSeedFor(difficulty, seed, widen, i),
        widen,
        itemSet,
      );
      if (attempt != null) return attempt;
    }
  }
  throw StateError(
    'no deduction-chain case found for $difficulty within budget '
    '(seed $seed)',
  );
}

/// Recovery for the runtime-drawn seed path (issue 45): a requested seed
/// whose whole widened budget fails inside [generateCase] would hand the
/// interactive start path a crash. This re-enters the search on the next
/// 40-seed stride. Under per-attempt derivation (issue 61) each window
/// passes a different requested base, so every recovery window derives 40
/// fresh attempt seeds unlike any previous window's (the sequential
/// mapping re-walked tried seeds instead); a rare exhaust therefore
/// retries genuinely new ground. Deterministic in [seed] (forced-seed
/// tests stay reproducible; the on-demand daily (issue 136) also calls
/// this with a runtime-drawn seed and records it on the stored case).
///
/// Give-up safety: the loop spans `recoveryWindows + 1` windows, each
/// deriving 40 fresh attempts — the shipped default covers 360 derived
/// attempts per requested seed, and rethrows only when every window
/// exhausts at every widen level. [recoveryWindows] is a test seam
/// (0 pins the give-up rethrow) and behaves as 0 below zero. On give-up
/// the FIRST exhausted window's error is rethrown — its message carries
/// the requested seed.
MurderCase generateCaseWithRecovery({
  required Difficulty difficulty,
  required int seed,
  int recoveryWindows = _recoveredWindows,
  int maxWiden = 3,
  ItemSetSetting itemSet = ItemSetSetting.classic,
}) {
  StateError? exhausted;
  for (var window = 0; window <= max(0, recoveryWindows); window++) {
    final attemptSeed = seed + window * _retryBudget;
    try {
      return generateCase(
        difficulty: difficulty,
        seed: attemptSeed,
        maxWiden: maxWiden,
        itemSet: itemSet,
      );
    } on StateError catch (e) {
      exhausted ??= e; // keep the first error: the requested-seed message
    }
  }
  throw exhausted!; // window 0 always ran, so a failure was captured
}

/// Issue 125: the add sites never complete a pinning pair (final guard
/// here); issue 119 / ADR 0015: too many directly pinned guests; issue 130:
/// more than one positional card.
bool _overPinned(List<Clue> clues, _GeneratedLayout layout) =>
    hasPinningPair(clues) ||
    overPositionalCap(clues) ||
    directPinnedGuests(clues, layout.objects, layout.rooms).length >
        _maxDirectPins;

/// Issue 125: the cards of [clues] that form a pinning pair — one guest's
/// positive `InLine` row plus `InLine` column, or `SameRow` plus `SameCol`
/// to the same target. Both pairs name a cell outright. Empty when none.
List<Clue> pinningPairCards(List<Clue> clues) {
  final positive = clues.where((c) => !c.negated).toList();
  return [
    for (final a in positive)
      for (final b in positive)
        if (_pins(a, b)) a,
  ];
}

bool _pins(Clue a, Clue b) => _linePin(a, b) || _targetPin(a, b);

/// One guest's `InLine` row card plus an `InLine` column card.
bool _linePin(Clue a, Clue b) =>
    a is InLine &&
    b is InLine &&
    a.suspectId == b.suspectId &&
    !a.isCol &&
    b.isCol;

/// One guest's `SameRow` plus `SameCol` toward one target (either order).
bool _targetPin(Clue a, Clue b) =>
    a.suspectId == b.suspectId &&
    _target(a) != null &&
    _target(a) == _target(b) &&
    a.runtimeType != b.runtimeType;

String? _target(Clue c) => switch (c) {
  SameRow(:final targetId) || SameCol(:final targetId) => targetId,
  _ => null,
};

/// True when [clues] hold a pinning pair (issue 125).
bool hasPinningPair(List<Clue> clues) => pinningPairCards(clues).isNotEmpty;

/// Everything the clue pipeline needs about one generated layout.
class _GeneratedLayout {
  const _GeneratedLayout({
    required this.rooms,
    required this.suspects,
    required this.solution,
    required this.victimPos,
    required this.murdererId,
    required this.objects,
  });

  final List<RoomDef> rooms;
  final List<Suspect> suspects;
  final Map<String, Pos> solution;
  final Pos victimPos;
  final String murdererId;
  final List<ObjectDef> objects;
}

MurderCase? _attempt(
  Difficulty difficulty,
  int seed,
  int widen,
  ItemSetSetting itemSet,
) {
  // One rng stream per attempt: _prepare consumes it for the layout, the
  // clue pipeline continues on the same stream — exactly like the original
  // inline flow (pinned by the golden-digest test).
  final rng = Random(seed);
  final layout = _prepare(difficulty, widen, rng, itemSet);
  if (layout == null) return null;
  final clues = _buildClueSet(difficulty, layout, widen, rng);
  if (clues == null) return null;
  // Issue 119 / ADR 0015: too many directly pinned guests lets the player
  // name the accused by elimination; the retry/widen loop continues.
  if (_overPinned(clues, layout)) return null;
  // Issue 121 / ADR 0016: the murderer must need real deduction.
  if (!murdererAmbiguityOk(
    difficulty: difficulty,
    gridSize: difficulty.gridSize,
    rooms: layout.rooms,
    clues: clues,
    suspectIds: suspectIds(layout.suspects),
    victimPos: layout.victimPos,
    objects: layout.objects,
    murdererId: layout.murdererId,
  )) {
    return null;
  }

  return MurderCase(
    seed: seed,
    difficulty: difficulty,
    gridSize: difficulty.gridSize,
    itemSet: itemSet,
    rooms: layout.rooms,
    objects: layout.objects,
    suspects: layout.suspects,
    victimPos: layout.victimPos,
    murdererId: layout.murdererId,
    clues: clues,
    solution: layout.solution,
  );
}

/// Attempts 1-4 of the original inline flow: layout, names, random placement,
/// victim and furniture. The rng call order is part of the deterministic
/// contract — every shuffle below happens exactly where it did before
/// (issue 35 decomposition; pinned by the golden-digest test).
_GeneratedLayout? _prepare(
  Difficulty difficulty,
  int widen,
  Random rng,
  ItemSetSetting itemSet,
) {
  final g = difficulty.gridSize;

  // 1. rooms with themed names; suspects with themed names. The room count
  // draws from the grid-size caps (issue #118); easy's 5×5 always carries
  // exactly 4 rooms.
  final (minRooms, maxRooms) = roomCountRange(g);
  final roomCount = minRooms + rng.nextInt(maxRooms - minRooms + 1);
  final (rooms, suspects) = _namedCast(g, roomCount, rng);

  // 2. the victim's room draws FIRST (issue #118): the placement search
  // needs it as the enter-at-most-once room.
  final victimRoom = rooms[rng.nextInt(rooms.length)];

  final solution = _randomPlacement(
    g,
    rooms,
    victimRoom.id,
    difficulty == Difficulty.easy,
    rng,
    murdererFirst: difficulty == Difficulty.hard,
  );
  if (solution == null) return null;

  // 3. victim: a random free cell inside the victim's room; the murderer is
  // that room's single guest (exactly-one rule, issue #118).
  final victimPos = _pickVictimPos(victimRoom, solution, rng);
  if (victimPos == null) return null;
  final murdererId = suspects
      .firstWhere((s) => roomOf(rooms, solution[s.id]!) == victimRoom.id)
      .id;

  // 4. furniture. Occupiable items may sit on empty cells or under solution
  // guests (a guest on a chair); blocking items only on empty cells — the
  // solution itself never uses one, so the chain gate is unaffected.
  // Never on the victim cell, at most one item per cell.
  final objects = buildFurniture(
    difficulty,
    rooms,
    solution,
    victimPos,
    rng,
    itemSet: itemSet,
  );
  if (objects == null) return null;

  return _GeneratedLayout(
    rooms: rooms,
    suspects: suspects,
    solution: solution,
    victimPos: victimPos,
    murdererId: murdererId,
    objects: objects,
  );
}

/// Rooms and suspects with themed names. Index lists are shuffled (not name
/// copies) so each entry keeps the pool slot its name came from — poolIndex
/// must index the localized pools (UX-1). The room list carries exactly
/// [roomCount] entries (issue #118: the room count no longer equals the
/// grid size).
(List<RoomDef>, List<Suspect>) _namedCast(int g, int roomCount, Random rng) {
  final rawRooms = generateRooms(gridSize: g, roomCount: roomCount, rng: rng);
  final roomSlots = List.generate(_roomNames.length, (i) => i)..shuffle(rng);
  final suspectSlots = List.generate(_suspectNames.length, (i) => i)
    ..shuffle(rng);
  final rooms = [
    for (var i = 0; i < roomCount; i++)
      RoomDef(
        id: rawRooms[i].id,
        name: _roomNames[roomSlots[i]],
        cells: rawRooms[i].cells,
        poolIndex: roomSlots[i],
      ),
  ];
  final suspects = [
    for (var i = 0; i < g; i++)
      Suspect(
        id: 's$i',
        name: _suspectNames[suspectSlots[i]],
        poolIndex: suspectSlots[i],
      ),
  ];
  return (rooms, suspects);
}

/// A random free cell in the victim's room — the victim stands in his
/// room's first free cell in rng order (issue #118); null when the room
/// holds no free cell (the attempt is dropped).
Pos? _pickVictimPos(RoomDef victimRoom, Map<String, Pos> solution, Random rng) {
  final empty =
      victimRoom.cells.where((c) => !solution.values.contains(c)).toList()
        ..shuffle(rng);
  if (empty.isEmpty) return null;
  return empty.first;
}

/// Attempts 5-6 of the original inline flow: clue pool, minimize to a
/// deduction chain, prune, per-suspect coverage, clue-window fill and the
/// negated top-up. Returns null when the attempt cannot meet the
/// difficulty's clue window under its tier's chain gate (issue #106).
List<Clue>? _buildClueSet(
  Difficulty difficulty,
  _GeneratedLayout layout,
  int widen,
  Random rng,
) {
  final g = difficulty.gridSize;
  final maxClues = difficulty.maxClues + widen;
  final tier = deductionTierFor(difficulty);
  // Issue #93 leak-rule anchor: the room the victim stands in. The murderer
  // rule ("one guest shares a room with the victim") makes every positive
  // reference to that room a killer-naming card, so the pool builders below
  // never emit the excluded classes.
  final victimRoomId = roomOf(layout.rooms, layout.victimPos)!;

  // 5. clue pool: candidates true of the solution, every shuffled candidate
  // kept (see the cap comment above the pool literal).
  final pool = _cluePool(
    difficulty,
    layout.suspects,
    layout.rooms,
    layout.solution,
    layout.victimPos,
    victimRoomId,
    layout.objects,
    rng,
  );

  // 6. minimize to a chain-solvable set, then enforce the clue window.
  final minimized = _minimizeToChain(
    pool,
    g,
    layout.rooms,
    suspectIds(layout.suspects),
    layout.victimPos,
    layout.objects,
    tier,
  );
  if (minimized == null) return null;
  final picked = _fittedClueSet(
    difficulty,
    layout,
    pool,
    minimized,
    maxClues,
    tier,
  );
  if (picked == null) return null;
  // Issue 119/120: additions are chain-safe now that the engine reports a
  // probe hypothesis that seats two guests in one house as a contradiction
  // (the old stall on standard seeds 7, 23, 51). The gate stays as a safety
  // net and drops the attempt instead of throwing.
  final solvable = _chainSolvable(
    g: g,
    rooms: layout.rooms,
    clues: picked,
    ids: suspectIds(layout.suspects),
    victimPos: layout.victimPos,
    objects: layout.objects,
    tier: tier,
  );
  return _countDrop(solvable) ? picked : null;
}

/// Counts a dropped attempt in [chainGateDrops]; returns [solvable].
bool _countDrop(bool solvable) {
  if (!solvable) chainGateDrops++;
  return solvable;
}

/// Attempts the final chain gate dropped since start-up (issue 120: with
/// the engine clash fix it stays 0). A deliberate exception to the
/// no-mutable-globals guideline: a test-only seam, never read by the app,
/// and the only way to observe a silent drop from outside.
int chainGateDrops = 0;

/// Prune, coverage, clue-window fill and the negated top-up: everything the
/// minimized set needs to fit the difficulty's window. Returns null when
/// the window cannot be met or a suspect has no pool candidate (issue 111).
List<Clue>? _fittedClueSet(
  Difficulty difficulty,
  _GeneratedLayout layout,
  List<Clue> pool,
  List<Clue> minimized,
  int maxClues,
  DeductionTier tier,
) {
  final pruned = _prune(
    minimized,
    difficulty.gridSize,
    layout.rooms,
    suspectIds(layout.suspects),
    layout.victimPos,
    layout.objects,
    tier,
  );
  var picked = ensureCoverage(
    pruned,
    pool,
    layout.suspects,
    layout.objects,
    layout.rooms,
  );
  if (picked == null) return null;
  if (picked.length > maxClues) return null;
  picked = _fillToMinClues(
    picked,
    pool,
    difficulty.minClues,
    layout.objects,
    layout.rooms,
  );
  if (picked.length < difficulty.minClues || picked.length > maxClues) {
    return null;
  }
  _topUpNegated(
    picked,
    pool,
    difficulty,
    maxClues,
    layout.objects,
    layout.rooms,
  );
  return picked;
}

/// Issue #106 chain assertion, TEST-ONLY since issue 119: `_buildClueSet`
/// drops an attempt whose final set stalls the engine instead of
/// throwing (a safety net; since issue 120 it never fires on seeds 1..100).
/// The seam stays so the throw branch and the shipped-set check remain
/// pinned by deduction_chain_test.
///
/// Public seam (plainly public, like [ensureCoverage]; no
/// @visibleForTesting so this pure-Dart file stays flutter/meta-free): the
/// throw branch never fires in generated cases, and the CRAP gate requires
/// every decision branch covered — the unit test calls this directly with
/// a dead clue set to pin the throw.
void ensureChainSolvable({
  required int g,
  required List<RoomDef> rooms,
  required List<Clue> clues,
  required List<String> ids,
  required Pos victimPos,
  required List<ObjectDef> objects,
  required DeductionTier tier,
}) {
  if (_chainSolvable(
    g: g,
    rooms: rooms,
    clues: clues,
    ids: ids,
    victimPos: victimPos,
    objects: objects,
    tier: tier,
  )) {
    return;
  }
  throw StateError(
    'deduction chain failed on the shipped clue set '
    '(${clues.length} clues) — generator regression',
  );
}

/// True when [clues] fully solve by a deduction chain under [tier] — the
/// clue-selection gate predicate (issue #106). A null trace means the
/// attempt cannot ship this set.
bool _chainSolvable({
  required int g,
  required List<RoomDef> rooms,
  required List<Clue> clues,
  required List<String> ids,
  required Pos victimPos,
  required List<ObjectDef> objects,
  required DeductionTier tier,
}) =>
    DeductionEngine(
      gridSize: g,
      rooms: rooms,
      clues: clues,
      suspectIds: ids,
      victimPos: victimPos,
      objects: objects,
      tier: tier,
    ).solve() !=
    null;

/// Coverage: no suspect may end up without a clue (empty cards confuse
/// players). Every pool clue is true of the solution, so additions are
/// chain-safe (issue #106; issue 120 fixed the engine clash that once broke
/// this on standard seeds 7, 23 and 51).
/// Returns null when an uncovered suspect has NO pool candidate — the
/// attempt is dropped, never filled (issue #111). The old coverage fallback
/// emitted direction cards, which the per-case direction cap can no longer
/// guarantee room for; in generated cases only the murderer can lack a
/// candidate (every other suspect always has InRoom(own room) in the pool),
/// so dropping such layouts is expected and the retry budget absorbs it.
///
/// Issue #116 / ADR 0012: the guest's first pool candidate can be a negated
/// room card another guest's already-picked room card forces (the pools
/// shuffle every type list, so the first candidate naming him is not always
/// his positive InRoom) — candidates the picked set plus the visible map
/// already force ([_entailedByPicked]) are skipped and the walk moves on;
/// only a guest with no eligible candidate at all is an attempt drop.
///
/// Issue #117 / ADR 0013: the per-guest possible-room closure skip
/// ([forcedByPossibleRooms]) runs on top — the first eligible candidate
/// must not be a room-level card the guest's other cards plus the map
/// already settle. The item-wins displacement cannot fire here: an
/// uncovered guest holds no picked cards of his own to displace, so the
/// plain add is the full ADR 0013 behavior at this site.
///
/// Public seam (plainly public, like [ensureChainSolvable]; no
/// @visibleForTesting so this pure-Dart file stays flutter/meta-free): the
/// null branch fires during generation, but which attempt fails is not
/// observable from pipeline tests, and the CRAP gate requires every
/// decision branch covered — leak_filter_test.dart pins the seam directly.
List<Clue>? ensureCoverage(
  List<Clue> pruned,
  List<Clue> pool,
  List<Suspect> suspects,
  List<ObjectDef> objects,
  List<RoomDef> rooms,
) {
  final picked = [...pruned];
  final covered = picked.map((cl) => cl.suspectId).toSet();
  for (final s in suspects) {
    if (covered.contains(s.id)) continue;
    final index = pool.indexWhere(
      (cl) => _coverageEligible(cl, s.id, picked, objects, rooms),
    );
    if (index == -1) return null;
    picked.add(pool[index]);
  }
  return picked;
}

/// True when [clue] is an eligible coverage candidate for [suspectId]: his
/// card, not entailed by the picked set plus the map (ADR 0011/0012) and
/// not settled by the possible-room closure (ADR 0013).
bool _coverageEligible(
  Clue clue,
  String suspectId,
  List<Clue> picked,
  List<ObjectDef> objects,
  List<RoomDef> rooms,
) =>
    clue.suspectId == suspectId &&
    pinningPairCards([...picked, clue]).isEmpty &&
    !positionalCapReached(clue, picked) &&
    !_entailedByPicked(clue, picked, objects, rooms) &&
    !forcedByPossibleRooms(clue, picked, objects, rooms);

/// ADR 0011 rule 1 — room card wins: true when [candidate] is one of the
/// room-level cards a positive own-room [InRoom] card entails (a negated
/// [InRoom] — one guest per room — or a [BesideObject] of either polarity:
/// the kind's instances in the guest's room are visible on the map) and
/// [picked] already holds a positive [InRoom] for the same guest. Near, on,
/// sole-near, row, column, victim-row and direction candidates stay — none
/// is entailed by the room card.
///
/// Public seam (like [ensureCoverage] / [ensureChainSolvable]; no
/// @visibleForTesting so this pure-Dart file stays flutter/meta-free): both
/// selection loops use it at add time, and the CRAP gate requires every
/// decision branch covered — skip_predicates_test.dart pins the seam
/// directly.
bool entailedByOwnRoomCard(Clue candidate, List<Clue> picked) =>
    switch (candidate) {
      InRoom(negated: true) => _holdsOwnRoomCard(picked, candidate.suspectId),
      BesideObject() => _holdsOwnRoomCard(picked, candidate.suspectId),
      _ => false,
    };

/// ADR 0011 rule 1, symmetric skip (the rule-2 precedent: the swap variant
/// was rejected as extra complexity): true when [candidate] is the positive
/// own-room [InRoom] card and the guest already holds a room-level card he
/// would entail — a negated [InRoom] (one guest per room) or a
/// [BesideObject] of either polarity (room contents visible on the map).
/// Skipping it keeps exactly one room-level statement per guest, whichever
/// side of the pair the selection picked first; without it the fill could
/// add the room card beside a BesideObject the prune legitimately kept.
bool entailedByRoomLevelCard(Clue candidate, List<Clue> picked) =>
    switch (candidate) {
      InRoom(negated: false) => picked.any(
        (c) => _roomLevelForGuest(c, candidate.suspectId),
      ),
      _ => false,
    };

/// True when [c] is a room-level card of guest [suspectId] the room card
/// entails: a negated [InRoom] or a [BesideObject] of either polarity.
bool _roomLevelForGuest(Clue c, String suspectId) =>
    ((c is InRoom && c.negated) || c is BesideObject) &&
    c.suspectId == suspectId;

/// True when [picked] holds a positive [InRoom] card for [suspectId].
bool _holdsOwnRoomCard(List<Clue> picked, String suspectId) =>
    picked.any((c) => c is InRoom && !c.negated && c.suspectId == suspectId);

/// ADR 0011 rule 2 — sole wins over near: true when [candidate] is a
/// [NearObject] or [SoleNearObject] and [picked] already holds the other
/// near/sole card for the same (guest, KIND) pair — the sole card contains
/// the near card. The kind of the candidate's `objectId` decides (the
/// instance id only witnesses the statement, same reading as the emit
/// sites); [objects] resolves ids to kinds.
bool entailedBySoleNearCard(
  Clue candidate,
  List<Clue> picked,
  List<ObjectDef> objects,
) {
  if (candidate is! NearObject && candidate is! SoleNearObject) return false;
  return picked.any((c) => _sameSolePair(c, candidate, objects));
}

/// The `objectId` when [c] is a near or sole-near card, null otherwise.
String? _nearSoleObjectId(Clue c) => switch (c) {
  NearObject(:final objectId) => objectId,
  SoleNearObject(:final objectId) => objectId,
  _ => null,
};

/// True when [c] and [candidate] are the two sides of one near/sole pair:
/// both near-or-sole, same guest, same object kind.
bool _sameSolePair(Clue c, Clue candidate, List<ObjectDef> objects) {
  final cId = _nearSoleObjectId(c);
  final otherId = _nearSoleObjectId(candidate);
  return cId != null &&
      otherId != null &&
      c.suspectId == candidate.suspectId &&
      _kindOfObject(cId, objects) == _kindOfObject(otherId, objects);
}

/// The [ObjectKind] of the object id a card names.
ObjectKind _kindOfObject(String objectId, List<ObjectDef> objects) =>
    objects.firstWhere((o) => o.id == objectId).kind;

/// ADR 0012 rule 1 — the item clue wins: true when [candidate] is a
/// negated [InRoom] card and the guest's OWN picked cards already pin his
/// room, so the visible map (which shows which rooms hold the kind) makes
/// the room card redundant: the guest holds an item-anchored POSITIVE card
/// — OnObject, NearObject, SoleNearObject or positive BesideObject — whose
/// kind has NO instance in [candidate]'s room (with #113's same-room near
/// semantics, every such card places the guest in a room holding the
/// kind). A room that DOES hold the kind is not a skip for this predicate
/// (no entailment — both cards informative); the negated beside/room pair
/// of either add order skips under [entailedByBesideRoomPair]. Negated
/// InRoom candidates of other guests are not this guest's own facts and
/// stay; near/on/sole/row/column/direction candidates are never negated
/// (issue 111) and never skipped by these predicates.
///
/// Public seam (like [ensureCoverage] / [ensureChainSolvable]; no
/// @visibleForTesting so this pure-Dart file stays flutter/meta-free):
/// all three ADR 0012 add sites use it at add time, and the CRAP gate
/// requires every decision branch covered — skip_predicates_test.dart
/// pins the seam directly.
bool entailedByOwnItemCard(
  Clue candidate,
  List<Clue> picked,
  List<ObjectDef> objects,
  List<RoomDef> rooms,
) => switch (candidate) {
  InRoom(negated: true) => _itemCardForcesRoom(
    picked,
    candidate.suspectId,
    candidate.roomId,
    objects,
    rooms,
  ),
  _ => false,
};

/// One guest's picked cards against one negated room card: the rule-1 scan
/// over the positive anchored kinds. [rooms] resolve the room a kind's
/// instances stand in.
bool _itemCardForcesRoom(
  List<Clue> picked,
  String suspectId,
  String roomId,
  List<ObjectDef> objects,
  List<RoomDef> rooms,
) => picked
    .where((c) => c.suspectId == suspectId && !c.negated)
    .any((c) => _positiveAnchorForcesRoom(c, roomId, objects, rooms));

/// True when [c] is an item-anchored card whose kind has no instance in
/// [roomId] (the rule-1 condition; only the positive polarity reaches
/// here).
bool _positiveAnchorForcesRoom(
  Clue c,
  String roomId,
  List<ObjectDef> objects,
  List<RoomDef> rooms,
) {
  final id = _itemAnchoredId(c);
  return id != null &&
      !_roomHoldsKind(roomId, _kindOfObject(id, objects), objects, rooms);
}

/// The [objectId] when [c] is one of the item-anchored card kinds (either
/// polarity — each rule checks its own polarity), null otherwise.
String? _itemAnchoredId(Clue c) => switch (c) {
  OnObject(:final objectId) => objectId,
  NearObject(:final objectId) => objectId,
  SoleNearObject(:final objectId) => objectId,
  BesideObject(:final objectId) => objectId,
  _ => null,
};

/// True when [roomId]'s visible map holds an instance of [kind].
bool _roomHoldsKind(
  String roomId,
  ObjectKind kind,
  List<ObjectDef> objects,
  List<RoomDef> rooms,
) => objects.any((o) => o.kind == kind && roomOf(rooms, o.pos) == roomId);

/// ADR 0012 rule 2 — the negated beside/room pair, either add order: true
/// when [candidate] and the guest's own picked cards are the two sides of
/// one redundant pair {negated InRoom for room R, negated BesideObject of
/// a kind R HOLDS an instance of}. Beside card first: the candidate's room
/// holds the kind, the guest's rooms hold none of it (his beside card),
/// so the room card is forced. Room card first (the add-order mirror): the
/// negated pool list is shuffled, so the beside card can be considered
/// second — skipping it keeps exactly one of the two. A kind-less overlap
/// (the candidate room holds NONE of the beside card's kind on either
/// side) is not a pair — both cards informative and both stay (issue #113
/// protected classes).
///
/// Public seam (like [entailedByOwnItemCard]; no @visibleForTesting so
/// this pure-Dart file stays flutter/meta-free): skip_predicates_test.dart
/// pins the seam directly.
bool entailedByBesideRoomPair(
  Clue candidate,
  List<Clue> picked,
  List<ObjectDef> objects,
  List<RoomDef> rooms,
) => switch (candidate) {
  InRoom(negated: true) => _besideCardForcesRoom(
    picked,
    candidate.suspectId,
    candidate.roomId,
    objects,
    rooms,
  ),
  BesideObject(negated: true) => _negatedRoomForcesBeside(
    candidate,
    picked,
    objects,
    rooms,
  ),
  _ => false,
};

/// Rule 2, beside card first: the guest's picked negated BesideObject of a
/// kind the candidate room HOLDS forces the room card (his own room holds
/// none of the kind).
bool _besideCardForcesRoom(
  List<Clue> picked,
  String suspectId,
  String roomId,
  List<ObjectDef> objects,
  List<RoomDef> rooms,
) => picked.any(
  (c) =>
      c is BesideObject &&
      c.negated &&
      c.suspectId == suspectId &&
      _roomHoldsKind(
        roomId,
        _kindOfObject(c.objectId, objects),
        objects,
        rooms,
      ),
);

/// Rule 2, mirror order: the candidate's kind holds in a room the guest
/// already excludes with his picked negated InRoom card.
bool _negatedRoomForcesBeside(
  BesideObject candidate,
  List<Clue> picked,
  List<ObjectDef> objects,
  List<RoomDef> rooms,
) {
  final kind = _kindOfObject(candidate.objectId, objects);
  return picked.any(
    (c) =>
        c is InRoom &&
        c.negated &&
        c.suspectId == candidate.suspectId &&
        _roomHoldsKind(c.roomId, kind, objects, rooms),
  );
}

/// Issue 130 / ADR 0021: guests that must keep a candidate cell in the
/// victim's room after the singles pass. Easy is not gated (1 = trivially
/// met); standard and hard are 3 (ADR 0021: 4 and 5 exhaust the budget).
int minVictimRoomReach(Difficulty d) => switch (d) {
  Difficulty.easy => 1,
  Difficulty.standard => 3,
  Difficulty.hard => 3,
};

/// Issue 130 / ADR 0021: `InLine`/`SameRow`/`SameCol` cards in [clues].
int positionalClueCount(List<Clue> clues) =>
    clues.where((c) => c is InLine || c is SameRow || c is SameCol).length;

/// Issue 130 / ADR 0021: [clue] is positional and [picked] already holds
/// the most positional cards a case may ship, so [clue] never enters.
bool positionalCapReached(Clue clue, List<Clue> picked) =>
    positionalClueCount([clue]) > 0 &&
    positionalClueCount(picked) >= _maxPositionalClues;

/// Issue 130 / ADR 0021: more than one positional card per case.
bool overPositionalCap(List<Clue> clues) =>
    positionalClueCount(clues) > _maxPositionalClues;

/// Issue 121 / ADR 0016: the murderer-ambiguity gate. After the singles-only
/// pass (no probes) standard needs at least 2 guests with a candidate cell in
/// the victim's room; hard needs the same and the murderer still unplaced, so
/// naming him takes a probe. Easy is never gated. A contradiction in the
/// singles pass (cannot happen on a solvable set) rejects.
///
/// Public seam (no @visibleForTesting, like [directPinnedGuests]).
///
/// Issue 130 / ADR 0021: standard and hard need 3 reachers ([minVictimRoomReach])
/// and the murderer unplaced. Easy stays ungated: its set is singles-solvable,
/// so the pass places every guest (measured infeasible at any reach above 1).
bool murdererAmbiguityOk({
  required Difficulty difficulty,
  required int gridSize,
  required List<RoomDef> rooms,
  required List<Clue> clues,
  required List<String> suspectIds,
  required Pos victimPos,
  required List<ObjectDef> objects,
  required String murdererId,
}) {
  if (difficulty == Difficulty.easy) return true;
  final pass = DeductionEngine(
    gridSize: gridSize,
    rooms: rooms,
    clues: clues,
    suspectIds: suspectIds,
    victimPos: victimPos,
    objects: objects,
    tier: DeductionTier.singles,
  ).singlesPass();
  if (pass == null) return false;
  final victimRoom = rooms.firstWhere((r) => r.cells.contains(victimPos));
  final reach = pass.candidates.values
      .where((cells) => cells.any(victimRoom.cells.contains))
      .length;
  if (reach < minVictimRoomReach(difficulty)) return false;
  return !pass.placed.contains(murdererId);
}

/// Issue 119 / ADR 0015: the guests [clues] pin to a single room directly —
/// a positive [InRoom], or a positive item-anchored card ([OnObject],
/// [NearObject], [SoleNearObject], [BesideObject]) on a kind that stands in
/// exactly one room. Deduced pins (possible-room closure) do not count.
///
/// Public seam (like [possibleRoomsFor]; no @visibleForTesting so this
/// pure-Dart file stays flutter/meta-free).
Set<String> directPinnedGuests(
  List<Clue> clues,
  List<ObjectDef> objects,
  List<RoomDef> rooms,
) => {
  for (final c in clues)
    if (!c.negated && _pinsDirectly(c, objects, rooms)) c.suspectId,
};

bool _pinsDirectly(Clue c, List<ObjectDef> objects, List<RoomDef> rooms) {
  if (c is InRoom) return true;
  final id = _itemAnchoredId(c);
  return id != null &&
      _roomsWithKind(_kindOfObject(id, objects), objects, rooms).length == 1;
}

/// ADR 0013 (issue #117) — the per-guest possible-room closure: the room
/// ids guest [suspectId]'s picked cards plus the visible map still allow.
/// One intersection pass over the guest's OWN picked cards (bounded, no
/// iteration; no cross-guest room-claim term — under issue #118 one
/// guest's room card no longer excludes a room for anyone else, and the
/// legacy premise is covered by the landed ADR 0012 rule 3 anyway): a
/// positive [InRoom] pins the set to its room, a negated one removes it;
/// a positive item-anchored card ([OnObject], [NearObject],
/// [SoleNearObject], positive [BesideObject]) narrows to the rooms holding
/// its kind; a negated [BesideObject] removes them. Row, column, direction
/// and victim-row cards never narrow (they carry no room statement).
///
/// Public seam (like the ADR 0011/0012 predicates; no @visibleForTesting
/// so this pure-Dart file stays flutter/meta-free): the forced-skip and
/// the item-wins displacement below both read it, and
/// skip_predicates_test.dart pins the seam directly.
Set<String> possibleRoomsFor(
  String suspectId,
  List<Clue> picked,
  List<ObjectDef> objects,
  List<RoomDef> rooms,
) {
  var possible = {for (final room in rooms) room.id};
  for (final card in picked) {
    if (card.suspectId != suspectId) continue;
    possible = _narrowPossible(possible, card, objects, rooms);
  }
  return possible;
}

/// One card's narrowing of the possible set (ADR 0013): the item-anchored
/// kinds narrow by the card's kind first, the room card pins or removes,
/// everything else passes through.
Set<String> _narrowPossible(
  Set<String> possible,
  Clue card,
  List<ObjectDef> objects,
  List<RoomDef> rooms,
) {
  final objectId = _itemAnchoredId(card);
  if (objectId != null) {
    return _narrowByItemKind(
      possible,
      card,
      _kindOfObject(objectId, objects),
      objects,
      rooms,
    );
  }
  if (card is InRoom) return _narrowByRoomCard(possible, card);
  return possible;
}

/// The room card's narrowing (ADR 0013): negated removes its room,
/// positive pins the guest to it — an empty pin can only come from a
/// synthetic unit fixture, since every generated card is true of the
/// solution and the guest's solution room survives every narrowing.
Set<String> _narrowByRoomCard(Set<String> possible, InRoom card) {
  if (card.negated) return possible..remove(card.roomId);
  return possible.contains(card.roomId) ? {card.roomId} : <String>{};
}

/// The item-anchored card's narrowing (ADR 0013): a negated
/// [BesideObject] removes the rooms holding its kind, a positive
/// item-anchored card narrows to them (the negated on/near/sole shapes do
/// not exist — issue 111 — so the polarity fully splits here).
Set<String> _narrowByItemKind(
  Set<String> possible,
  Clue card,
  ObjectKind kind,
  List<ObjectDef> objects,
  List<RoomDef> rooms,
) {
  final kindRooms = _roomsWithKind(kind, objects, rooms);
  if (card.negated) return possible..removeAll(kindRooms);
  return possible.intersection(kindRooms).toSet();
}

/// The room ids holding an instance of [kind] on the visible map.
Set<String> _roomsWithKind(
  ObjectKind kind,
  List<ObjectDef> objects,
  List<RoomDef> rooms,
) => {
  for (final object in objects)
    if (object.kind == kind) roomOf(rooms, object.pos)!,
};

/// ADR 0020 — corner and alone cards the visible map already settles: true
/// when every room the guest can still be in (ADR 0013 closure) makes the
/// card certain, so it would restate what the map shows. Free cells are room
/// cells without a blocking item (the victim cell is ignored, so the rule
/// only ever skips less). Negated InCorner: no possible room has a free
/// corner. Positive InCorner: every free cell of every possible room is a
/// corner. Positive AloneInRoom: every possible room has at most one free
/// cell.
///
/// Public seam (like [possibleRoomsFor]; no @visibleForTesting).
bool entailedByRoomShape(
  Clue candidate,
  List<Clue> picked,
  List<ObjectDef> objects,
  List<RoomDef> rooms,
) {
  if (candidate is! InCorner && candidate is! AloneInRoom) return false;
  final free = _possibleFreeCells(candidate, picked, objects, rooms);
  return free.isNotEmpty && _shapeSettled(candidate, free, rooms);
}

/// The free cells of each room the candidate's guest can still be in.
List<List<Pos>> _possibleFreeCells(
  Clue candidate,
  List<Clue> picked,
  List<ObjectDef> objects,
  List<RoomDef> rooms,
) {
  final possible = possibleRoomsFor(
    candidate.suspectId,
    picked,
    objects,
    rooms,
  );
  return [
    for (final room in rooms.where((r) => possible.contains(r.id)))
      _freeCells(room, objects),
  ];
}

/// True when every possible room's [free] cells make [candidate] certain.
bool _shapeSettled(Clue candidate, List<List<Pos>> free, List<RoomDef> rooms) =>
    switch (candidate) {
      InCorner(negated: true) => free.every(
        (cells) => !cells.any((c) => isRoomCorner(rooms, c)),
      ),
      InCorner() => free.every(
        (cells) => cells.every((c) => isRoomCorner(rooms, c)),
      ),
      AloneInRoom(negated: false) => free.every((cells) => cells.length <= 1),
      _ => false,
    };

/// The cells of [room] a guest may stand on (no blocking item).
List<Pos> _freeCells(RoomDef room, List<ObjectDef> objects) => [
  for (final c in room.cells)
    if (!objects.any((o) => !o.occupiable && o.pos == c)) c,
];

/// ADR 0013 — the closure skip: true when [candidate] is one of the four
/// room-level card shapes (InRoom and BesideObject, both polarities) and
/// the guest's OTHER picked cards plus the visible map already settle it —
/// the leave-one-out possible-room set leaves nothing for the card to say,
/// so adding it would only restate what the player can already see:
///
/// - negated InRoom(R): R lies outside the possible set;
/// - negated BesideObject(K): no possible room holds K;
/// - positive BesideObject(K): every possible room holds K;
/// - positive InRoom(R): R is the only possible room.
///
/// Cell-level candidates (on/near/sole), rows, columns and directions are
/// never settled by room-level facts and always return false here; the
/// landed ADR 0011/0012 predicates run UNCHANGED on top of this check
/// (additive wiring, zero churn for their pinned tests).
///
/// Public seam (like [possibleRoomsFor]; no @visibleForTesting so this
/// pure-Dart file stays flutter/meta-free): skip_predicates_test.dart
/// pins the seam directly.
bool forcedByPossibleRooms(
  Clue candidate,
  List<Clue> picked,
  List<ObjectDef> objects,
  List<RoomDef> rooms,
) {
  if (candidate is InRoom) {
    return _roomCardForcedByClosure(
      candidate,
      possibleRoomsFor(candidate.suspectId, picked, objects, rooms),
    );
  }
  if (candidate is BesideObject) {
    return _besideCardForcedByClosure(
      candidate,
      possibleRoomsFor(candidate.suspectId, picked, objects, rooms),
      objects,
      rooms,
    );
  }
  return false;
}

/// The InRoom forced checks (ADR 0013): negated skips when its room is
/// already excluded; positive (only the guest's own room ever pool
/// candidates) when the possible set is a subset of that room — the
/// literal `possible ⊆ {R}` (generated sets always keep the guest's room
/// in the set, so this fires exactly when the set is that room).
bool _roomCardForcedByClosure(InRoom candidate, Set<String> possible) =>
    candidate.negated
    ? !possible.contains(candidate.roomId)
    : {candidate.roomId}.containsAll(possible);

/// The BesideObject forced checks (ADR 0013): negated skips when no
/// possible room holds the kind; positive when every possible room does
/// (and the set is nonempty — the issue's "(and possible nonempty)").
bool _besideCardForcedByClosure(
  BesideObject candidate,
  Set<String> possible,
  List<ObjectDef> objects,
  List<RoomDef> rooms,
) {
  final overlap = possible.intersection(
    _roomsWithKind(_kindOfObject(candidate.objectId, objects), objects, rooms),
  );
  if (candidate.negated) return overlap.isEmpty;
  return possible.isNotEmpty && overlap.length == possible.length;
}

/// ADR 0013 — the item-wins displacement eligibility: true when [clue] is
/// an item-anchored card ([OnObject], [NearObject], [SoleNearObject],
/// [BesideObject] of either polarity), so the swap may apply. Room cards
/// never arrive as displacers — a positive InRoom beside a picked
/// room-level card is skipped (#114's symmetric rule), and a negative one
/// cannot carry the information it would have to replace.
bool _canDisplace(Clue clue) => _itemAnchoredId(clue) != null;

/// The displacement targets: the picked room-level cards of [clue]'s guest
/// that [clue]'s constraint settles — each tested leave-one-out against the
/// picked set minus the card plus [clue] itself, exactly the settled check
/// [forcedByPossibleRooms] applies to a candidate (and exactly the sweep
/// counter's definition), so the swap only replaces cards whose information
/// the arriving card plus the rest fully carries and the engine state only
/// tightens. Polarity-free: a negated arrival (a second BesideObject) can
/// settle an earlier picked room-level card just as a positive one can.
List<Clue> _displacementTargets(
  Clue clue,
  List<Clue> picked,
  List<ObjectDef> objects,
  List<RoomDef> rooms,
) {
  if (!_canDisplace(clue)) return const [];
  final targets = <Clue>[];
  for (final card in picked) {
    if (!_roomLevelCardOf(card, clue.suspectId)) continue;
    final context = [...picked, clue]..remove(card);
    if (forcedByPossibleRooms(card, context, objects, rooms)) {
      targets.add(card);
    }
  }
  return targets;
}

/// True when [card] is one of the four room-level card shapes for
/// [suspectId] (both InRoom polarities, BesideObject of either polarity) —
/// the cards the item-wins displacement may replace. Not the #114 helper's
/// narrower shape (that one only counts the room card's entailments).
bool _roomLevelCardOf(Clue card, String suspectId) =>
    card.suspectId == suspectId && (card is InRoom || card is BesideObject);

/// Issue 125: a card that completes a pinning pair never enters the set;
/// issue 130: nor a second positional card.
bool _blockedByPinCaps(Clue clue, List<Clue> picked) =>
    pinningPairCards([...picked, clue]).isNotEmpty ||
    positionalCapReached(clue, picked);

/// ADR 0013 add step — the item-wins displacement and the closure skip,
/// shared by the candidate add sites. An arriving item-anchored card
/// ([OnObject], [NearObject], [SoleNearObject], [BesideObject] of either
/// polarity) first REPLACES the picked room-level cards of the same guest
/// that its constraint settles (the owner's standing ruling: the item clue
/// wins — the displaced cards' information is carried by the arriving card
/// plus the rest, so the set only tightens; the site's own window checks
/// run on the mutated list, a failing attempt drops). A room-level
/// candidate the other cards already settle is never added. Returns true
/// when [clue] was added.
///
/// Public seam (like [possibleRoomsFor]; no @visibleForTesting so this
/// pure-Dart file stays flutter/meta-free): skip_predicates_test.dart
/// pins the seam directly.
bool addWithClosure(
  Clue clue,
  List<Clue> picked,
  List<ObjectDef> objects,
  List<RoomDef> rooms,
) {
  if (_blockedByPinCaps(clue, picked)) return false;
  final displaced = _displacementTargets(clue, picked, objects, rooms);
  if (displaced.isNotEmpty) {
    for (final card in displaced) {
      picked.remove(card);
    }
    picked.add(clue);
    return true;
  }
  if (forcedByPossibleRooms(clue, picked, objects, rooms)) return false;
  picked.add(clue);
  return true;
}

/// ADR 0011: any own-card skip rule fires — adding [candidate] beside the
/// guest's own cards already in [picked] would ship an entailed pair.
bool _entailedByOwnCards(
  Clue candidate,
  List<Clue> picked,
  List<ObjectDef> objects,
) =>
    entailedByOwnRoomCard(candidate, picked) ||
    entailedByRoomLevelCard(candidate, picked) ||
    entailedBySoleNearCard(candidate, picked, objects);

/// ADR 0012: any map-aware skip rule fires — adding [candidate] beside the
/// cards already in [picked] would ship a card the picked set plus the
/// visible map already forces. Issue #118: the old rule 3 (a negated room
/// card forced by ANOTHER guest's positive InRoom, one guest per room) is
/// gone — with rooms holding several guests, one guest's room card no
/// longer excludes the room for anyone else; those cards become
/// informative and may ship.
bool _entailedByMap(
  Clue candidate,
  List<Clue> picked,
  List<ObjectDef> objects,
  List<RoomDef> rooms,
) =>
    entailedByOwnItemCard(candidate, picked, objects, rooms) ||
    entailedByBesideRoomPair(candidate, picked, objects, rooms) ||
    entailedByRoomShape(candidate, picked, objects, rooms);

/// ADR 0011 and ADR 0012: any skip rule fires — adding [candidate] beside
/// the cards already in [picked] would ship an entailed card.
bool _entailedByPicked(
  Clue candidate,
  List<Clue> picked,
  List<ObjectDef> objects,
  List<RoomDef> rooms,
) =>
    _entailedByOwnCards(candidate, picked, objects) ||
    _entailedByMap(candidate, picked, objects, rooms);

/// Tops up a sub-window pick with pool candidates, preferring clue types the
/// case doesn't have yet so every type (e.g. the same-room item clue,
/// UX-8/ADR 0004) can appear on cards even when it never contributes to
/// the chain (a same-room BesideObject is logically an InRoom clue: one
/// guest per room). Issue #114 / ADR 0011: candidates entailed by the
/// guest's own cards are skipped. Issue #116 / ADR 0012: candidates the
/// picked set plus the visible map already force ([_entailedByPicked]
/// again, now room-aware) are skipped — both loops walk their ordered
/// lists, a skip just moves the walk further down. Evaluated per iteration
/// against the growing [picked]: a card added here can make later
/// candidates redundant. Returns the same list, mutated in place.
List<Clue> _fillToMinClues(
  List<Clue> picked,
  List<Clue> pool,
  int minClues,
  List<ObjectDef> objects,
  List<RoomDef> rooms,
) {
  if (picked.length >= minClues) return picked;
  final remaining = pool.where((c) => !picked.contains(c)).toList();
  final present = picked.map((c) => c.typeName).toSet();
  final ordered = [
    ...remaining.where((c) => !present.contains(c.typeName)),
    ...remaining.where((c) => present.contains(c.typeName)),
  ];
  for (final clue in ordered) {
    if (picked.length >= minClues) break;
    if (_entailedByPicked(clue, picked, objects, rooms)) continue;
    // Issue #117 / ADR 0013: the closure skip and the item-wins
    // displacement run inside the shared add step (a displacement only
    // tightens the constraint set, so adding clues still preserves chain
    // solvability).
    addWithClosure(clue, picked, objects, rooms);
  }
  return picked;
}

/// Issue #10: top the picked set up to the difficulty's negated cap with
/// remaining pool candidates. Additions only: pool negated entries are true
/// of the solution, so chain solvability is preserved, and the clue window bounds
/// how many fit (attempts above maxClues were already rejected above).
/// Issue #114 / ADR 0011: negated candidates entailed by the guest's own
/// cards ([_entailedByPicked]) are skipped; issue #116 / ADR 0012: the same
/// predicate now also drops the room cards the map-aware rules force. The
/// top-up only ever adds negated cards, so rule 2 (a positive near/sole
/// pair rule) cannot newly fire mid-loop; rule 1 needs a positive room
/// card, also never added here — per-iteration evaluation keeps the rules
/// uniform with the fill.
void _topUpNegated(
  List<Clue> picked,
  List<Clue> pool,
  Difficulty difficulty,
  int maxClues,
  List<ObjectDef> objects,
  List<RoomDef> rooms,
) {
  final negatedCap = difficulty.maxNegatedClues;
  if (negatedCap <= 0) return;
  // Materialized snapshot: pool entries are distinct instances, so the
  // lazy `!picked.contains(c)` filter and this snapshot agree on every
  // element the loop visits.
  _fillNegatedQuota(
    picked,
    _negatedLeft(pool, picked),
    negatedCap,
    maxClues,
    objects,
    rooms,
  );
}

/// Adds [left] to [picked] until the negated quota or the clue window
/// caps out, skipping candidates entailed by the guest's own cards
/// (ADR 0011) or forced by the picked set plus the visible map (ADR 0012).
void _fillNegatedQuota(
  List<Clue> picked,
  List<Clue> left,
  int negatedCap,
  int maxClues,
  List<ObjectDef> objects,
  List<RoomDef> rooms,
) {
  for (final clue in left) {
    if (_negatedQuotaFull(picked, negatedCap, maxClues)) break;
    if (_entailedByPicked(clue, picked, objects, rooms)) continue;
    // Issue #117 / ADR 0013: the closure skip and the item-wins
    // displacement run inside the shared add step.
    if (!addWithClosure(clue, picked, objects, rooms)) continue;
  }
}

/// True when the negated top-up must stop: the negated quota is full or
/// the clue window is. The quota is RECOUNTED per check — the item-wins
/// displacement (ADR 0013) can fire under this loop too, and an
/// incremental count would drift from the set it measures.
bool _negatedQuotaFull(List<Clue> picked, int negatedCap, int maxClues) =>
    picked.where((c) => c.negated).length >= negatedCap ||
    picked.length >= maxClues;

/// The not-yet-picked negated pool candidates, in pool order.
List<Clue> _negatedLeft(List<Clue> pool, List<Clue> picked) =>
    pool.where((c) => c.negated && !picked.contains(c)).toList();

List<String> suspectIds(List<Suspect> suspects) =>
    suspects.map((s) => s.id).toList();

/// Test seam for the issue-#93 pool-level leak assertions: rebuilds the
/// candidate pool of an already-generated case via [_cluePool] — the exact
/// call [_buildClueSet] makes when the case was born (same rooms, solution,
/// victim and objects). The positive side is rng-free: the exclusion
/// filters run at the emit sites before any shuffle, so the candidate SET
/// is data-deterministic for the case. The negated side is capped by a
/// shuffle-take, so a second run may carry a different negated subset —
/// every candidate it can carry is drawn from the already-filtered negated
/// list, which is why an excluded class appearing in ANY rebuilt pool is
/// impossible unless an emit site regressed. Lets leak_filter_test assert
/// the pool itself, not only the shipped set.
List<Clue> cluePoolFor(MurderCase murderCase) => _cluePool(
  murderCase.difficulty,
  murderCase.suspects,
  murderCase.rooms,
  murderCase.solution,
  murderCase.victimPos,
  roomOf(murderCase.rooms, murderCase.victimPos)!,
  murderCase.objects,
  Random(0),
);

/// Backtracking over rows in random order; first complete assignment wins.
/// Issue #98: a layout with no such assignment is refused before the
/// search — see [placementFeasible]. Hard adds the [murdererFirst] order.
Map<String, Pos>? _randomPlacement(
  int g,
  List<RoomDef> rooms,
  String victimRoomId,
  bool coverAllRooms,
  Random rng, {
  bool murdererFirst = false,
}) {
  if (!coverAllRooms && !placementFeasible(g, rooms, victimRoomId)) {
    return null;
  }
  return searchPlacement(
    g: g,
    rooms: rooms,
    victimRoomId: victimRoomId,
    coverAllRooms: coverAllRooms,
    rng: rng,
    murdererFirst: murdererFirst,
  ).solution;
}

/// The placement search on [rooms] (public seam, plainly public like
/// [placementFeasible]; no @visibleForTesting so this pure-Dart file stays
/// flutter/meta-free): the solution — null when none — and the number of
/// nodes the search walked, so a test can pin the [murdererFirst] order's
/// effect.
({Map<String, Pos>? solution, int nodes}) searchPlacement({
  required int g,
  required List<RoomDef> rooms,
  required String victimRoomId,
  required Random rng,
  bool coverAllRooms = false,
  bool murdererFirst = false,
}) {
  final search = _RandomizedPlacement(
    g,
    rooms,
    victimRoomId,
    coverAllRooms,
    rng,
    murdererFirst: murdererFirst,
  );
  return (solution: search.search(), nodes: search.nodes);
}

/// True when some placement gives [victimRoomId] exactly one guest: a cell
/// of the room takes that guest while every other row pairs with a column
/// of its own outside the room. False means the placement search has no
/// leaf to find. Proving that by search walked up to 8! dead nodes at 9×9
/// (a two-row hall, say) — about 200 ms per dropped attempt and most of a
/// hard case's generation time (issue #98). Easy cases also need every
/// room covered, so they keep the plain search.
///
/// Public seam (plainly public, like [possibleRoomsFor]; no
/// @visibleForTesting so this pure-Dart file stays flutter/meta-free):
/// placement_feasibility_test.dart pins it against an exhaustive search.
bool placementFeasible(int g, List<RoomDef> rooms, String victimRoomId) {
  final room = rooms.firstWhere((r) => r.id == victimRoomId);
  return room.cells.any(
    (cell) => _RowColumnMatching(g, room, cell).coversAllRows(),
  );
}

/// One feasibility probe: every row but [cell]'s takes a column of its own
/// outside [room], [cell]'s column excepted — an augmenting-path matching.
class _RowColumnMatching {
  _RowColumnMatching(this.g, this.room, this.cell)
    : takenBy = List<int>.filled(g, -1);

  final int g;
  final RoomDef room;
  final Pos cell;

  /// The row holding each column; -1 while a column is free.
  final List<int> takenBy;

  bool coversAllRows() {
    for (var row = 0; row < g; row++) {
      if (row != cell.row && !_takesColumn(row, {})) return false;
    }
    return true;
  }

  /// [row] takes a column open to it; the row that held that column moves
  /// on (recursively) or is none.
  bool _takesColumn(int row, Set<int> seen) {
    for (var col = 0; col < g; col++) {
      if (!_open(row, col, seen)) continue;
      final holder = takenBy[col];
      if (holder == -1 || _takesColumn(holder, seen)) {
        takenBy[col] = row;
        return true;
      }
    }
    return false;
  }

  /// [col] is new to this path, is not [cell]'s and lies outside [room]
  /// for [row].
  bool _open(int row, int col, Set<int> seen) =>
      col != cell.col &&
      !room.cells.contains((row: row, col: col)) &&
      seen.add(col);
}

/// Mutable random-placement search (issue 35 decomposition). The rng call
/// order matches the original inline dfs exactly: one column shuffle per
/// row, recursing row by row.
///
/// Issue #118: rooms are free — any number of guests — except the victim's
/// room, which the search enters at most once; the leaf additionally
/// requires the victim room to be entered (exactly one guest) and easy
/// cases to cover every room. [usedRooms] doubles as the covered-rooms
/// set for the easy leaf check.
///
/// Issue #98 ([murdererFirst], hard only): the victim room's guest draws
/// first — a random cell of the room that leaves every other row a column
/// of its own — and the rows fill in around it. Searched in row order, a
/// run of rows that missed the room was walked down to its failed leaf
/// again and again: hundreds of nodes per 9×9 layout.
class _RandomizedPlacement {
  _RandomizedPlacement(
    this.g,
    this.rooms,
    this.victimRoomId,
    this.coverAllRooms,
    this.rng, {
    required this.murdererFirst,
  }) : solution = <String, Pos>{},
       usedCols = List<bool>.filled(g, false),
       usedRooms = <String>{},
       suspectIds = List.generate(g, (i) => 's$i'),
       roomAt = [
         for (var row = 0; row < g; row++)
           [
             for (var col = 0; col < g; col++)
               roomOf(rooms, (row: row, col: col))!,
           ],
       ],
       guestsInRoom = {for (final room in rooms) room.id: 0};

  final int g;
  final List<RoomDef> rooms;
  final String victimRoomId;
  final bool coverAllRooms;
  final Random rng;
  final bool murdererFirst;

  /// The row of the victim room's guest once it is placed; -1 before.
  int murdererRow = -1;

  /// Cells the search placed so far (its walked nodes).
  int nodes = 0;
  final Map<String, Pos> solution;
  final List<bool> usedCols;
  final Set<String> usedRooms;
  final List<String> suspectIds;

  /// Room id per cell and guests standing per room, read once per visited
  /// node (issue #98: the per-node room scan was most of a 9×9 search).
  final List<List<String>> roomAt;
  final Map<String, int> guestsInRoom;

  Map<String, Pos>? search() => murdererFirst ? _murdererFirst() : dfs(0);

  /// The victim room's guest: the first cell in rng order that passes the
  /// feasibility probe, placed like any other guest.
  Map<String, Pos>? _murdererFirst() {
    final room = rooms.firstWhere((r) => r.id == victimRoomId);
    final cells = [...room.cells]..shuffle(rng);
    for (final cell in cells) {
      if (!_RowColumnMatching(g, room, cell).coversAllRows()) continue;
      murdererRow = cell.row;
      usedCols[cell.col] = true;
      usedRooms.add(victimRoomId);
      guestsInRoom[victimRoomId] = 1;
      solution[suspectIds[cell.row]] = cell;
      return dfs(0);
    }
    return null;
  }

  Map<String, Pos>? dfs(int row) {
    if (row == g) return _leafSolution();
    if (row == murdererRow) return dfs(row + 1);
    final cols = List.generate(g, (i) => i)..shuffle(rng);
    for (final col in cols) {
      final found = tryCell(row, col);
      if (found != null) return found;
    }
    return null;
  }

  /// The leaf: the victim's room must hold its one guest (exactly-one rule,
  /// issue #118) and easy cases must cover every room. Split off [dfs] to
  /// keep both members inside the CRAP budget.
  Map<String, Pos>? _leafSolution() {
    if (!usedRooms.contains(victimRoomId)) return null;
    if (coverAllRooms && usedRooms.length != rooms.length) return null;
    return Map.of(solution);
  }

  Map<String, Pos>? tryCell(int row, int col) {
    if (usedCols[col]) return null;
    final cell = (row: row, col: col);
    final roomId = roomAt[row][col];
    if (!_roomOpen(roomId)) return null;
    nodes++;
    usedCols[col] = true;
    usedRooms.add(roomId);
    guestsInRoom[roomId] = guestsInRoom[roomId]! + 1;
    solution[suspectIds[row]] = cell;
    final found = _descend(row + 1);
    if (found != null) return found;
    solution.remove(suspectIds[row]);
    usedCols[col] = false;
    guestsInRoom[roomId] = guestsInRoom[roomId]! - 1;
    if (guestsInRoom[roomId] == 0) usedRooms.remove(roomId);
    return null;
  }

  /// The next row's subtree; under [murdererFirst] skipped when the forward
  /// check fails, so no dead end is ever walked.
  Map<String, Pos>? _descend(int from) =>
      murdererFirst && !_rowsMatchable(from) ? null : dfs(from);

  /// Forward check: every row from [from] on — the murderer's excepted —
  /// can still take a column of its own outside the victim's room.
  bool _rowsMatchable(int from) {
    final owner = List<int>.filled(g, -1);
    for (var row = from; row < g; row++) {
      if (row != murdererRow && !_takesColumn(row, owner, {})) return false;
    }
    return true;
  }

  /// [row] takes a free column outside the victim's room; the row that
  /// held that column moves on (recursively) or is none.
  bool _takesColumn(int row, List<int> owner, Set<int> seen) {
    for (var col = 0; col < g; col++) {
      if (!_freeFor(row, col, seen)) continue;
      if (owner[col] == -1 || _takesColumn(owner[col], owner, seen)) {
        owner[col] = row;
        return true;
      }
    }
    return false;
  }

  /// [col] is free, lies outside the victim's room on [row] and is new to
  /// this path (a column the row cannot take stays new to the path: another
  /// row of the same augmenting path may still need it).
  bool _freeFor(int row, int col, Set<int> seen) =>
      !usedCols[col] && roomAt[row][col] != victimRoomId && seen.add(col);

  /// True while [roomId] may still take a guest: the victim's room stays
  /// open until its single guest is placed; every other room is always
  /// open (issue #118).
  bool _roomOpen(String roomId) =>
      roomId != victimRoomId || !usedRooms.contains(victimRoomId);
}

/// Manhattan distance between two cells.
int _manhattanDistance(Pos from, Pos to) =>
    (from.row - to.row).abs() + (from.col - to.col).abs();

/// Assigns suspects to rows in order (one suspect per row via the placement
/// search), so each suspect id maps to exactly one cell.
List<Clue> _cluePool(
  Difficulty difficulty,
  List<Suspect> suspects,
  List<RoomDef> rooms,
  Map<String, Pos> solution,
  Pos victimPos,
  String victimRoomId,
  List<ObjectDef> objects,
  Random rng,
) {
  final byType = <String, List<Clue>>{
    'inRoom': [],
    'onObject': [],
    'soleNearObject': [],
    'nearObject': [],
    'beside': [],
    'besideObject': [],
    'sameCol': [],
    'direction': [],
    'inLine': [],
    'sameRoomAs': [],
    'inCorner': [],
    'aloneInRoom': [],
  };
  _positiveCandidates(
    suspects,
    solution,
    rooms,
    victimPos,
    victimRoomId,
    objects,
    byType,
  );
  // Issue 122 / ADR 0017: drop positive cards that confine their guest to
  // the victim's room (no rng call).
  final gridSize = suspects.length;
  for (final list in byType.values) {
    list.removeWhere(
      (c) => pinsToVictimRoom(c, rooms, victimPos, objects, gridSize),
    );
  }

  // Cap each type deterministically (shuffle, then take). Issue #93: the
  // take() is dropped rather than enlarged — a shuffle-then-take cap is
  // prefix-preserving (same shuffle, bigger take appends candidates past
  // the old first 10 without moving them), so widening it never changed any
  // case the smaller pool generated; it only rescued attempts that
  // exhausted. Measured at the 9×9 board with the killer-naming exclusions
  // applied, cap 10 (the historical value) and cap 18 both starve the
  // uniqueness search — the minimize loop needs prefixes 41-100 clues
  // deep (hard seeds 1/3/5 measured) — so the pool keeps every shuffled
  // candidate. 5×5 output stays byte-identical to the cap-10 pool because
  // only post-prefix candidates are appended.
  //
  // Issue 111: the one exception is the direction type — after its shuffle
  // it keeps only its first [_maxDirectionCards] candidates, so a case can
  // never ship more direction cards than the cap. The shuffle call order is
  // untouched (no rng call added or moved).
  final pool = [
    for (final entry in _typeOrder(difficulty, byType))
      ...(entry.value..shuffle(rng)).take(
        entry.key == 'direction' ? _maxDirectionCards : entry.value.length,
      ),
  ];

  // Issue #10: negated candidates, drawn TRUE of the solution (a card clue
  // is always a true statement): each raw predicate below is false of the
  // solution, so its negation holds. The pool carries at most the
  // difficulty's negated cap, so every downstream selection (minimize,
  // prune, coverage, fill) obeys the cap without any removal step. Guarded
  // by cap > 0 so easy keeps the exact old pool and rng stream. Per-type
  // caps: negated candidates join the pool like every other type; with
  // ≤3 negated in total, per-type counts stay trivially within it.
  final negatedCap = difficulty.maxNegatedClues;
  if (negatedCap > 0) {
    final negated = _negatedCandidates(
      suspects,
      solution,
      rooms,
      victimPos,
      objects,
    );
    pool.addAll((negated..shuffle(rng)).take(negatedCap));
  }
  return pool;
}

/// The pool walk order (issue 129): the minimize walk takes candidates in
/// pool order, so hard moves the plain in-room cards to the back and the
/// guest-with-guest, corner and alone cards stay ahead of them. Easy and
/// standard keep the insertion order.
Iterable<MapEntry<String, List<Clue>>> _typeOrder(
  Difficulty difficulty,
  Map<String, List<Clue>> byType,
) => difficulty == Difficulty.hard
    ? [
        ...byType.entries.where((e) => e.key != 'inRoom'),
        MapEntry('inRoom', byType['inRoom']!),
      ]
    : byType.entries;

/// The positive (non-negated) candidate pool, in the original per-suspect
/// order: own room, suspect pairs (directions only since issue 113 — the
/// suspect-pair row/col/beside emits were dead code), victim relations,
/// then objects (issue 35 decomposition).
///
/// Issue #93 exclusions at the emit sites: no InRoom(victim's room) — the
/// only suspect whose own room equals the victim's room is the murderer, so
/// that card names the killer; no Beside(victim) positive; and no positive
/// object card for a kind with an instance in the victim's room (same
/// killer-naming shape, type level per issue 113). SameCol(victim) is
/// never emitted (positive pool).
void _positiveCandidates(
  List<Suspect> suspects,
  Map<String, Pos> solution,
  List<RoomDef> rooms,
  Pos victimPos,
  String victimRoomId,
  List<ObjectDef> objects,
  Map<String, List<Clue>> byType,
) {
  final ids = suspects.map((s) => s.id).toList();
  for (final s in ids) {
    final sp = solution[s]!;
    // InRoom: only the suspect's actual room is true of the solution — but
    // the victim's own room is never emitted positive (issue #93).
    final ownRoom = roomOf(rooms, sp)!;
    if (ownRoom != victimRoomId) {
      byType['inRoom']!.add(
        InRoom(suspectId: s, roomId: ownRoom, negated: false),
      );
    }
    _pairCandidates(ids, sp, s, solution, byType);
    _lineAndRoomCandidates(ids, sp, s, victimPos, rooms, solution, byType);
    _victimDirections(sp, victimPos, s, byType);
    _objectCandidates(rooms, sp, victimRoomId, objects, s, byType);
  }
  _soleNearCandidates(suspects, solution, rooms, victimRoomId, objects, byType);
}

/// Issue 113: one pass over the object KINDS (outside the per-suspect
/// loop): the only guest near the kind — a same-room Manhattan-1 neighbour
/// of some instance — gets a SoleNearObject candidate when every OTHER
/// guest map-wide is neither near nor on any instance of the kind. At most
/// ONE candidate per kind (two same-kind sole cards are structurally
/// impossible: each card's guest would be the other's "another guest").
/// Kinds with an instance in the victim's room are skipped (issue #93 at
/// type level, same killer-naming shape as BesideObject).
void _soleNearCandidates(
  List<Suspect> suspects,
  Map<String, Pos> solution,
  List<RoomDef> rooms,
  String victimRoomId,
  List<ObjectDef> objects,
  Map<String, List<Clue>> byType,
) {
  final byKind = <ObjectKind, List<ObjectDef>>{};
  for (final obj in objects) {
    byKind.putIfAbsent(obj.kind, () => []).add(obj);
  }
  for (final entry in byKind.entries) {
    if (_kindInVictimRoom(entry.value, rooms, victimRoomId)) continue;
    final sole = _soleNearGuest(suspects, solution, rooms, entry.value);
    if (sole == null) continue;
    // The witness is the instance that makes the card true: the sole
    // guest's same-room neighbour of this kind.
    final solePos = solution[sole]!;
    final witness = _nearWitness(
      entry.value,
      solePos,
      roomOf(rooms, solePos),
      rooms,
    )!;
    byType['soleNearObject']!.add(
      SoleNearObject(suspectId: sole, objectId: witness.id, negated: false),
    );
  }
}

/// The id of the only guest NEAR the kind (same-room Manhattan-1 from some
/// instance, and not sitting on any instance of it — a guest on the seat
/// cannot be the sole) with no OTHER guest near or on any instance of the
/// kind, map-wide; null when none or several qualify (issue 113).
String? _soleNearGuest(
  List<Suspect> suspects,
  Map<String, Pos> solution,
  List<RoomDef> rooms,
  List<ObjectDef> instances,
) {
  final near = suspects
      .where((s) => _soleEligible(solution[s.id]!, instances, rooms))
      .toList();
  if (near.length != 1) return null;
  final sole = near.single.id;
  final othersBlocked = suspects.any(
    (o) => o.id != sole && _onOrNearKind(solution[o.id]!, instances, rooms),
  );
  if (othersBlocked) return null;
  return sole;
}

/// A SoleNearObject candidate guest: near the kind AND not sitting on any
/// of its instances (issue 113).
bool _soleEligible(Pos pos, List<ObjectDef> instances, List<RoomDef> rooms) =>
    _nearGuestAt(pos, instances, rooms) && !_onKind(pos, instances);

/// True when [pos] sits on some instance of the kind (issue 113).
bool _onKind(Pos pos, List<ObjectDef> instances) =>
    instances.any((o) => o.pos == pos);

/// True when [pos] is a same-room Manhattan-1 neighbour of some instance
/// of the kind (the NearObject reading, issue 113).
bool _nearGuestAt(Pos pos, List<ObjectDef> instances, List<RoomDef> rooms) =>
    instances.any(
      (o) =>
          _manhattanDistance(pos, o.pos) == 1 &&
          roomOf(rooms, o.pos) == roomOf(rooms, pos),
    );

/// True when [pos] sits on some instance of the kind or is same-room
/// adjacent to one — the SoleNearObject exclusion every OTHER guest lives
/// under, map-wide (issue 113).
bool _onOrNearKind(Pos pos, List<ObjectDef> instances, List<RoomDef> rooms) =>
    instances.any(
      (o) =>
          o.pos == pos ||
          (_manhattanDistance(pos, o.pos) == 1 &&
              roomOf(rooms, o.pos) == roomOf(rooms, pos)),
    );

/// Issue 119 positive candidates for guest [s]: `InLine` for his own row
/// and column (never the victim's row or column, which would read as the
/// banned victim-row/column cards) and `SameRoomAs` toward every guest in
/// his room (the victim's room holds one guest, so neither side is ever the
/// murderer).
void _lineAndRoomCandidates(
  List<String> ids,
  Pos sp,
  String s,
  Pos victimPos,
  List<RoomDef> rooms,
  Map<String, Pos> solution,
  Map<String, List<Clue>> byType,
) {
  final lines = byType['inLine']!;
  if (sp.row != victimPos.row) {
    lines.add(
      InLine(suspectId: s, index: sp.row, isCol: false, negated: false),
    );
  }
  if (sp.col != victimPos.col) {
    lines.add(InLine(suspectId: s, index: sp.col, isCol: true, negated: false));
  }
  final mates = _guestsInRoomOf(sp, s, ids, rooms, solution, same: true);
  byType['sameRoomAs']!.addAll([
    for (final t in mates)
      SameRoomAs(suspectId: s, targetId: t, negated: false),
  ]);
  _cornerAloneCandidates(s, sp, mates.isEmpty, rooms, victimPos, byType);
}

/// Issue 129 positive candidates: a corner card when the guest stands in a
/// room corner; an alone card when no other guest shares his room — never
/// for the victim's room, whose single guest is alone by the exactly-one
/// rule (the card would restate it).
void _cornerAloneCandidates(
  String s,
  Pos sp,
  bool alone,
  List<RoomDef> rooms,
  Pos victimPos,
  Map<String, List<Clue>> byType,
) {
  if (isRoomCorner(rooms, sp)) {
    byType['inCorner']!.add(InCorner(suspectId: s, negated: false));
  }
  if (alone && roomOf(rooms, sp) != roomOf(rooms, victimPos)) {
    byType['aloneInRoom']!.add(AloneInRoom(suspectId: s, negated: false));
  }
}

/// The guests other than [s] standing in (or, with [same] false, outside)
/// the room of [sp].
List<String> _guestsInRoomOf(
  Pos sp,
  String s,
  List<String> ids,
  List<RoomDef> rooms,
  Map<String, Pos> solution, {
  required bool same,
}) {
  final room = roomOf(rooms, sp);
  return [
    for (final t in ids)
      if (t != s && (roomOf(rooms, solution[t]!) == room) == same) t,
  ];
}

/// Issue 119 negated candidates for guest [s]: not seated (his cell holds
/// no chair or sofa) and not in the same room as each guest elsewhere.
void _negatedNewKinds(
  List<String> ids,
  String s,
  Pos sp,
  List<RoomDef> rooms,
  List<ObjectDef> objects,
  Map<String, Pos> solution,
  List<Clue> negated,
) {
  if (!objects.any((o) => o.occupiable && o.pos == sp)) {
    negated.add(Seated(suspectId: s, negated: true));
  }
  negated.addAll([
    for (final t in _guestsInRoomOf(sp, s, ids, rooms, solution, same: false))
      SameRoomAs(suspectId: s, targetId: t, negated: true),
  ]);
  _negatedCornerAlone(ids, s, sp, rooms, solution, negated);
}

/// Issue 129 negated candidates: not in a corner, and not alone (another
/// guest shares the room).
void _negatedCornerAlone(
  List<String> ids,
  String s,
  Pos sp,
  List<RoomDef> rooms,
  Map<String, Pos> solution,
  List<Clue> negated,
) {
  if (!isRoomCorner(rooms, sp)) {
    negated.add(InCorner(suspectId: s, negated: true));
  }
  if (_guestsInRoomOf(sp, s, ids, rooms, solution, same: true).isNotEmpty) {
    negated.add(AloneInRoom(suspectId: s, negated: true));
  }
}

/// Per-pair candidates: the four strict direction clues. Issue 113
/// tautology rule: the Manhattan-1 `Beside` emit and the suspect-pair
/// sameRow/sameCol emits are deleted — the base rules (one guest per row
/// and column) force two guests to never be orthogonally adjacent and to
/// never share a row or column, so those cards were dead code (positive)
/// or information-free (negated).
void _pairCandidates(
  List<String> ids,
  Pos sp,
  String s,
  Map<String, Pos> solution,
  Map<String, List<Clue>> byType,
) {
  for (final t in ids) {
    if (t == s) continue;
    final tp = solution[t]!;
    _pairDirections(s, sp, t, tp, byType);
  }
}

/// The four one-direction candidates for one suspect pair.
void _pairDirections(
  String s,
  Pos sp,
  String t,
  Pos tp,
  Map<String, List<Clue>> byType,
) {
  if (sp.row < tp.row) {
    byType['direction']!.add(
      DirectionClue(
        suspectId: s,
        targetId: t,
        direction: Direction.north,
        negated: false,
      ),
    );
  }
  if (sp.row > tp.row) {
    byType['direction']!.add(
      DirectionClue(
        suspectId: s,
        targetId: t,
        direction: Direction.south,
        negated: false,
      ),
    );
  }
  if (sp.col < tp.col) {
    byType['direction']!.add(
      DirectionClue(
        suspectId: s,
        targetId: t,
        direction: Direction.west,
        negated: false,
      ),
    );
  }
  if (sp.col > tp.col) {
    byType['direction']!.add(
      DirectionClue(
        suspectId: s,
        targetId: t,
        direction: Direction.east,
        negated: false,
      ),
    );
  }
}

/// The four one-direction victim candidates, in the original emission order.
void _victimDirections(
  Pos sp,
  Pos victimPos,
  String s,
  Map<String, List<Clue>> byType,
) {
  if (sp.row < victimPos.row) {
    byType['direction']!.add(
      DirectionClue(
        suspectId: s,
        targetId: victimId,
        direction: Direction.north,
        negated: false,
      ),
    );
  }
  if (sp.row > victimPos.row) {
    byType['direction']!.add(
      DirectionClue(
        suspectId: s,
        targetId: victimId,
        direction: Direction.south,
        negated: false,
      ),
    );
  }
  if (sp.col < victimPos.col) {
    byType['direction']!.add(
      DirectionClue(
        suspectId: s,
        targetId: victimId,
        direction: Direction.west,
        negated: false,
      ),
    );
  }
  if (sp.col > victimPos.col) {
    byType['direction']!.add(
      DirectionClue(
        suspectId: s,
        targetId: victimId,
        direction: Direction.east,
        negated: false,
      ),
    );
  }
}

/// UX-8 / ADR 0004, type-anchored per issue 113: propose the same-room
/// relation for every KIND in the suspect's room. Issue #93 at type level:
/// a kind with ANY instance standing in the victim's room is skipped on the
/// positive side — a guest sharing a room with that instance shares the
/// victim's room, so the card would name the killer. At most one candidate
/// per (suspect, kind) per type (the card text cannot say WHICH instance
/// it means, so duplicates of a kind are structurally impossible).
void _objectCandidates(
  List<RoomDef> rooms,
  Pos sp,
  String victimRoomId,
  List<ObjectDef> objects,
  String s,
  Map<String, List<Clue>> byType,
) {
  final guestRoom = roomOf(rooms, sp);
  final byKind = <ObjectKind, List<ObjectDef>>{};
  for (final obj in objects) {
    byKind.putIfAbsent(obj.kind, () => []).add(obj);
  }
  for (final entry in byKind.entries) {
    if (_kindInVictimRoom(entry.value, rooms, victimRoomId)) continue;
    _oneKindCandidates(entry.value, rooms, guestRoom, sp, s, byType);
  }
}

/// True when any instance of the kind stands in the victim's room — the
/// issue #93 killer guard at type level (issue 113).
bool _kindInVictimRoom(
  List<ObjectDef> instances,
  List<RoomDef> rooms,
  String victimRoomId,
) => instances.any((o) => roomOf(rooms, o.pos) == victimRoomId);

/// One kind's positive candidates for guest [s] (issue 113): at most one
/// per type, witnessed by the instance that makes it true — the seat the
/// guest sits on, the instance one same-room step away, the instance in
/// the guest's room.
void _oneKindCandidates(
  List<ObjectDef> instances,
  List<RoomDef> rooms,
  String? guestRoom,
  Pos sp,
  String s,
  Map<String, List<Clue>> byType,
) {
  final on = _onWitness(instances, sp);
  if (on != null) {
    byType['onObject']!.add(
      OnObject(suspectId: s, objectId: on.id, negated: false),
    );
  }
  final near = _nearWitness(instances, sp, guestRoom, rooms);
  if (near != null) {
    byType['nearObject']!.add(
      NearObject(suspectId: s, objectId: near.id, negated: false),
    );
  }
  final beside = _roomWitness(instances, guestRoom, rooms);
  if (beside != null) {
    byType['besideObject']!.add(
      BesideObject(suspectId: s, objectId: beside.id, negated: false),
    );
  }
}

/// The seat instance of the kind the guest sits on; null when none.
ObjectDef? _onWitness(List<ObjectDef> instances, Pos sp) =>
    instances.where((o) => o.occupiable && o.pos == sp).firstOrNull;

/// The instance of the kind one same-room step from [sp]; null when none
/// (Manhattan exactly 1 in the guest's room — behind a wall is not near,
/// the item's own cell is OnObject, issue 113).
ObjectDef? _nearWitness(
  List<ObjectDef> instances,
  Pos sp,
  String? guestRoom,
  List<RoomDef> rooms,
) => instances
    .where(
      (o) =>
          _manhattanDistance(sp, o.pos) == 1 &&
          roomOf(rooms, o.pos) == guestRoom,
    )
    .firstOrNull;

/// The instance of the kind in the guest's room; null when none.
ObjectDef? _roomWitness(
  List<ObjectDef> instances,
  String? guestRoom,
  List<RoomDef> rooms,
) => instances.where((o) => roomOf(rooms, o.pos) == guestRoom).firstOrNull;

/// The negated candidate pool: every raw predicate below is FALSE of the
/// solution, so its negation is true (issue #10). Per suspect: foreign
/// rooms, then objects. Issue 119: no victim-row card of either polarity;
/// the new negated kinds (not seated, not with a guest) join here so they
/// count against the negated cap.
List<Clue> _negatedCandidates(
  List<Suspect> suspects,
  Map<String, Pos> solution,
  List<RoomDef> rooms,
  Pos victimPos,
  List<ObjectDef> objects,
) {
  final negated = <Clue>[];
  final ids = suspects.map((s) => s.id).toList();
  for (final s in ids) {
    final sp = solution[s]!;
    final sRoom = roomOf(rooms, sp)!;
    _negatedRooms(s, sRoom, rooms, negated);
    _negatedNewKinds(ids, s, sp, rooms, objects, solution, negated);
    _negatedObjects(s, sRoom, rooms, objects, negated);
  }
  return negated;
}

/// Every room the suspect is NOT in.
void _negatedRooms(
  String s,
  String sRoom,
  List<RoomDef> rooms,
  List<Clue> negated,
) {
  for (final r in rooms) {
    if (r.id != sRoom) {
      negated.add(InRoom(suspectId: s, roomId: r.id, negated: true));
    }
  }
}

/// Every object KIND with no instance in the suspect's room (issue 113
/// type reading: negated BesideObject means the guest's room holds NONE of
/// the kind — a per-instance emit could be false of the solution when
/// another instance of the same kind stands in that room). One candidate
/// per kind, witnessed by the kind's first instance.
void _negatedObjects(
  String s,
  String sRoom,
  List<RoomDef> rooms,
  List<ObjectDef> objects,
  List<Clue> negated,
) {
  final byKind = <ObjectKind, List<ObjectDef>>{};
  for (final obj in objects) {
    byKind.putIfAbsent(obj.kind, () => []).add(obj);
  }
  for (final entry in byKind.entries) {
    if (entry.value.any((o) => roomOf(rooms, o.pos) == sRoom)) continue;
    negated.add(
      BesideObject(suspectId: s, objectId: entry.value.first.id, negated: true),
    );
  }
}

/// The picked set after each card the greedy walk admits (issue 126), no
/// solve between adds. Each entry is its own copy.
List<List<Clue>> _admittedSteps(
  List<Clue> pool,
  List<ObjectDef> objects,
  List<RoomDef> rooms,
) {
  final picked = <Clue>[];
  final steps = <List<Clue>>[];
  for (final clue in pool) {
    if (_entailedByMap(clue, picked, objects, rooms)) continue;
    if (!addWithClosure(clue, picked, objects, rooms)) continue;
    steps.add([...picked]);
  }
  return steps;
}

List<Clue>? _minimizeToChain(
  List<Clue> pool,
  int g,
  List<RoomDef> rooms,
  List<String> ids,
  Pos victimPos,
  List<ObjectDef> objects,
  DeductionTier tier,
) {
  // Plain greedy: add pool clues one by one until the set chain-solves; the
  // pruning pass afterwards removes redundancy. (The capped count cannot be
  // used to measure progress — cap hides reductions — so no smart skipping.)
  // Issue #116 / ADR 0012: the same skip the fill and negated top-up use
  // applies at this add site — a negated room card the picked set plus the
  // visible map already force (the guest's picked item-anchored cards whose
  // kinds fix his rooms, or a beside/room pair of either add order — issue
  // #118 dropped the cross-guest room-card rule) is never entered into the
  // chain, so the pair cannot ship from minimize. Pure skip: nothing
  // already picked is removed, and the walk continues down the pool for
  // other candidates.
  //
  // Issue #117 / ADR 0013: the closure skip and the item-wins displacement
  // run inside the shared add step — a forced room-level card is never
  // entered into the chain, and an arriving item card whose gate holds
  // replaces the room-level cards it forces before the solvability check
  // runs on the displaced set (count shifts flow into the window checks
  // below exactly as before).
  // Issue 126: the walk's admitted sets never need a solve per add. Record
  // the set after each admitted card, solve the fullest one (doomed
  // attempts end there), then binary-search the first solvable prefix.
  final steps = _admittedSteps(pool, objects, rooms);
  bool solvable(int at) => _chainSolvable(
    g: g,
    rooms: rooms,
    clues: steps[at],
    ids: ids,
    victimPos: victimPos,
    objects: objects,
    tier: tier,
  );
  if (steps.isEmpty || !solvable(steps.length - 1)) return null;
  var lo = 0;
  var hi = steps.length - 1;
  while (lo < hi) {
    final mid = (lo + hi) ~/ 2;
    if (solvable(mid)) {
      hi = mid;
    } else {
      lo = mid + 1;
    }
  }
  return steps[lo];
}

/// One pruning pass: dropping a clue that keeps the set chain-solvable
/// stays dropped (issue #106: the trial predicate is chain solvability, not
/// bare uniqueness).
List<Clue> _prune(
  List<Clue> picked,
  int g,
  List<RoomDef> rooms,
  List<String> ids,
  Pos victimPos,
  List<ObjectDef> objects,
  DeductionTier tier,
) {
  var kept = [...picked];
  var i = 0;
  while (i < kept.length) {
    final trial = [...kept]..removeAt(i);
    final solvable = _chainSolvable(
      g: g,
      rooms: rooms,
      clues: trial,
      ids: ids,
      victimPos: victimPos,
      objects: objects,
      tier: tier,
    );
    if (solvable) {
      kept = trial;
    } else {
      i++;
    }
  }
  return kept;
}
