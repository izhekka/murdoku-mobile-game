/// Pure domain models for Murdoku cases. No Flutter imports — this file must
/// stay testable in isolation.
library;

import 'package:murdoku/core/item_sets.dart' show ItemSetSetting, ItemSetX;

/// Row/col position on the case grid. JSON-encoded as `[row, col]`.
typedef Pos = ({int row, int col});

/// The victim marker shown on the map. Never a suspect id.
const victimId = 'V';

List<int> posToJson(Pos p) => [p.row, p.col];
Pos posFromJson(List<dynamic> json) =>
    (row: json[0] as int, col: json[1] as int);

enum Difficulty { easy, standard, hard }

extension DifficultyX on Difficulty {
  /// Board size — easy 5, standard 7 (issue #93), hard 9 (issue #98).
  /// [MurderCase.gridSize] does NOT derive from this: it reads the case's
  /// STORED grid size (issue #118), falling back to `rooms.length` for
  /// pre-#118 saves, so a save renders on its own grid.
  int get gridSize => switch (this) {
    Difficulty.easy => 5,
    Difficulty.standard => 7,
    Difficulty.hard => 9,
  };

  /// Total furniture items (issue 125): about a third of the map's cells
  /// plus a small bonus for harder levels, `round(gridSize² / 3) + level²`
  /// (level 0/1/2 = easy/standard/hard) — easy 8, standard 17, hard 31.
  int get objectCount => (gridSize * gridSize / 3).round() + index * index;

  /// Clue window per case. Hard 12–20: the issue #98 row for the 9×9 board
  /// (a 9×9 set needs more cards than the 7×7 one).
  int get minClues => switch (this) {
    Difficulty.easy => 6,
    Difficulty.standard => 9,
    Difficulty.hard => 12,
  };
  int get maxClues => switch (this) {
    Difficulty.easy => 9,
    Difficulty.standard => 15,
    Difficulty.hard => 20,
  };

  /// Negated clue variants allowed per generated case (issue #10). Standard
  /// 3 (issue #118 retune: a larger true pool keeps bare generation
  /// converging); hard 5 (issue 129: not-in-corner and not-alone cards).
  int get maxNegatedClues => switch (this) {
    Difficulty.easy => 0,
    Difficulty.standard => 3,
    Difficulty.hard => 5,
  };

  /// Furniture a guest may sit on: about a third of [objectCount].
  int get occupiableCount => (objectCount / 3).round();

  /// Furniture that blocks its cell: the rest of [objectCount]. Repeated
  /// kinds keep type-anchored item cards weak (issue #115).
  int get blockingCount => objectCount - occupiableCount;

  static Difficulty fromName(String name) =>
      Difficulty.values.firstWhere((difficulty) => difficulty.name == name);
}

/// Room-count bounds per grid size (issue #118): 5×5 cases stay at exactly
/// 4 rooms; 7×7 draws 4–5; 9×9 draws 4–6. Caps bind to the GRID size, not
/// the difficulty, so any board size reuses them unchanged.
(int, int) roomCountRange(int gridSize) => switch (gridSize) {
  5 => (4, 4),
  7 => (4, 5),
  9 => (4, 6),
  _ => throw ArgumentError('no room-count caps for grid $gridSize'),
};

enum Direction { north, south, east, west }

extension DirectionX on Direction {
  static Direction fromName(String name) =>
      Direction.values.firstWhere((direction) => direction.name == name);
}

enum ObjectKind {
  piano,
  plant,
  armor,
  chest,
  clock,
  globe,
  portrait,
  fireplace,
  table,
  chair,
  flowers,
  sofa,
  bookshelf,
  lamp,

  // Issue 137: the four cozy-pack kinds — appended AFTER lamp so the
  // current 14-element prefix of `ObjectKind.values` stays stable (the
  // generator's rng draw order and the easy/standard pins depend on it).
  bed,
  mirror,
  wardrobe,
  candelabrum,
}

extension ObjectKindX on ObjectKind {
  /// Kinds whose adjacent copies stand as one joined run (issue 125): the
  /// generator places them side by side in one room and the board draws a
  /// line through each run.
  bool get canGroup => switch (this) {
    ObjectKind.table ||
    ObjectKind.bookshelf ||
    ObjectKind.sofa ||
    ObjectKind.plant => true,
    _ => false,
  };

  static ObjectKind fromName(String name) =>
      ObjectKind.values.firstWhere((k) => k.name == name);
}

class Suspect {
  const Suspect({required this.id, required this.name, this.poolIndex = -1});

  final String id; // "s0", "s1", ...
  final String name;
  final int poolIndex; // index into the localized name pools; -1 = use name

  @override
  bool operator ==(Object other) =>
      other is Suspect &&
      other.id == id &&
      other.name == name &&
      other.poolIndex == poolIndex;

  @override
  int get hashCode => Object.hash(id, name, poolIndex);

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'poolIndex': poolIndex,
  };

  factory Suspect.fromJson(Map<String, Object?> json) => Suspect(
    id: json['id'] as String,
    name: json['name'] as String,
    poolIndex: json['poolIndex'] as int? ?? -1,
  );
}

class RoomDef {
  const RoomDef({
    required this.id,
    required this.name,
    required this.cells,
    this.poolIndex = -1,
  });

  final String id; // "r0", "r1", ...
  final String name;
  final List<Pos> cells; // orthogonally contiguous, disjoint
  final int poolIndex; // index into the localized room pools; -1 = use name

  /// The cells as a set, built once per instance (the constructor stays
  /// const, so the set cannot be a field): [contains] runs inside the room
  /// lookup on every clue evaluation of every solve, and the linear scan of
  /// the cell list was a large share of a 9×9 attempt (issue #98).
  static final _cellSets = Expando<Set<Pos>>();

  bool contains(Pos p) => (_cellSets[this] ??= Set.of(cells)).contains(p);

  @override
  bool operator ==(Object other) =>
      other is RoomDef &&
      other.id == id &&
      other.name == name &&
      other.poolIndex == poolIndex &&
      _listsEqual(other.cells, cells);

  @override
  int get hashCode => Object.hash(id, name, poolIndex, Object.hashAll(cells));

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'cells': cells.map(posToJson).toList(),
    'poolIndex': poolIndex,
  };

  factory RoomDef.fromJson(Map<String, Object?> json) => RoomDef(
    id: json['id'] as String,
    name: json['name'] as String,
    cells: (json['cells'] as List).map((c) => posFromJson(c as List)).toList(),
    poolIndex: json['poolIndex'] as int? ?? -1,
  );
}

/// Kinds a guest may share a cell with (chairs, sofas). Everything else
/// blocks the cell.
const Set<ObjectKind> occupiableKinds = {ObjectKind.chair, ObjectKind.sofa};

/// Every blocking kind has a game-icons.net sprite
/// (tool/build_item_icons.sh -> `assets/items/<kind>.png`).
const Set<ObjectKind> spriteBackedBlockingKinds = {
  ObjectKind.table,
  ObjectKind.flowers,
  ObjectKind.bookshelf,
  ObjectKind.lamp,
  ObjectKind.plant,
  ObjectKind.chest,
  ObjectKind.clock,
  ObjectKind.portrait,
  ObjectKind.fireplace,
  ObjectKind.globe,
  ObjectKind.armor,
  ObjectKind.piano,

  // Issue 137: the cozy-set substitutes block like the rest.
  ObjectKind.bed,
  ObjectKind.mirror,
  ObjectKind.wardrobe,
  ObjectKind.candelabrum,
};

/// List form for deterministic shuffling in the factory.
List<ObjectKind> get occupiableKindsList => occupiableKinds.toList();

bool kindOccupiable(ObjectKind kind) => occupiableKinds.contains(kind);

class ObjectDef {
  const ObjectDef({
    required this.id,
    required this.kind,
    required this.pos,
    this.occupiable = false,
  });

  final String id; // "o0", ...
  final ObjectKind kind;
  final Pos pos;
  final bool occupiable; // a guest may share this cell

  @override
  bool operator ==(Object other) =>
      other is ObjectDef &&
      other.id == id &&
      other.kind == kind &&
      other.pos == pos &&
      other.occupiable == occupiable;

  @override
  int get hashCode => Object.hash(id, kind, pos, occupiable);

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'pos': posToJson(pos),
    'occupiable': occupiable,
  };

  factory ObjectDef.fromJson(Map<String, Object?> json) => ObjectDef(
    id: json['id'] as String,
    kind: ObjectKindX.fromName(json['kind'] as String),
    pos: posFromJson(json['pos'] as List),
    occupiable: json['occupiable'] as bool? ?? false,
  );
}

/// Returns the id of the room containing [p], or null when [p] is in no room.
String? roomOf(List<RoomDef> rooms, Pos p) {
  for (final room in rooms) {
    if (room.contains(p)) return room.id;
  }
  return null;
}

/// True when [p] is a corner of its room (issue 129): two room-boundary
/// sides meet there, one vertical and one horizontal. A side is a boundary
/// when it lies on the grid edge or faces a cell of another room.
bool isRoomCorner(List<RoomDef> rooms, Pos p) {
  final room = roomOf(rooms, p);
  bool wall(int dRow, int dCol) =>
      roomOf(rooms, (row: p.row + dRow, col: p.col + dCol)) != room;
  return (wall(-1, 0) || wall(1, 0)) && (wall(0, -1) || wall(0, 1));
}

/// Base class for every clue. A clue is a *rule*: it must hold for the
/// unique solution. [suspectId] is the guest the clue card is attached to;
/// [negated] inverts the predicate.
sealed class Clue {
  const Clue({required this.suspectId, required this.negated});

  final String suspectId;
  final bool negated;

  String get typeName;

  /// The target of the target-bearing kinds (SameRow, SameCol,
  /// DirectionClue, Beside, SameRoomAs); null elsewhere. Their `targetId`
  /// fields override this getter.
  String? get targetId => null;

  Map<String, Object?> toJson() => {
    'type': typeName,
    'suspectId': suspectId,
    'negated': negated,
  };
}

class InRoom extends Clue {
  const InRoom({
    required super.suspectId,
    required this.roomId,
    required super.negated,
  });

  final String roomId;

  @override
  String get typeName => 'inRoom';

  @override
  bool operator ==(Object other) =>
      other is InRoom &&
      other.suspectId == suspectId &&
      other.negated == negated &&
      other.roomId == roomId;

  @override
  int get hashCode => Object.hash(InRoom, suspectId, negated, roomId);

  @override
  Map<String, Object?> toJson() => {...super.toJson(), 'roomId': roomId};
}

/// [targetId] may be a suspect id or [victimId].
class SameRow extends Clue {
  const SameRow({
    required super.suspectId,
    required this.targetId,
    required super.negated,
  });

  @override
  final String targetId;

  @override
  String get typeName => 'sameRow';

  @override
  bool operator ==(Object other) =>
      other is SameRow &&
      other.suspectId == suspectId &&
      other.negated == negated &&
      other.targetId == targetId;

  @override
  int get hashCode => Object.hash(SameRow, suspectId, negated, targetId);

  @override
  Map<String, Object?> toJson() => {...super.toJson(), 'targetId': targetId};
}

/// [targetId] may be a suspect id or [victimId].
class SameCol extends Clue {
  const SameCol({
    required super.suspectId,
    required this.targetId,
    required super.negated,
  });

  @override
  final String targetId;

  @override
  String get typeName => 'sameCol';

  @override
  bool operator ==(Object other) =>
      other is SameCol &&
      other.suspectId == suspectId &&
      other.negated == negated &&
      other.targetId == targetId;

  @override
  int get hashCode => Object.hash(SameCol, suspectId, negated, targetId);

  @override
  Map<String, Object?> toJson() => {...super.toJson(), 'targetId': targetId};
}

/// Strict half-map relation: e.g. `north` means strictly smaller row.
class DirectionClue extends Clue {
  const DirectionClue({
    required super.suspectId,
    required this.targetId,
    required this.direction,
    required super.negated,
  });

  @override
  final String targetId;
  final Direction direction;

  @override
  String get typeName => 'direction';

  @override
  bool operator ==(Object other) =>
      other is DirectionClue &&
      other.suspectId == suspectId &&
      other.negated == negated &&
      other.targetId == targetId &&
      other.direction == direction;

  @override
  int get hashCode =>
      Object.hash(DirectionClue, suspectId, negated, targetId, direction);

  @override
  Map<String, Object?> toJson() => {
    ...super.toJson(),
    'targetId': targetId,
    'direction': direction.name,
  };
}

/// Manhattan distance exactly 1 (diagonal does not count).
class Beside extends Clue {
  const Beside({
    required super.suspectId,
    required this.targetId,
    required super.negated,
  });

  @override
  final String targetId;

  @override
  String get typeName => 'beside';

  @override
  bool operator ==(Object other) =>
      other is Beside &&
      other.suspectId == suspectId &&
      other.negated == negated &&
      other.targetId == targetId;

  @override
  int get hashCode => Object.hash(Beside, suspectId, negated, targetId);

  @override
  Map<String, Object?> toJson() => {...super.toJson(), 'targetId': targetId};
}

class BesideObject extends Clue {
  const BesideObject({
    required super.suspectId,
    required this.objectId,
    required super.negated,
  });

  final String objectId;

  @override
  String get typeName => 'besideObject';

  @override
  bool operator ==(Object other) =>
      other is BesideObject &&
      other.suspectId == suspectId &&
      other.negated == negated &&
      other.objectId == objectId;

  @override
  int get hashCode => Object.hash(BesideObject, suspectId, negated, objectId);

  @override
  Map<String, Object?> toJson() => {...super.toJson(), 'objectId': objectId};
}

/// The guest's cell IS the item's cell. Only seats (chairs, sofas) can hold
/// a guest, so the generator emits the kind for occupiable items only.
class OnObject extends Clue {
  const OnObject({
    required super.suspectId,
    required this.objectId,
    required super.negated,
  });

  final String objectId;

  @override
  String get typeName => 'onObject';

  @override
  bool operator ==(Object other) =>
      other is OnObject &&
      other.suspectId == suspectId &&
      other.negated == negated &&
      other.objectId == objectId;

  @override
  int get hashCode => Object.hash(OnObject, suspectId, negated, objectId);

  @override
  Map<String, Object?> toJson() => {...super.toJson(), 'objectId': objectId};
}

/// The guest's cell is the item's cell or an orthogonally adjacent cell
/// (Manhattan distance <= 1).
class NearObject extends Clue {
  const NearObject({
    required super.suspectId,
    required this.objectId,
    required super.negated,
  });

  final String objectId;

  @override
  String get typeName => 'nearObject';

  @override
  bool operator ==(Object other) =>
      other is NearObject &&
      other.suspectId == suspectId &&
      other.negated == negated &&
      other.objectId == objectId;

  @override
  int get hashCode => Object.hash(NearObject, suspectId, negated, objectId);

  @override
  Map<String, Object?> toJson() => {...super.toJson(), 'objectId': objectId};
}

/// [NearObject] for the card's guest AND no other guest within distance 1
/// of the item. It constrains the guests it does NOT name, so it is sound
/// only on a complete placement — the solver evaluates it only there (its
/// clue mask covers every suspect) and the negated form never ships.
class SoleNearObject extends Clue {
  const SoleNearObject({
    required super.suspectId,
    required this.objectId,
    required super.negated,
  });

  final String objectId;

  @override
  String get typeName => 'soleNearObject';

  @override
  bool operator ==(Object other) =>
      other is SoleNearObject &&
      other.suspectId == suspectId &&
      other.negated == negated &&
      other.objectId == objectId;

  @override
  int get hashCode => Object.hash(SoleNearObject, suspectId, negated, objectId);

  @override
  Map<String, Object?> toJson() => {...super.toJson(), 'objectId': objectId};
}

/// Same room as another guest ([targetId] is a guest, never [victimId]).
/// Narrows no possible rooms (issue 119): it relates two guests, not a
/// guest to a named room.
class SameRoomAs extends Clue {
  const SameRoomAs({
    required super.suspectId,
    required this.targetId,
    required super.negated,
  });

  @override
  final String targetId;

  @override
  String get typeName => 'sameRoomAs';

  @override
  bool operator ==(Object other) =>
      other is SameRoomAs &&
      other.suspectId == suspectId &&
      other.negated == negated &&
      other.targetId == targetId;

  @override
  int get hashCode => Object.hash(SameRoomAs, suspectId, negated, targetId);

  @override
  Map<String, Object?> toJson() => {...super.toJson(), 'targetId': targetId};
}

/// On an occupiable cell (chair or sofa). The generator ships the negated
/// form only ("didn't sit", issue 119).
class Seated extends Clue {
  const Seated({required super.suspectId, required super.negated});

  @override
  String get typeName => 'seated';

  @override
  bool operator ==(Object other) =>
      other is Seated &&
      other.suspectId == suspectId &&
      other.negated == negated;

  @override
  int get hashCode => Object.hash(Seated, suspectId, negated);
}

/// In row or column [index] (zero-based; [isCol] picks the axis). The
/// generator ships the positive form only (issue 119).
class InLine extends Clue {
  const InLine({
    required super.suspectId,
    required this.index,
    required this.isCol,
    required super.negated,
  });

  final int index;
  final bool isCol;

  @override
  String get typeName => 'inLine';

  @override
  bool operator ==(Object other) =>
      other is InLine &&
      other.suspectId == suspectId &&
      other.negated == negated &&
      other.index == index &&
      other.isCol == isCol;

  @override
  int get hashCode => Object.hash(InLine, suspectId, negated, index, isCol);

  @override
  Map<String, Object?> toJson() => {
    ...super.toJson(),
    'index': index,
    'isCol': isCol,
  };
}

/// The guest stands in a corner of its room (issue 129, [isRoomCorner]).
class InCorner extends Clue {
  const InCorner({required super.suspectId, required super.negated});

  @override
  String get typeName => 'inCorner';

  @override
  bool operator ==(Object other) =>
      other is InCorner &&
      other.suspectId == suspectId &&
      other.negated == negated;

  @override
  int get hashCode => Object.hash(InCorner, suspectId, negated);
}

/// No other guest stands in the guest's room (issue 129). The victim is not
/// a guest, so it never counts. Like [SoleNearObject] it constrains guests
/// it does not name, so the solver evaluates it on a complete placement.
class AloneInRoom extends Clue {
  const AloneInRoom({required super.suspectId, required super.negated});

  @override
  String get typeName => 'aloneInRoom';

  @override
  bool operator ==(Object other) =>
      other is AloneInRoom &&
      other.suspectId == suspectId &&
      other.negated == negated;

  @override
  int get hashCode => Object.hash(AloneInRoom, suspectId, negated);
}

/// Clue builders keyed by the persisted `type` discriminant: one entry per
/// [Clue] subtype, each reading its own fields from the clue JSON.
final _clueBuilders = <String, Clue Function(Map<String, Object?> json)>{
  'inRoom': (json) => InRoom(
    suspectId: json['suspectId'] as String,
    roomId: json['roomId'] as String,
    negated: json['negated'] as bool,
  ),
  'sameRow': (json) => SameRow(
    suspectId: json['suspectId'] as String,
    targetId: json['targetId'] as String,
    negated: json['negated'] as bool,
  ),
  'sameCol': (json) => SameCol(
    suspectId: json['suspectId'] as String,
    targetId: json['targetId'] as String,
    negated: json['negated'] as bool,
  ),
  'direction': (json) => DirectionClue(
    suspectId: json['suspectId'] as String,
    targetId: json['targetId'] as String,
    direction: DirectionX.fromName(json['direction'] as String),
    negated: json['negated'] as bool,
  ),
  'beside': (json) => Beside(
    suspectId: json['suspectId'] as String,
    targetId: json['targetId'] as String,
    negated: json['negated'] as bool,
  ),
  'besideObject': (json) => BesideObject(
    suspectId: json['suspectId'] as String,
    objectId: json['objectId'] as String,
    negated: json['negated'] as bool,
  ),
  'onObject': (json) => OnObject(
    suspectId: json['suspectId'] as String,
    objectId: json['objectId'] as String,
    negated: json['negated'] as bool,
  ),
  'nearObject': (json) => NearObject(
    suspectId: json['suspectId'] as String,
    objectId: json['objectId'] as String,
    negated: json['negated'] as bool,
  ),
  'soleNearObject': (json) => SoleNearObject(
    suspectId: json['suspectId'] as String,
    objectId: json['objectId'] as String,
    negated: json['negated'] as bool,
  ),
  'sameRoomAs': (json) => SameRoomAs(
    suspectId: json['suspectId'] as String,
    targetId: json['targetId'] as String,
    negated: json['negated'] as bool,
  ),
  'seated': (json) => Seated(
    suspectId: json['suspectId'] as String,
    negated: json['negated'] as bool,
  ),
  'inLine': (json) => InLine(
    suspectId: json['suspectId'] as String,
    index: json['index'] as int,
    isCol: json['isCol'] as bool,
    negated: json['negated'] as bool,
  ),
  'inCorner': (json) => InCorner(
    suspectId: json['suspectId'] as String,
    negated: json['negated'] as bool,
  ),
  'aloneInRoom': (json) => AloneInRoom(
    suspectId: json['suspectId'] as String,
    negated: json['negated'] as bool,
  ),
};

Clue _clueFromJson(Map<String, Object?> json) {
  final builder = _clueBuilders[json['type'] as String];
  if (builder == null) {
    throw FormatException('unknown clue type: ${json['type']}');
  }
  return builder(json);
}

/// A fully generated murder case. [solution] is the complete truth: the
/// unique placement satisfying rows/columns/rooms and every clue.
class MurderCase {
  const MurderCase({
    required this.seed,
    required this.difficulty,
    required this.rooms,
    required this.objects,
    required this.suspects,
    required this.victimPos,
    required this.murdererId,
    required this.clues,
    required this.solution,
    this.itemSet = ItemSetSetting.classic,
    int? gridSize,
  }) : storedGridSize = gridSize ?? _deriveFromRooms;

  /// Sentinel for hand-built cases: derive the board size from
  /// `rooms.length` so pre-#118 construction sites keep their meaning.
  static const int _deriveFromRooms = -1;

  final int seed;
  final Difficulty difficulty;
  final List<RoomDef> rooms;
  final List<ObjectDef> objects;
  final List<Suspect> suspects; // length == gridSize; rooms.length == count

  final Pos victimPos;
  final String murdererId;
  final List<Clue> clues;
  final Map<String, Pos> solution; // suspectId -> pos

  /// The item-art set the case was generated with (issue 137): every render
  /// site (board, legend, history) draws the case's own set, whatever the
  /// global setting says now. Legacy payloads default to classic.
  final ItemSetSetting itemSet;

  /// Stored board size (issue #118). Room count no longer implies it: a
  /// 7×7 case may carry 4–5 rooms. Pre-#118 saves and hand-built cases
  /// derive it from `rooms.length`.
  final int storedGridSize;

  /// The effective board size: the stored grid size, or `rooms.length`
  /// when the case predates the stored field. For generator output this
  /// always equals `suspects.length` (one suspect per row).
  int get gridSize =>
      storedGridSize == _deriveFromRooms ? rooms.length : storedGridSize;

  /// The room rule derives from the case shape, no migration needed
  /// (issue #118): `rooms.length == gridSize` identifies a LEGACY case —
  /// the old one-guest-per-room constraints apply; a smaller room count
  /// means the NEW constraints (the victim's room holds exactly one guest).
  bool get legacyRoomRule => rooms.length == gridSize;

  /// The stored room rule (issue #118) and copyWith: the grid size joins
  /// the guarded parameters.
  MurderCase copyWith({
    int? seed,
    Difficulty? difficulty,
    List<RoomDef>? rooms,
    List<ObjectDef>? objects,
    List<Suspect>? suspects,
    Pos? victimPos,
    String? murdererId,
    List<Clue>? clues,
    Map<String, Pos>? solution,
    int? gridSize,
  }) => _withGuests(
    seed ?? this.seed,
    difficulty ?? this.difficulty,
    rooms ?? this.rooms,
    objects ?? this.objects,
    suspects: suspects,
    victimPos: victimPos,
    murdererId: murdererId,
    clues: clues,
    solution: solution,
    gridSize: gridSize,
  );

  /// copyWith chain hop 1 of 3: resolves the guest-list decisions, then
  /// hands the rest on.
  MurderCase _withGuests(
    int seed,
    Difficulty difficulty,
    List<RoomDef> rooms,
    List<ObjectDef> objects, {
    List<Suspect>? suspects,
    Pos? victimPos,
    String? murdererId,
    List<Clue>? clues,
    Map<String, Pos>? solution,
    int? gridSize,
  }) => _withVictim(
    seed,
    difficulty,
    rooms,
    objects,
    suspects ?? this.suspects,
    victimPos: victimPos ?? this.victimPos,
    murdererId: murdererId ?? this.murdererId,
    clues: clues,
    solution: solution,
    gridSize: gridSize,
  );

  /// copyWith chain hop 2 of 3 resolves the victim pair; hop 3 (below)
  /// resolves the card and solution maps. Splitting the nullable fallbacks
  /// across hops keeps every member's decision count inside the CRAP budget
  /// without changing the public signature or semantics (issue 35; the grid
  /// size joined for issue #118).
  MurderCase _withVictim(
    int seed,
    Difficulty difficulty,
    List<RoomDef> rooms,
    List<ObjectDef> objects,
    List<Suspect> suspects, {
    required Pos victimPos,
    required String murdererId,
    List<Clue>? clues,
    Map<String, Pos>? solution,
    int? gridSize,
  }) => _withClues(
    seed,
    difficulty,
    rooms,
    objects,
    suspects,
    victimPos: victimPos,
    murdererId: murdererId,
    clues: clues,
    solution: solution,
    gridSize: gridSize,
  );

  /// copyWith chain hop 3 of 3: resolves the clue and solution maps, plus
  /// the stored grid size (issue #118).
  MurderCase _withClues(
    int seed,
    Difficulty difficulty,
    List<RoomDef> rooms,
    List<ObjectDef> objects,
    List<Suspect> suspects, {
    required Pos victimPos,
    required String murdererId,
    List<Clue>? clues,
    Map<String, Pos>? solution,
    int? gridSize,
  }) => MurderCase(
    seed: seed,
    difficulty: difficulty,
    rooms: rooms,
    objects: objects,
    suspects: suspects,
    victimPos: victimPos,
    murdererId: murdererId,
    clues: clues ?? this.clues,
    solution: solution ?? this.solution,
    gridSize: gridSize ?? storedGridSize,
  );

  @override
  bool operator ==(Object other) {
    if (other is! MurderCase) return false;
    return _allEqual([
      other.seed == seed,
      other.difficulty == difficulty,
      other.gridSize == gridSize,
      _listsEqual(other.rooms, rooms),
      _listsEqual(other.objects, objects),
      _listsEqual(other.suspects, suspects),
      other.victimPos == victimPos,
      other.murdererId == murdererId,
      other.itemSet == itemSet,
      _listsEqual(other.clues, clues),
      _mapsEqual(other.solution, solution),
    ]);
  }

  @override
  int get hashCode => Object.hash(
    seed,
    difficulty,
    gridSize,
    Object.hashAll(rooms),
    Object.hashAll(objects),
    Object.hashAll(suspects),
    victimPos,
    murdererId,
    itemSet,
    Object.hashAll(clues),
    Object.hashAllUnordered(
      solution.entries.map((e) => Object.hash(e.key, e.value)).toList(),
    ),
  );

  Map<String, Object?> toJson() => {
    'seed': seed,
    'difficulty': difficulty.name,
    'gridSize': gridSize,
    'rooms': rooms.map((r) => r.toJson()).toList(),
    'objects': objects.map((o) => o.toJson()).toList(),
    'suspects': suspects.map((s) => s.toJson()).toList(),
    'victimPos': posToJson(victimPos),
    'murdererId': murdererId,
    'itemSet': itemSet.name,
    'clues': clues.map((c) => c.toJson()).toList(),
    'solution': solution.map((k, v) => MapEntry(k, posToJson(v))),
  };

  factory MurderCase.fromJson(Map<String, Object?> json) => MurderCase(
    seed: json['seed'] as int,
    difficulty: DifficultyX.fromName(json['difficulty'] as String),
    gridSize: json['gridSize'] as int? ?? _deriveFromRooms,
    rooms: (json['rooms'] as List)
        .map((r) => RoomDef.fromJson(r as Map<String, Object?>))
        .toList(),
    objects: (json['objects'] as List)
        .map((o) => ObjectDef.fromJson(o as Map<String, Object?>))
        .toList(),
    suspects: (json['suspects'] as List)
        .map((s) => Suspect.fromJson(s as Map<String, Object?>))
        .toList(),
    victimPos: posFromJson(json['victimPos'] as List),
    murdererId: json['murdererId'] as String,
    // Legacy saves predate the field (issue 137): absent or unknown names
    // degrade to classic, never throw.
    itemSet: ItemSetX.fromName(json['itemSet'] as String?),
    clues: (json['clues'] as List)
        .map((c) => _clueFromJson(c as Map<String, Object?>))
        .toList(),
    solution: (json['solution'] as Map<String, Object?>).map(
      (k, v) => MapEntry(k, posFromJson(v as List)),
    ),
  );
}

/// Persisted mid-game board state (what the player has done so far).
class BoardSnapshot {
  const BoardSnapshot({
    required this.placed,
    required this.xMarks,
    required this.elapsed,
    required this.hintsUsed,
    required this.wrongAccusations,
    this.eliminatedSuspects = const {},
    this.notes = const {},
  });

  final Map<String, Pos> placed; // suspectId -> pos
  final Set<Pos> xMarks;
  final Duration elapsed;
  final int hintsUsed;
  final int wrongAccusations;
  final Set<String> eliminatedSuspects; // Hint B exclusions
  final Map<String, Set<Pos>> notes; // Notes mode: guest id -> marked cells

  @override
  bool operator ==(Object other) {
    if (other is! BoardSnapshot) return false;
    return _allEqual([
      _mapsEqual(other.placed, placed),
      _setsEqual(other.xMarks, xMarks),
      other.elapsed == elapsed,
      other.hintsUsed == hintsUsed,
      other.wrongAccusations == wrongAccusations,
      _setsEqual(other.eliminatedSuspects, eliminatedSuspects),
      _notesEqual(other.notes, notes),
    ]);
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(
      placed.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    Object.hashAllUnordered(xMarks),
    elapsed,
    hintsUsed,
    wrongAccusations,
    Object.hashAllUnordered(eliminatedSuspects),
    // Empty-set entries are ignored, mirroring _notesEqual: they compare
    // as absent, so they must not split the hash (review, issue 131).
    Object.hashAllUnordered([
      for (final e in notes.entries)
        if (e.value.isNotEmpty)
          Object.hash(e.key, Object.hashAllUnordered(e.value)),
    ]),
  );

  Map<String, Object?> toJson() => {
    'placed': placed.map((k, v) => MapEntry(k, posToJson(v))),
    'xMarks': xMarks.map(posToJson).toList(),
    'elapsedSeconds': elapsed.inSeconds,
    'hintsUsed': hintsUsed,
    'wrongAccusations': wrongAccusations,
    'eliminatedSuspects': eliminatedSuspects.toList(),
    'notes': {
      for (final e in notes.entries)
        e.key: [for (final pos in e.value) posToJson(pos)],
    },
  };

  factory BoardSnapshot.fromJson(Map<String, Object?> json) => BoardSnapshot(
    placed: (json['placed'] as Map<String, Object?>).map(
      (k, v) => MapEntry(k, posFromJson(v as List)),
    ),
    xMarks: (json['xMarks'] as List).map((v) => posFromJson(v as List)).toSet(),
    elapsed: Duration(seconds: json['elapsedSeconds'] as int),
    hintsUsed: json['hintsUsed'] as int,
    wrongAccusations: json['wrongAccusations'] as int,
    eliminatedSuspects: (json['eliminatedSuspects'] as List? ?? [])
        .cast<String>()
        .toSet(),
    notes: {
      for (final e
          in (json['notes'] as Map<String, Object?>? ?? const {}).entries)
        e.key: (e.value as List).map((v) => posFromJson(v as List)).toSet(),
    },
  );
}

/// Deep notes-map equality (issue 131): Dart sets compare by identity, so
/// each guest's mark set compares via [_setsEqual].
bool _notesEqual(Map<String, Set<Pos>> a, Map<String, Set<Pos>> b) {
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    if (!_setsEqual(b[entry.key] ?? const {}, entry.value)) return false;
  }
  return true;
}

/// True when every field-equality check in [checks] holds. The `==` helpers
/// build their per-field comparisons eagerly: each check is a pure predicate,
/// so evaluating all of them is observably identical to the old short-circuit
/// `&&` chain (issue 35).
bool _allEqual(List<bool> checks) {
  for (final check in checks) {
    if (!check) return false;
  }
  return true;
}

bool _setsEqual<T>(Set<T> a, Set<T> b) =>
    a.length == b.length && a.containsAll(b);

bool _listsEqual<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _mapsEqual<K, V>(Map<K, V> a, Map<K, V> b) {
  if (a.length != b.length) return false;
  for (final key in a.keys) {
    if (b[key] != a[key]) return false;
  }
  return true;
}
