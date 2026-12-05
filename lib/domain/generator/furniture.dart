import 'dart:math';

import 'package:murdoku/core/item_sets.dart';
import 'package:murdoku/domain/models.dart';

/// Issue 128 / ADR 0019: kinds each room name draws from. Names missing here
/// fall back to any kind.
const roomThemes = <String, Set<ObjectKind>>{
  'Hall': {
    ObjectKind.armor,
    ObjectKind.portrait,
    ObjectKind.clock,
    ObjectKind.plant,
  },
  'Library': {
    ObjectKind.bookshelf,
    ObjectKind.globe,
    ObjectKind.lamp,
    ObjectKind.fireplace,
  },
  'Kitchen': {
    ObjectKind.table,
    ObjectKind.chest,
    ObjectKind.clock,
    ObjectKind.flowers,
  },
  'Cellar': {ObjectKind.chest, ObjectKind.armor, ObjectKind.lamp},
  'Study': {
    ObjectKind.bookshelf,
    ObjectKind.globe,
    ObjectKind.lamp,
    ObjectKind.clock,
    ObjectKind.fireplace,
  },
  'Ballroom': {
    ObjectKind.piano,
    ObjectKind.plant,
    ObjectKind.flowers,
    ObjectKind.portrait,
  },
  'Conservatory': {ObjectKind.plant, ObjectKind.flowers, ObjectKind.table},
  'Parlor': {
    ObjectKind.fireplace,
    ObjectKind.portrait,
    ObjectKind.clock,
    ObjectKind.lamp,
    ObjectKind.flowers,
  },
  'Gallery': {ObjectKind.portrait, ObjectKind.armor, ObjectKind.plant},
  'Foyer': {ObjectKind.plant, ObjectKind.portrait, ObjectKind.clock},
  'Observatory': {ObjectKind.globe, ObjectKind.clock, ObjectKind.lamp},
};

/// Largest share of a room's cells that items may cover.
const _maxFill = 0.65;

/// Fewest free cells a row or column keeps after blocking items.
const _minFreeLine = 3;

/// Places the difficulty's furniture (issues 119, 125, 128): few kinds, each
/// spread over 2-3 rooms (groupable kinds in one room when they fit), blocking
/// items hugging walls or their own kind, tables seated, rooms themed, and
/// every row, column and room left walkable. Returns null when a kind cannot
/// be placed or every kind stands in the victim's room (issue #93) — the
/// caller drops the attempt. Draws kinds from the case's item set (issue
/// 137); the classic list consumes rng identically to the pre-change
/// enum-order path, so the pins hold untouched.
List<ObjectDef>? buildFurniture(
  Difficulty difficulty,
  List<RoomDef> rooms,
  Map<String, Pos> solution,
  Pos victimPos,
  Random rng, {
  ItemSetSetting itemSet = ItemSetSetting.classic,
}) {
  final board = _FurnitureBoard(
    difficulty.gridSize,
    rooms,
    solution.values.toSet(),
    victimPos,
  );
  final steps = _steps(difficulty, rng, itemSetInfo(itemSet).kinds);
  if (!steps.every((t) => _placeKind(board, t.$1, t.$2, t.$3, rng))) {
    return null;
  }
  return _hasKindOutside(board.objects, rooms, victimPos)
      ? board.objects
      : null;
}

/// The placement steps (kind, copies, seat): tables first, then the seats (so
/// each table finds free neighbours), then the remaining blocking kinds.
List<(ObjectKind, int, bool)> _steps(
  Difficulty difficulty,
  Random rng,
  List<ObjectKind> setKinds,
) {
  final seatKinds = occupiableKindsList..shuffle(rng);
  final blockingKinds =
      setKinds
          .where(
            (k) => !kindOccupiable(k) && spriteBackedBlockingKinds.contains(k),
          )
          .toList()
        ..shuffle(rng);
  final kinds = blockingKinds.sublist(0, _blockingKindCount(difficulty, rng));
  final blocking = _split(kinds, difficulty.blockingCount);
  final seats = _split(seatKinds, difficulty.occupiableCount);
  return [
    for (final e in blocking.where((e) => e.$1 == ObjectKind.table))
      (e.$1, e.$2, false),
    for (final e in seats) (e.$1, e.$2, true),
    for (final e in blocking.where((e) => e.$1 != ObjectKind.table))
      (e.$1, e.$2, false),
  ];
}

/// Issue 119 board shape: blocking kinds per difficulty.
int _blockingKindCount(Difficulty difficulty, Random rng) =>
    switch (difficulty) {
      Difficulty.easy => 3,
      Difficulty.standard => 3 + rng.nextInt(2),
      Difficulty.hard => 3 + rng.nextInt(2),
    };

/// Splits [total] copies over [kinds] as evenly as possible (earlier kinds
/// take the remainder).
List<(ObjectKind, int)> _split(List<ObjectKind> kinds, int total) => [
  for (var i = 0; i < kinds.length; i++)
    (kinds[i], total ~/ kinds.length + (i < total % kinds.length ? 1 : 0)),
];

/// True when some item stands outside the victim's room (item cards for the
/// victim room's kinds stay banned, issue #93).
bool _hasKindOutside(
  List<ObjectDef> objects,
  List<RoomDef> rooms,
  Pos victimPos,
) {
  final victimRoom = roomOf(rooms, victimPos);
  return objects.any((o) => roomOf(rooms, o.pos) != victimRoom);
}

/// Places all [count] copies of [kind]. Copies go to 2-3 home rooms (themed
/// rooms first); a groupable blocking kind fills one room that fits it.
bool _placeKind(
  _FurnitureBoard board,
  ObjectKind kind,
  int count,
  bool seat,
  Random rng,
) {
  final rooms = _roomOrder(board, kind, count, seat, rng);
  final grouped = !seat && kind.canGroup;
  final spread = grouped ? 1 : _spreadOf(count, rooms.length, rng);
  final home = rooms.take(spread).toList();
  final rest = rooms.skip(home.length);
  return List.generate(count, (_) {
    if (!grouped) home.sort((a, c) => board.fill(a).compareTo(board.fill(c)));
    return _placeCopy(board, kind, seat, [...home, ...rest], rng);
  }).every((ok) => ok);
}

/// One copy: beside a table when it is a seat that fits there, else the best
/// cell of the first of [rooms] that takes it.
bool _placeCopy(
  _FurnitureBoard board,
  ObjectKind kind,
  bool seat,
  List<RoomDef> rooms,
  Random rng,
) =>
    (seat && _seatAtTable(board, kind, rng)) ||
    rooms.any((r) => _putBest(board, r, kind, seat, rng));

/// Home rooms for [count] copies: 2-3, never every room, at least one.
int _spreadOf(int count, int roomCount, Random rng) =>
    max(1, min(count, min(2 + rng.nextInt(2), roomCount - 1)));

/// Rooms in the order a kind tries them: themed first, and for a groupable
/// blocking kind the rooms that can hold every copy before the rest.
List<RoomDef> _roomOrder(
  _FurnitureBoard board,
  ObjectKind kind,
  int count,
  bool seat,
  Random rng,
) {
  final rooms = [...board.rooms]..shuffle(rng);
  rooms.sort((a, c) => _themed(c, kind) - _themed(a, kind));
  if (!seat && kind.canGroup) {
    rooms.sort((a, c) => _fits(board, c, count) - _fits(board, a, count));
  }
  return rooms;
}

int _fits(_FurnitureBoard board, RoomDef r, int n) => board.room(r, n) ? 1 : 0;

int _themed(RoomDef room, ObjectKind kind) =>
    roomThemes[room.name]?.contains(kind) ?? false ? 1 : 0;

/// Seats a table that has fewer than two seats; false when none can take one.
bool _seatAtTable(_FurnitureBoard board, ObjectKind kind, Random rng) {
  final tables = board.objects.where((o) => o.kind == ObjectKind.table).toList()
    ..shuffle(rng);
  tables.sort((x, y) => board.seatsAt(x.pos) - board.seatsAt(y.pos));
  for (final t in tables) {
    if (board.seatsAt(t.pos) >= 2) continue;
    for (final cell in board.neighbours(t.pos)) {
      if (board.canSeat(cell)) {
        board.add(kind, cell, true);
        return true;
      }
    }
  }
  return false;
}

/// Puts one copy on the best cell of [room]: next to its own kind first,
/// then on an edge. False when no cell qualifies. A cell that cannot
/// outscore the best so far is never tested (a tie keeps the earlier cell,
/// like the reduce it replaces): the test ends in a room walk, and testing
/// every cell of the room per copy was a fifth of a 9×9 attempt (issue #98).
bool _putBest(
  _FurnitureBoard board,
  RoomDef room,
  ObjectKind kind,
  bool seat,
  Random rng,
) {
  final cells = [...room.cells]..shuffle(rng);
  Pos? best;
  var bestScore = -1;
  for (final cell in cells) {
    final score = board.score(cell, kind);
    if (score <= bestScore) continue;
    if (board.fits(cell, kind, seat)) {
      best = cell;
      bestScore = score;
    }
  }
  if (best == null) return false;
  board.add(kind, best, seat);
  return true;
}

/// Mutable placement state for one [buildFurniture] call. The per-cell
/// facts ([around], [roomAt]) are built once; the item counts move with
/// [add]. Issue #98: every cell of a room is tested per copy, and scanning
/// the object list in each test was most of a 9×9 attempt's cost.
class _FurnitureBoard {
  _FurnitureBoard(this.g, this.rooms, this.guests, this.victim)
    : roomAt = {
        for (final r in rooms)
          for (final c in r.cells) c: r,
      },
      _blockedInRow = List<int>.filled(g, 0),
      _blockedInCol = List<int>.filled(g, 0) {
    for (final room in rooms) {
      items.add(0);
      for (final cell in room.cells) {
        around[cell] = [
          (row: cell.row - 1, col: cell.col),
          (row: cell.row + 1, col: cell.col),
          (row: cell.row, col: cell.col - 1),
          (row: cell.row, col: cell.col + 1),
        ].where(room.contains).toList();
      }
    }
  }

  final int g;
  final List<RoomDef> rooms;
  final Set<Pos> guests;
  final Pos victim;
  final Map<Pos, RoomDef> roomAt;

  /// Same-room orthogonal neighbours per cell, in the fixed order of the
  /// original neighbour list.
  final Map<Pos, List<Pos>> around = {};

  /// The object standing on each used cell.
  final Map<Pos, ObjectDef> objectAt = {};

  /// Objects per room, indexed like [rooms].
  final List<int> items = [];

  final objects = <ObjectDef>[];
  final _used = <Pos>{};
  final _blocked = <Pos>{};
  final List<int> _blockedInRow;
  final List<int> _blockedInCol;

  void add(ObjectKind kind, Pos at, bool seat) {
    final object = ObjectDef(
      id: 'o${objects.length}',
      kind: kind,
      pos: at,
      occupiable: seat,
    );
    objects.add(object);
    objectAt[at] = object;
    items[rooms.indexOf(roomAt[at]!)]++;
    _used.add(at);
    if (!seat) {
      _blocked.add(at);
      _blockedInRow[at.row]++;
      _blockedInCol[at.col]++;
    }
  }

  Iterable<Pos> neighbours(Pos p) => around[p] ?? const [];

  bool onEdge(Pos p) => neighbours(p).length < 4;

  bool beside(Pos p, ObjectKind kind) =>
      neighbours(p).any((n) => objectAt[n]?.kind == kind);

  int seatsAt(Pos table) =>
      neighbours(table).where((n) => objectAt[n]?.occupiable ?? false).length;

  /// True when [r] can take [n] more items under the fill cap.
  bool room(RoomDef r, int n) => _items(r) + n <= r.cells.length * _maxFill;

  double fill(RoomDef r) => _items(r) / r.cells.length;

  int _items(RoomDef r) => items[rooms.indexOf(r)];

  bool _roomHasSpace(Pos p) {
    final r = roomAt[p]!;
    return _items(r) + 1 <= r.cells.length * _maxFill;
  }

  bool canSeat(Pos p) =>
      roomAt.containsKey(p) &&
      !_used.contains(p) &&
      p != victim &&
      _roomHasSpace(p) &&
      !_tableFull(p);

  /// True when a table beside [p] already has two seats.
  bool _tableFull(Pos p) =>
      neighbours(p)
          .any((n) => objectAt[n]?.kind == ObjectKind.table && seatsAt(n) >= 2);

  bool fits(Pos p, ObjectKind kind, bool seat) =>
      seat ? canSeat(p) : canBlock(p, kind);

  /// Placement preference: beside its own kind, then on an edge.
  int score(Pos p, ObjectKind kind) =>
      (beside(p, kind) ? 2 : 0) + (onEdge(p) ? 1 : 0);

  bool canBlock(Pos p, ObjectKind kind) =>
      _wallOrKin(p, kind) &&
      _linesStayOpen(p) &&
      _staysConnected(roomAt[p]!, p);

  bool _wallOrKin(Pos p, ObjectKind kind) =>
      canSeat(p) && !guests.contains(p) && (onEdge(p) || beside(p, kind));

  bool _linesStayOpen(Pos p) =>
      g - _blockedInRow[p.row] - 1 >= _minFreeLine &&
      g - _blockedInCol[p.col] - 1 >= _minFreeLine;

  /// True when the room's free cells stay one piece with [extra] blocked.
  bool _staysConnected(RoomDef room, Pos extra) {
    final open = room.cells
        .where((c) => c != extra && !_blocked.contains(c))
        .toSet();
    if (open.isEmpty) return false;
    final seen = {open.first};
    final queue = [open.first];
    while (queue.isNotEmpty) {
      queue.addAll(
        neighbours(queue.removeLast())
            .where((n) => open.contains(n) && seen.add(n)),
      );
    }
    return seen.length == open.length;
  }
}
