import 'dart:math';

import 'package:murdoku/domain/models.dart';

const _directions = [(-1, 0), (1, 0), (0, -1), (0, 1)];

/// Probability that a layout holding a pure L/T/other room (see
/// [isDiscouragedShape]) is accepted; clean layouts are always accepted.
/// A soft preference, never a ban, so no board starves (ADR 0018).
const _discouragedAcceptance = 0.5;

/// Tiles a G×G grid into [roomCount] compact rooms: the grid is split
/// guillotine-style into rectangles, then single cells move from larger to
/// smaller neighbours (corner notches) while every room keeps passing
/// [passesShapeRule]. The largest room has at most twice the cells of the
/// smallest. All randomness comes from [rng]. [roomCount] is bounded per
/// grid size (issue #118: 5×5 → 4; 7×7 → 4–5; 9×9 → 4–6).
///
/// Room names are placeholders (equal to the room id); the case factory
/// assigns themed names.
List<RoomDef> generateRooms({
  required int gridSize,
  required int roomCount,
  required Random rng,
}) {
  // Each retry re-derives its stream (issue #118) so no basin traps the
  // search. A discouraged layout is skipped with probability 0.5; the last
  // resort (never seen in the sweeps) is any valid tiling.
  for (var attempt = 0; attempt < 40; attempt++) {
    final r = _streamFor(rng, attempt);
    final rooms = _evenLayout(gridSize, roomCount, r);
    if (_wanted(rooms, r)) return rooms!;
  }
  // Last resort: skips the size-ratio check; never reached in the sweeps.
  return _layout(gridSize, roomCount, rng);
}

/// The rng of attempt [attempt]: the caller's own for 0, else a re-derived
/// stream.
Random _streamFor(Random rng, int attempt) =>
    attempt == 0 ? rng : Random(_reseed(rng.nextInt(1 << 30), attempt));

/// True for a non-null layout that is clean, or discouraged but drawn.
bool _wanted(List<RoomDef>? rooms, Random r) =>
    rooms != null &&
    (!rooms.any((room) => isDiscouragedShape(room.cells)) ||
        r.nextDouble() < _discouragedAcceptance);

/// The "2x2 rule with one bump": every cell lies in a 2×2 block fully inside
/// the room, except at most one cell, and the room has at least one block.
bool passesShapeRule(Iterable<Pos> cells) {
  final set = cells.toSet();
  return set.any((p) => _hasBlockAt(set, p)) &&
      set.where((p) => !_inBlock(set, p)).length <= 1;
}

/// True when the 2×2 block with top-left [a] lies fully in [set].
bool _hasBlockAt(Set<Pos> set, Pos a) =>
    set.contains(a) &&
    set.contains((row: a.row + 1, col: a.col)) &&
    set.contains((row: a.row, col: a.col + 1)) &&
    set.contains((row: a.row + 1, col: a.col + 1));

/// True when [p] lies in some 2×2 block fully inside [set].
bool _inBlock(Set<Pos> set, Pos p) =>
    _hasBlockAt(set, (row: p.row - 1, col: p.col - 1)) ||
    _hasBlockAt(set, (row: p.row - 1, col: p.col)) ||
    _hasBlockAt(set, (row: p.row, col: p.col - 1)) ||
    _hasBlockAt(set, p);

/// True when [cells] is neither a rectangle nor a rectangle with one cell
/// added or removed: pure L and T shapes land here (and are made rarer).
bool isDiscouragedShape(Iterable<Pos> cells) {
  final set = cells.toSet();
  if (_isRect(set)) return false;
  return !set.any((c) => _isRect(set.difference({c})));
}

bool _isRect(Set<Pos> s) {
  if (s.isEmpty) return false;
  final rows = s.map((p) => p.row);
  final cols = s.map((p) => p.col);
  return (rows.reduce(max) - rows.reduce(min) + 1) *
          (cols.reduce(max) - cols.reduce(min) + 1) ==
      s.length;
}

bool _connected(Set<Pos> s) {
  final seen = <Pos>{s.first};
  final queue = [s.first];
  while (queue.isNotEmpty) {
    final cur = queue.removeLast();
    for (final (dr, dc) in _directions) {
      final n = (row: cur.row + dr, col: cur.col + dc);
      if (s.contains(n) && seen.add(n)) queue.add(n);
    }
  }
  return seen.length == s.length;
}

/// The retry stream for attempt [attempt] after a caller-rng draw of [draw]:
/// a golden-ratio step plus the splitmix64 finalizer, masked to 31 bits.
int _reseed(int draw, int attempt) {
  var x = (draw & 0x7FFFFFFF) + attempt * 0x9E3779B97F4A7C15;
  x = (x ^ (x >>> 30)) * 0xBF58476D1CE4E5B9;
  x = (x ^ (x >>> 27)) * 0x94D049BB133111EB;
  return (x ^ (x >>> 31)) & 0x7FFFFFFF;
}

/// One layout: guillotine rectangles, then corner notches.
List<RoomDef> _layout(int g, int roomCount, Random rng) {
  final rects = <(int, int, int, int)>[];
  _split(0, 0, g, g, roomCount, rng, rects);
  final owner = {
    for (var i = 0; i < rects.length; i++)
      for (var r = rects[i].$1; r < rects[i].$1 + rects[i].$3; r++)
        for (var c = rects[i].$2; c < rects[i].$2 + rects[i].$4; c++)
          (row: r, col: c): i,
  };
  _notch(g, roomCount, owner, rng);
  return [
    for (var i = 0; i < roomCount; i++)
      RoomDef(id: 'r$i', name: 'r$i', cells: _cellsOf(owner, i).toList()),
  ];
}

/// [_layout] when the largest room is at most twice the smallest, else null.
List<RoomDef>? _evenLayout(int g, int roomCount, Random rng) {
  final rooms = _layout(g, roomCount, rng);
  final sizes = rooms.map((r) => r.cells.length);
  return sizes.reduce(max) <= 2 * sizes.reduce(min) ? rooms : null;
}

/// Guillotine split of the rectangle at ([r0], [c0]) of [h]×[w] into [k]
/// rectangles, each at least 2 cells wide and tall.
void _split(
  int r0,
  int c0,
  int h,
  int w,
  int k,
  Random rng,
  List<(int, int, int, int)> out,
) {
  if (k == 1) {
    out.add((r0, c0, h, w));
    return;
  }
  // Dead end of the balanced cuts: fall back to the loose ratio.
  var options = _cuts(h, w, k, 2.0);
  if (options.isEmpty) options = _cuts(h, w, k, 100);
  if (options.isEmpty) return _unsplit(r0, c0, h, w, k, out);
  final (horizontal, at, k1) = options[rng.nextInt(options.length)];
  if (horizontal) {
    _split(r0, c0, at, w, k1, rng, out);
    _split(r0 + at, c0, h - at, w, k - k1, rng, out);
  } else {
    _split(r0, c0, h, at, k1, rng, out);
    _split(r0, c0 + at, h, w - at, k - k1, rng, out);
  }
}

/// A part that cannot hold [k] rooms stays one rectangle plus empty rooms;
/// the layout then fails the size check and the caller retries.
void _unsplit(
  int r0,
  int c0,
  int h,
  int w,
  int k,
  List<(int, int, int, int)> out,
) {
  out.add((r0, c0, h, w));
  for (var i = 1; i < k; i++) {
    out.add((r0, c0, 0, 0));
  }
}

List<(bool, int, int)> _cuts(int h, int w, int k, double ratio) => [
  ..._cutsAlong(h, w, k, true, ratio),
  ..._cutsAlong(w, h, k, false, ratio),
];

/// Every balanced cut of a side of [len] cells with [across] cells on the
/// other axis into [k] rooms: (horizontal, at, rooms before the cut).
List<(bool, int, int)> _cutsAlong(
  int len,
  int across,
  int k,
  bool horizontal,
  double ratio,
) => [
  for (var k1 = 1; k1 < k; k1++)
    for (var at = 2; at <= len - 2; at++)
      if (_balanced(at * across, k1, (len - at) * across, k - k1, ratio))
        (horizontal, at, k1),
];

/// True when two parts of [a] and [b] cells holding [ka] and [kb] rooms each
/// leave at least 4 cells per room and a per-room area within [ratio].
bool _balanced(int a, int ka, int b, int kb, double ratio) {
  final pa = a / ka;
  final pb = b / kb;
  return pa >= 4 && pb >= 4 && max(pa, pb) <= ratio * min(pa, pb);
}

/// The cells of room [i] in row-major order.
Set<Pos> _cellsOf(Map<Pos, int> owner, int i) => {
  for (var r = 0; r < _side(owner); r++)
    for (var c = 0; c < _side(owner); c++)
      if (owner[(row: r, col: c)] == i) (row: r, col: c),
};

int _side(Map<Pos, int> owner) => sqrt(owner.length).round();

/// True while the largest room exceeds twice the smallest.
bool _uneven(List<int> sizes) => sizes.reduce(max) > 2 * sizes.reduce(min);

/// While the largest room exceeds twice the smallest, moves single cells
/// from a larger to a smaller neighbouring room (corner notches), keeping
/// both rooms connected and passing [passesShapeRule]. [sizes] and the
/// cells per room follow every landed move (issue #98: rescanning the grid
/// for both rooms on every proposal was most of a 9×9 layout's cost).
///
/// 9×9 (issue #98): the proposal is a boundary cell of the largest room
/// towards a room at least two cells smaller — the move [_tryMove] accepts
/// on size alone. The random proposal needs hundreds of tries per layout
/// there, and 76 % of its steps landed in layouts that ended uneven anyway.
/// 5×5 and 7×7 keep the random walk so their pinned output does not move.
void _notch(int g, int roomCount, Map<Pos, int> owner, Random rng) {
  final cells = [for (var i = 0; i < roomCount; i++) _cellsOf(owner, i)];
  final sizes = [for (final room in cells) room.length];
  if (g == 9) {
    _notchFromLargest(owner, sizes, cells, rng);
  } else {
    _notchAtRandom(owner, sizes, cells, rng);
  }
}

/// The random walk: any cell, any direction, 200 tries at most.
void _notchAtRandom(
  Map<Pos, int> owner,
  List<int> sizes,
  List<Set<Pos>> cells,
  Random rng,
) {
  final grid = owner.keys.toList();
  for (var step = 0; step < 200 && _uneven(sizes); step++) {
    final cell = grid[rng.nextInt(grid.length)];
    final (dr, dc) = _directions[rng.nextInt(4)];
    _tryMove(
      owner,
      cell,
      (row: cell.row + dr, col: cell.col + dc),
      sizes,
      cells,
    );
  }
}

/// The 9×9 walk. A move [_tryMove] refuses stays refused until the layout
/// changes, so it leaves the proposal list instead of being proposed again;
/// when every move out of the largest room is refused, the layout cannot
/// even out and the walk ends instead of spending its 200 tries.
void _notchFromLargest(
  Map<Pos, int> owner,
  List<int> sizes,
  List<Set<Pos>> cells,
  Random rng,
) {
  final grid = owner.keys.toList();
  var moves = _notchMoves(grid, owner, sizes, _largest(sizes));
  for (var step = 0; step < 200 && _uneven(sizes); step++) {
    if (moves.isEmpty) break;
    final move = moves[rng.nextInt(moves.length)];
    if (_tryMove(owner, move.$1, move.$2, sizes, cells)) {
      moves = _notchMoves(grid, owner, sizes, _largest(sizes));
    } else {
      moves.remove(move);
    }
  }
}

int _largest(List<int> sizes) => sizes.indexOf(sizes.reduce(max));

/// Every move from room [largest] into a neighbouring room at least two
/// cells smaller.
List<(Pos, Pos)> _notchMoves(
  List<Pos> grid,
  Map<Pos, int> owner,
  List<int> sizes,
  int largest,
) => [
  for (final cell in grid)
    if (owner[cell] == largest)
      for (final d in _directions)
        if (_smallerRoom(cell, d, owner, sizes, largest) case final to?)
          (cell, to),
];

/// The neighbour of [cell] towards [d] when it lies in a room at least two
/// cells smaller than [largest]; null otherwise.
Pos? _smallerRoom(
  Pos cell,
  (int, int) d,
  Map<Pos, int> owner,
  List<int> sizes,
  int largest,
) {
  final to = (row: cell.row + d.$1, col: cell.col + d.$2);
  final room = owner[to];
  return room != null && sizes[room] <= sizes[largest] - 2 ? to : null;
}

/// Gives [cell] to the room owning [neighbour] when the move keeps both
/// rooms valid and the donor larger; [sizes] and [cells] follow a landed
/// move. True when the move landed.
bool _tryMove(
  Map<Pos, int> owner,
  Pos cell,
  Pos neighbour,
  List<int> sizes,
  List<Set<Pos>> cells,
) {
  final to = owner[neighbour];
  final from = owner[cell]!;
  if (to == null || to == from) return false;
  final newFrom = {...cells[from]}..remove(cell);
  final newTo = {...cells[to], cell};
  if (!_moveOk(newFrom, newTo)) return false;
  owner[cell] = to;
  sizes[from]--;
  sizes[to]++;
  cells[from] = newFrom;
  cells[to] = newTo;
  return true;
}

/// A move is fine when the donor stays at least as large and both rooms
/// stay valid.
bool _moveOk(Set<Pos> from, Set<Pos> to) =>
    from.length >= to.length && _valid(from) && _valid(to);

bool _valid(Set<Pos> room) => passesShapeRule(room) && _connected(room);
