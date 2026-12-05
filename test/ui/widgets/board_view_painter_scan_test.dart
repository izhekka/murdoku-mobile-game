// Heavy headless raster battery (issue 105): skipped by intermediate runs
// (`flutter test --exclude-tags=raster`); the final `make quality` gate
// still executes it.
@Tags(['raster'])
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:murdoku/core/skins.dart';
import 'package:murdoku/core/theme.dart';
import 'package:murdoku/domain/models.dart';
import 'package:murdoku/l10n/generated/app_localizations.dart';
import 'package:murdoku/storage/prefs_repository.dart' show SkinSetting;
import 'package:murdoku/ui/widgets/board_view.dart';

/// Headless painter-pixel scans for the layered wall plate (issue 83).
///
/// KEY TEST (issue 83): render `SkinRoomPainter` through dart:ui
/// `PictureRecorder`/`Canvas` → `toImage` at device-DPR-equivalent scale →
/// `toByteData` raw-pixel scan, asserting a CLOSED WORLD inside the plate
/// region: every pixel is either `mortarColor` or one of the room tints
/// (badge/sprite layers are widget layers above the painter and excluded by
/// layering). `SkinRoomWallPainter` (the #82 cosmetic stroke overpass) is
/// excluded too: it only adds mortar; it cannot create a page-colored gap.
const double _cell = 40.0;

/// Device-pixel scale per skin: every tile inset × scale must be an integer
/// so the scan's rect edges land exactly on pixel boundaries (no AA).
/// Sticker's half-inset 1.75 needs 4; the 4.0-wide tokens need any integer.
double _scaleFor(SkinTokens tokens) => tokens == stickerTokens ? 4.0 : 3.0;

/// Grid-shorthand.
Pos _p(int row, int col) => (row: row, col: col);

/// [layout]'s rooms plus a singleton filler room for every other cell of the
/// G×G board, so the board is fully tiled like the generator produces.
List<RoomDef> _roomsFor(int g, Map<String, List<Pos>> layout) {
  final named = layout.values.expand((cells) => cells).toSet();
  return [
    for (final entry in layout.entries)
      RoomDef(id: entry.key, name: entry.key, cells: entry.value),
    for (var row = 0; row < g; row++)
      for (var col = 0; col < g; col++)
        if (!named.contains(_p(row, col)))
          RoomDef(id: 'f${row}_$col', name: 'filler', cells: [_p(row, col)]),
  ];
}

/// Four singleton rooms around the interior vertex (1,1): the 4-way X
/// junction where the #82 hull fills left a page-colored pocket.
final List<RoomDef> _x4Rooms = _roomsFor(2, {
  'r0': [_p(0, 0)],
  'r1': [_p(0, 1)],
  'r2': [_p(1, 0)],
  'r3': [_p(1, 1)],
});

/// A 3-way T around vertex (1,1): the room 'a' wraps the whole top row, with
/// singleton rooms 'b' and 'c' as the two lower quadrants.
final List<RoomDef> _t3Rooms = _roomsFor(2, {
  'a': [_p(0, 0), _p(0, 1)],
  'b': [_p(1, 0)],
  'c': [_p(1, 1)],
});

/// The issue 83 scan battery: every junction shape the wall bed must close:
/// 4-way X, 3-way T, L crook (concave), straight run, the outer board ring
/// (two L rooms hugging all four board edges), a single-cell room, the
/// donut fallback and the full-plate board (rounded corners).
final Map<String, (int, List<RoomDef>)> _fixtures = {
  'x4': (2, _x4Rooms),
  't3': (2, _t3Rooms),
  'lCrook': (
    3,
    _roomsFor(3, {
      'r0': [_p(0, 0), _p(1, 0), _p(1, 1)],
    }),
  ),
  'straight': (
    4,
    _roomsFor(4, {
      'r0': [_p(1, 0), _p(1, 1), _p(1, 2), _p(1, 3)],
    }),
  ),
  'ring': (
    3,
    _roomsFor(3, {
      'r0': [_p(0, 0), _p(0, 1), _p(0, 2), _p(1, 0), _p(2, 0)],
      'r1': [_p(1, 2), _p(2, 1), _p(2, 2)],
    }),
  ),
  'single': (
    3,
    _roomsFor(3, {
      'r0': [_p(1, 1)],
    }),
  ),
  'donut': (
    5,
    _roomsFor(5, {
      'r0': [
        _p(0, 0), _p(0, 1), _p(0, 2), //
        _p(1, 0), _p(1, 2), //
        _p(2, 0), _p(2, 1), _p(2, 2),
      ],
    }),
  ),
  'plate2x2': (
    2,
    _roomsFor(2, {
      'r0': [_p(0, 0), _p(0, 1), _p(1, 0), _p(1, 1)],
    }),
  ),
  // Issue 90 D3 regression fixture: the screenshot's arrangement — a large
  // room wrapping an L around a corner room. At the junction vertex (1, 1)
  // the wrapper r0 occupies the NE/SW/SE quadrants while r1 (the corner
  // room) holds the NW one: the wrapper's inner corner tile must recess
  // with the stroke's K-rounding or a square stepped notch (battlement)
  // juts into the junction.
  'wrapCorner': (
    4,
    _roomsFor(4, {
      'r0': [
        _p(0, 1), _p(0, 2), _p(0, 3), //
        _p(1, 0), _p(1, 1), _p(1, 2), //
        _p(2, 0), _p(2, 1),
      ],
      'r1': [_p(0, 0)],
    }),
  ),
};

/// The issue 90 victim fixture: a 5x5 board (the smallest real gridSize)
/// whose victim sits in a two-cell room pinned to the board's top-left
/// corner — two outer edges (full lineWidth band), one shared boundary (the
/// stroke's inner half) and one same-room edge (no band, by design). The
/// victim tile's edges must show mortar + stroke, never victim colors
/// (issue 90 D2). The victim keeps a non-victim room cell in its room so the
/// badge anchor resolves.
///
/// Tiled as exactly FIVE rooms (`MurderCase.gridSize` derives from
/// `rooms.length`, issue 93, and the widget-pumped leg renders the board off
/// the case): two named rooms plus three scan-order filler chunks covering
/// the remaining cells — the raw-painter legs below pass `gridSize`
/// explicitly and are unaffected by the room-list shape.
final List<RoomDef> _victimRooms = _tiledFor(5, {
  'rv0': [_p(0, 0), _p(1, 0)],
  'rv1': [_p(0, 1), _p(0, 2), _p(0, 3), _p(0, 4)],
});

/// [layout]'s named rooms plus filler chunks over every other cell of the
/// g×g board, chunked in scan order so the list carries exactly [g] rooms.
List<RoomDef> _tiledFor(int g, Map<String, List<Pos>> layout) {
  final named = layout.values.expand((cells) => cells).toSet();
  final rooms = [
    for (final entry in layout.entries)
      RoomDef(id: entry.key, name: entry.key, cells: entry.value),
  ];
  final rest = [
    for (var row = 0; row < g; row++)
      for (var col = 0; col < g; col++)
        if (!named.contains(_p(row, col))) _p(row, col),
  ];
  final chunkCount = g - rooms.length;
  assert(
    chunkCount >= 1 && rest.length >= chunkCount,
    'layout must leave at least $chunkCount filler cells',
  );
  final perChunk = rest.length ~/ chunkCount;
  var taken = 0;
  for (var i = 0; i < chunkCount; i++) {
    final size = i == chunkCount - 1 ? rest.length - taken : perChunk;
    rooms.add(
      RoomDef(
        id: 'f$i',
        name: 'filler',
        cells: rest.sublist(taken, taken + size),
      ),
    );
    taken += size;
  }
  return rooms;
}

/// The positional room index for [p] (drives the tint palette index).
int _roomIndexOf(List<RoomDef> rooms, Pos p) =>
    rooms.indexWhere((room) => room.contains(p));

/// The skin's tint of the room at [p], as a raw ARGB32 value.
int _tintAt(SkinTokens tokens, List<RoomDef> rooms, Pos p) => tokens
    .roomTints[_roomIndexOf(rooms, p) % tokens.roomTints.length]
    .toARGB32();

/// A rendered painter raster: raw RGBA bytes, image side in device pixels,
/// the device scale, and the plate's rounded region (device px).
class _Scan {
  const _Scan({
    required this.bytes,
    required this.n,
    required this.s,
    required this.region,
  });

  final Uint8List bytes;
  final int n;
  final double s;
  final ui.RRect region;
}

/// The canary seed for leak scans: a pixel that depends on what the board is
/// painted over is an uncovered gap (the artifact class issue 83 forbids).
const Color _canary = Color(0xFFB400DC);

/// The A/B variants of the wrapping tile's inner corner (issues 91/94): the
/// pre-#90 square corner (tint over the junction pocket; main `aef0cac`),
/// the #90 bare k-recess (commits `333868b`/`a832cc0`: the mortar spike),
/// and #91's square pocket L-step (main `6303b25` until today). The fix leg
/// renders through the real `SkinRoomPainter`.
enum _TileVariant { square, spikeK, lStep }

/// Renders the wrapCorner fixture's fill layer through a test-local
/// reconstruction where the corner emission of the wrapping cell (1, 1)'s
/// NW corner follows [variant]'s shape; [withStrokes] composes the #82
/// wall stroke overpass after the tiles (the live stack). Fidelity is
/// scoped to the A/B's probed pixels — under the unchanged predicate the
/// fixture rounds THREE corners: cell (1, 1)'s NW at vertex (1, 1) (the
/// one reconstructed), cell (1, 1)'s SE at vertex (2, 2) and cell
/// (0, 2)'s SE at vertex (1, 3); the latter two are NOT reconstructed
/// (their legs render the plain rect) and the A/B does NOT probe them —
/// the painter-level probes and the (2, 2) mirrored probe cover them.
/// A/B differential evidence for issues 91/94; not a correctness gate
/// (the painter's own probes are).
Future<_Scan> _renderSpikedVariant(
  SkinTokens tokens,
  _TileVariant variant, {
  required bool withStrokes,
}) async {
  final (g, rooms) = _fixtures['wrapCorner']!;
  final side = g * _cell;
  final s = _scaleFor(tokens);
  final n = (side * s).round();
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(
    recorder,
    ui.Rect.fromLTWH(0, 0, n.toDouble(), n.toDouble()),
  );
  canvas.scale(s);
  canvas.drawRRect(
    ui.RRect.fromRectAndRadius(
      ui.Rect.fromLTWH(0, 0, side, side),
      ui.Radius.circular(tokens.roomRadius),
    ),
    Paint()..color = tokens.mortarColor,
  );
  expect(
    roomTileInsets(rooms, g, 1, 1, tokens.roomLineWidth),
    (0.0, 0.0, 0.0, 0.0),
    reason:
        'the wrapping cell (1, 1) has zero insets: the variant corner '
        'is its NW corner',
  );
  final fill = Paint();
  for (final (index, room) in rooms.indexed) {
    final path = Path();
    for (final cell in room.cells) {
      final (l, t, r, b) = roomTileInsets(
        rooms,
        g,
        cell.row,
        cell.col,
        tokens.roomLineWidth,
      );
      final Path tile;
      if (cell.row == 1 && cell.col == 1) {
        tile = _variantCornerPath(cell, tokens, variant, (l, t, r, b));
      } else {
        tile = Path()
          ..addRect(
            ui.Rect.fromLTRB(
              cell.col * _cell + l,
              cell.row * _cell + t,
              (cell.col + 1) * _cell - r,
              (cell.row + 1) * _cell - b,
            ),
          );
      }
      path.addPath(tile, Offset.zero);
    }
    fill.color = tokens.roomTints[index % tokens.roomTints.length];
    canvas.drawPath(path, fill);
  }
  if (withStrokes) {
    SkinRoomWallPainter(
      rooms: rooms,
      gridSize: g,
      cellSize: _cell,
      mortarColor: tokens.mortarColor,
      lineWidth: tokens.roomLineWidth,
      radius: tokens.roomRadius,
    ).paint(canvas, ui.Size(side, side));
  }
  final image = await recorder.endRecording().toImage(n, n);
  final bytes = (await image.toByteData())!.buffer.asUint8List();
  image.dispose();
  return _Scan(
    bytes: bytes,
    n: n,
    s: s,
    region: ui.RRect.fromRectAndRadius(
      ui.Rect.fromLTWH(0, 0, side * s, side * s),
      ui.Radius.circular(tokens.roomRadius * s),
    ),
  );
}

/// The wrapping cell's tile path at (1, 1) (insets `(l, t, r, b)` — all
/// zero): [variant]'s NW-corner emission over an otherwise plain rect.
Path _variantCornerPath(
  Pos cell,
  SkinTokens tokens,
  _TileVariant variant,
  (double, double, double, double) insets,
) {
  final (l, t, r, b) = insets;
  final left = cell.col * _cell + l;
  final top = cell.row * _cell + t;
  final right = (cell.col + 1) * _cell - r;
  final bottom = (cell.row + 1) * _cell - b;
  final path = Path();
  switch (variant) {
    case _TileVariant.square:
      return path..addRect(ui.Rect.fromLTRB(left, top, right, bottom));
    case _TileVariant.lStep:
      // #91's pocket L-step (main 6303b25 until today): recess exactly
      // lineWidth/2 and join through the point recessed on both edges.
      final o = tokens.roomLineWidth / 2;
      return path
        ..moveTo(left + o, top)
        ..lineTo(right, top)
        ..lineTo(right, bottom)
        ..lineTo(left, bottom)
        ..lineTo(left, top + o)
        ..lineTo(left + o, top + o)
        ..lineTo(left + o, top)
        ..close();
    case _TileVariant.spikeK:
      final k = math.min(tokens.roomRadius, _cell / 2);
      path
        ..moveTo(left + k, top)
        ..lineTo(right, top)
        ..lineTo(right, bottom)
        ..lineTo(left, bottom)
        ..lineTo(left, top + k)
        ..quadraticBezierTo(left, top, left + k, top);
      return path..close();
  }
}

/// Renders `SkinRoomPainter` headless over an optional [seed] background;
/// [withStrokes] composes the #82 wall stroke overpass after it (the live
/// stack's painters), for the tile↔stroke interaction composite. A [victim]
/// cell paints the live victim backdrop between the fill layer and the
/// strokes: one flat [SkinTokens.victimFill] rect, inset by
/// `roomTileInsets`, striped by `SkinVictimStripePainter` clipped to the
/// inset rect — exactly the `_Cell` composition under test (issue 90 D2).
Future<_Scan> _render({
  required SkinTokens tokens,
  required int g,
  required List<RoomDef> rooms,
  required Color? seed,
  bool withStrokes = false,
  Pos? victim,
}) async {
  final side = g * _cell;
  final s = _scaleFor(tokens);
  final n = (side * s).round();
  final recorder = ui.PictureRecorder();
  // Cull in DEVICE space: a logical-size cull would clip the picture at
  // logical bounds and swallow every scaled operation beyond it.
  final canvas = ui.Canvas(
    recorder,
    ui.Rect.fromLTWH(0, 0, n.toDouble(), n.toDouble()),
  );
  canvas.scale(s);
  if (seed != null) {
    canvas.drawRect(ui.Rect.fromLTWH(0, 0, side, side), Paint()..color = seed);
  }
  SkinRoomPainter(
    rooms: rooms,
    gridSize: g,
    cellSize: _cell,
    tints: tokens.roomTints,
    mortarColor: tokens.mortarColor,
    lineWidth: tokens.roomLineWidth,
    radius: tokens.roomRadius,
  ).paint(canvas, ui.Size(side, side));
  if (victim != null) {
    final (l, t, r, b) = roomTileInsets(
      rooms,
      g,
      victim.row,
      victim.col,
      tokens.roomLineWidth,
    );
    final rect = ui.Rect.fromLTRB(
      victim.col * _cell + l,
      victim.row * _cell + t,
      (victim.col + 1) * _cell - r,
      (victim.row + 1) * _cell - b,
    );
    canvas.drawRect(rect, Paint()..color = tokens.victimFill);
    canvas.save();
    canvas.clipRect(rect);
    canvas.translate(rect.left, rect.top);
    SkinVictimStripePainter(color: tokens.victimStripeColor)
        .paint(canvas, rect.size);
    canvas.restore();
  }
  if (withStrokes) {
    SkinRoomWallPainter(
      rooms: rooms,
      gridSize: g,
      cellSize: _cell,
      mortarColor: tokens.mortarColor,
      lineWidth: tokens.roomLineWidth,
      radius: tokens.roomRadius,
    ).paint(canvas, ui.Size(side, side));
  }
  final image = await recorder.endRecording().toImage(n, n);
  // rawRgba (the default) matches Color's ARGB32 layout byte-wise.
  final bytes = (await image.toByteData())!.buffer.asUint8List();
  image.dispose();
  return _Scan(
    bytes: bytes,
    n: n,
    s: s,
    region: ui.RRect.fromRectAndRadius(
      ui.Rect.fromLTWH(0, 0, side * s, side * s),
      ui.Radius.circular(tokens.roomRadius * s),
    ),
  );
}

/// The RGBA value of device pixel (x, y).
int _pixelAt(_Scan scan, int x, int y) {
  final i = (y * scan.n + x) * 4;
  return scan.bytes[i + 3] << 24 | // A
      scan.bytes[i] << 16 | // R
      scan.bytes[i + 1] << 8 | // G
      scan.bytes[i + 2]; // B
}

/// Pixel (x, y) is scanned when its full 3×3 center-neighborhood (centers x/dy
/// + 0.5) sits inside the plate: a one-device-pixel erosion that excludes the
/// plate's own AA arc halo and the page zone outside the map.
bool _regionAt(_Scan scan, int x, int y) {
  for (var dy = -1; dy <= 1; dy++) {
    for (var dx = -1; dx <= 1; dx++) {
      if (!scan.region.contains(ui.Offset(x + dx + 0.5, y + dy + 0.5))) {
        return false;
      }
    }
  }
  return true;
}

/// Every plate-region pixel must be the same in both rasters: a difference is
/// a gap that lets the background (page vs canary) show through.
void _assertLeakFree(_Scan page, _Scan canary) {
  expect(page.n, canary.n, reason: 'same scale per skin');
  expect(page.region, canary.region);
  for (var y = 0; y < page.n; y++) {
    for (var x = 0; x < page.n; x++) {
      if (!_regionAt(page, x, y)) continue;
      expect(
        _pixelAt(page, x, y),
        _pixelAt(canary, x, y),
        reason:
            'device pixel ($x, $y) depends on what the board was painted '
            'over: a gap leaked the canvas seed through',
      );
    }
  }
}

/// The closed-world scan: inside the plate region every pixel is mortar or
/// one of the room tints. [strict] requires that exactness; blend mode (the
/// legacy fallback only — its Skia AA on the per-cell arcs) additionally
/// accepts 8-bit-rounded α-lerps between two allowed colors. AA blending
/// between allowed colors can never reproduce a foreign ink like the page.
void _assertClosedWorld(_Scan scan, SkinTokens tokens, {required bool strict}) {
  final allowed = <int>[
    tokens.mortarColor.toARGB32(),
    for (final tint in tokens.roomTints) tint.toARGB32(),
  ];
  final exact = allowed.toSet();
  for (var y = 0; y < scan.n; y++) {
    for (var x = 0; x < scan.n; x++) {
      if (!_regionAt(scan, x, y)) continue;
      final v = _pixelAt(scan, x, y);
      if (exact.contains(v)) continue;
      if (strict) {
        fail(
          'device pixel ($x, $y) inside the plate region is '
          '${_hex(v)} — no mortar or room tint',
        );
      }
      if (!_blendAllowed(v, allowed)) {
        fail(
          'device pixel ($x, $y) inside the plate region is '
          '${_hex(v)} — not a mortar/tint blend',
        );
      }
    }
  }
}

/// True when [v] is an α-lerp of some allowed pair, ±2 per 8-bit channel.
/// Issue 87: the candy retune shifted the palette so a donut AA pixel can
/// stack two legs (tint ↔ mortar ↔ tile-edge arc over the plate), pushing
/// the resulting channel up to ~2/255 off any single pair's lerp line.
/// The closed-world guarantee is unchanged: every allowed color pair's
/// lerp stays within a few hundredths of a channel of the two anchors, so
/// foreign inks (the canary seed, any page leak) remain unreachable.
bool _blendAllowed(int v, List<int> allowed) {
  const channelSlack = 2;
  final r = (v >> 16) & 0xFF;
  final g = (v >> 8) & 0xFF;
  final b = v & 0xFF;
  for (var i = 0; i < allowed.length; i++) {
    for (var j = i + 1; j < allowed.length; j++) {
      final cr = (allowed[i] >> 16) & 0xFF;
      final cg = (allowed[i] >> 8) & 0xFF;
      final cb = allowed[i] & 0xFF;
      final dr = ((allowed[j] >> 16) & 0xFF) - cr;
      final dg = ((allowed[j] >> 8) & 0xFF) - cg;
      final db = (allowed[j] & 0xFF) - cb;
      // Solve α on the widest channel (least quantization), verify the rest.
      final span = [dr.abs(), dg.abs(), db.abs()].reduce(math.max);
      if (span == 0) continue; // colors with identical widest channel
      final tSlack = (channelSlack + 1) / span;
      var t = 0.0;
      if (dr.abs() == span) {
        t = (r - cr) / dr;
      } else if (dg.abs() == span) {
        t = (g - cg) / dg;
      } else {
        t = (b - cb) / db;
      }
      if (t < -tSlack || t > 1 + tSlack) continue;
      final lr = cr + t * dr;
      final lg = cg + t * dg;
      final lb = cb + t * db;
      if ((lr - r).abs() <= channelSlack &&
          (lg - g).abs() <= channelSlack &&
          (lb - b).abs() <= channelSlack) {
        return true;
      }
    }
  }
  return false;
}

/// The 0xrrggbb form of a raw pixel (alpha masked out) for failure messages.
String _hex(int v) => '0x${(v & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// The junction's mortar square is pure mortar: the tiles of all four
/// quadrants are inset half a line from the shared vertex, so the plate shows
/// through an exactly-lineWidth-wide device square. Holds at every
/// NON-wrapper junction class (X, T, crook, straight, ring, the donut
/// fallback); at wrapper junctions the issue 101 exact-A tile union absorbs
/// the pocket instead — see [_assertPocketExactA].
void _assertJunctionMortar(_Scan scan, Pos vertex, SkinTokens tokens) {
  final cx = (vertex.col * _cell * scan.s).round();
  final cy = (vertex.row * _cell * scan.s).round();
  final half = (tokens.roomLineWidth * scan.s / 2).round();
  final mortar = tokens.mortarColor.toARGB32();
  for (var y = cy - half; y < cy + half; y++) {
    for (var x = cx - half; x < cx + half; x++) {
      expect(
        _pixelAt(scan, x, y),
        mortar,
        reason: 'junction center pixel ($x, $y) is not mortar',
      );
    }
  }
}

/// The issue 101 exact-A probe at a wrapper junction whose owning tile
/// corner faces the diagonal (dRow, dCol) from [vertex] (e.g. the roundings
/// at wrapCorner's (1, 1) faces (−1, −1), at (2, 2) faces (+1, +1), ring's
/// (1, 1) faces (+1, +1)). While [arcs] is set (fill-only rasters — the
/// stroke's own band covers the same region on the composite), the probes
/// pin the tangential exact-A quadratic on both band edges: one pinned
/// offset Δ = 0.3·tail from the pocket corner per leg, where the arc's
/// depth is safely inside AA margins on every skin; the tile fills between
/// the band edge and the arc, the plate begins just beyond it (still inside
/// the pocket box). The absorption probes (pocket corner, the point just
/// inside the owning tile, and the pocket center) run on every layer — the
/// stroke band stays ≥ its radius/4 away from the pocket corner, so it can
/// never cover them.
void _assertPocketExactA(
  _Scan scan, {
  required Pos vertex,
  required SkinTokens tokens,
  required int dRow,
  required int dCol,
  required int wrapperTint,
  required bool arcs,
}) {
  final s = scan.s;
  final h = tokens.roomLineWidth / 2;
  final k = math.min(tokens.roomRadius, _cell / 2);
  final tail = k - h;
  final vx = (vertex.col * _cell).toDouble();
  final vy = (vertex.row * _cell).toDouble();
  final pcx = vx - dCol * h;
  final pcy = vy - dRow * h;
  final mortar = tokens.mortarColor.toARGB32();
  void expectTint(double x, double y, String what) => expect(
    _pixelAt(scan, (x * s).round(), (y * s).round()),
    wrapperTint,
    reason:
        'skin ${tokens.skin.name}: $what at (${x.toStringAsFixed(2)}, '
        '${y.toStringAsFixed(2)}) is not wrapper tint',
  );
  expectTint(
    pcx,
    pcy,
    'the pocket corner — the pocket is not absorbed by the exact-A union',
  );
  expectTint(
    vx - dCol * 1.5,
    vy - dRow * 1.5,
    'the pocket quarter inside the owning tile',
  );
  expectTint(vx - dCol * h * 0.5, vy - dRow * h * 0.5, 'the pocket center');
  if (!arcs) return;
  // The exact-A arc from the pocket corner: pc + (dCol·tail·u²,
  // dRow·tail·(1−u)²); walking Δ = 0.3·tail along one band edge, the
  // crossing depth on the other axis is tail·(1 − √(Δ/tail))².
  final delta = tail * 0.3;
  final depth = tail * math.pow(1 - math.sqrt(delta / tail), 2);
  expectTint(
    pcx + dCol * delta,
    pcy + dRow * depth * 0.5,
    'no wrapper tint hugging the band edge along the exact-A x-leg',
  );
  expect(
    _pixelAt(
      scan,
      ((pcx + dCol * delta) * s).round(),
      ((pcy + dRow * (depth + 0.9)) * s).round(),
    ),
    mortar,
    reason:
        'skin ${tokens.skin.name}: the tile overshoots the exact-A arc on '
        'the x-leg — the plate must begin just beyond the arc '
        '(Δ=${delta.toStringAsFixed(2)})',
  );
  expectTint(
    pcx + dCol * depth * 0.5,
    pcy + dRow * delta,
    'no wrapper tint hugging the band edge along the exact-A y-leg',
  );
  expect(
    _pixelAt(
      scan,
      ((pcx + dCol * (depth + 0.9)) * s).round(),
      ((pcy + dRow * delta) * s).round(),
    ),
    mortar,
    reason:
        'skin ${tokens.skin.name}: the tile overshoots the exact-A arc on '
        'the y-leg — the plate must begin just beyond the arc '
        '(Δ=${delta.toStringAsFixed(2)})',
  );
}

/// Asserts the mortar run across the shared boundary centered at device
/// [center] is exactly one wall line wide along [alongX], flanked by the two
/// boundary rooms' tints ([tintA] behind the run, [tintB] ahead of it).
void _assertMortarRun(
  _Scan scan, {
  required bool alongX,
  required Offset center,
  required SkinTokens tokens,
  required int tintA,
  required int tintB,
}) {
  final half = (tokens.roomLineWidth * scan.s / 2).round();
  final mortar = tokens.mortarColor.toARGB32();
  final (sx, sy) = alongX ? (1, 0) : (0, 1);
  final cx = center.dx.round();
  final cy = center.dy.round();
  for (var i = -half; i < half; i++) {
    expect(
      _pixelAt(scan, cx + sx * i, cy + sy * i),
      mortar,
      reason:
          'shared wall pixel $i across the boundary is not mortar '
          '(run must be exactly lineWidth wide)',
    );
  }
  expect(
    _pixelAt(scan, cx - sx * (half + 1), cy - sy * (half + 1)),
    tintA,
    reason: 'tile tint behind the shared wall',
  );
  expect(
    _pixelAt(scan, cx + sx * half, cy + sy * half),
    tintB,
    reason: 'tile tint ahead of the shared wall',
  );
}

/// Asserts the outer wall band: from [origin] (a device pixel on the map
/// edge) marching inward along [step], exactly round(lineWidth·s) pixels are
/// mortar and the next one is the room's [tintBeyond] (the full lineWidth —
/// no opposite tile contributes the other half at the border).
void _assertOuterBand(
  _Scan scan, {
  required (int, int) origin,
  required (int, int) step,
  required SkinTokens tokens,
  required int tintBeyond,
}) {
  final depth = (tokens.roomLineWidth * scan.s).round();
  final mortar = tokens.mortarColor.toARGB32();
  final (ox, oy) = origin;
  final (sx, sy) = step;
  for (var i = 0; i < depth; i++) {
    expect(
      _pixelAt(scan, ox + sx * i, oy + sy * i),
      mortar,
      reason: 'outer wall band pixel $i from the map edge is not mortar',
    );
  }
  expect(
    _pixelAt(scan, ox + sx * depth, oy + sy * depth),
    tintBeyond,
    reason: 'tile tint begins exactly one lineWidth inside the map edge',
  );
}

/// Asserts the victim tile's edge bands for the `_victimRooms` fixture are
/// exactly `mortarColor` (marching [depth] device px inward from each cell
/// edge: the full lineWidth band on the outer N/W edges, the stroke's inner
/// half on the E shared boundary), skipping the plate's rounded corner
/// notches at the board corner. The S side is same-room (zero inset, no
/// wall) and carries no band by design. `origin` is the victim cell's
/// top-left corner in device pixels (board-local for painter scans, board
/// offset for widget rasters).
void _assertVictimEdgeMortar(
  _Scan scan, {
  required SkinTokens tokens,
  required int cellS,
  required (int, int) origin,
}) {
  final full = (tokens.roomLineWidth * scan.s).round();
  final half = (tokens.roomLineWidth * scan.s / 2).round();
  final notch = (tokens.roomRadius * scan.s).ceil();
  final mortar = tokens.mortarColor.toARGB32();
  final (ox, oy) = origin;
  void expectMortar(int x, int y, String side) => expect(
    _pixelAt(scan, ox + x, oy + y),
    mortar,
    reason:
        'victim cell edge pixel ($x, $y) on $side is not mortar — '
        'victim colors reach into the wall band',
  );
  // North: the full outer band (stroke half + mortar plate).
  for (var y = 0; y < full; y++) {
    for (var x = notch; x < cellS - notch; x++) {
      expectMortar(x, y, 'N');
    }
  }
  // West: the full outer band.
  for (var x = 0; x < full; x++) {
    for (var y = notch; y < cellS - notch; y++) {
      expectMortar(x, y, 'W');
    }
  }
  // East: the shared rv0|rv1 boundary — the stroke covers the victim's
  // inner half exactly.
  for (var x = cellS - half; x < cellS; x++) {
    for (var y = notch; y < cellS - notch; y++) {
      expectMortar(x, y, 'E');
    }
  }
}

void main() {
  /// The three cartoon skins' token pairs from SkinsTokens (classic has
  /// solidRooms: false and never uses the painter).
  const allSkins = [stickerTokens, comicTokens, candyTokens];

  test('unit: roomTileInset — off-board lineWidth, same-room zero, boundary '
      'half (issue 90 follow-up)', () {
    final block = _roomsFor(4, {
      'r0': [_p(0, 0), _p(0, 1), _p(1, 0), _p(1, 1)],
    });
    // Off-board: no opposite tile contributes the other half — full band.
    expect(roomTileInset(block, 4, 0, 0, -1, 0, 3.5), 3.5);
    expect(roomTileInset(block, 4, 0, 0, 0, -1, 3.5), 3.5);
    // Same-room: tiles abut exactly, no seam.
    expect(roomTileInset(block, 4, 0, 0, 1, 0, 3.5), 0.0);
    expect(roomTileInset(block, 4, 0, 0, 0, 1, 3.5), 0.0);
    // Room boundary: the two tiles build one wall from two halves.
    expect(roomTileInset(block, 4, 1, 1, 1, 0, 3.5), 1.75);
    // The tuple matches its per-side calls.
    expect(roomTileInsets(block, 4, 1, 0, 3.5), (
      roomTileInset(block, 4, 1, 0, 0, -1, 3.5),
      roomTileInset(block, 4, 1, 0, -1, 0, 3.5),
      roomTileInset(block, 4, 1, 0, 0, 1, 3.5),
      roomTileInset(block, 4, 1, 0, 1, 0, 3.5),
    ));
  });

  test('unit: roomTileCornerRounds — walls, interiors, off-board diagonal, '
      'wrapper corner (issue 90 follow-up)', () {
    final wrap = _fixtures['wrapCorner']!.$2;
    // A wall side never rounds, whatever the diagonal room is.
    expect(roomTileCornerRounds(wrap, 4, 1, 1, -1, 1, 3.5, 0.0), isFalse);
    expect(roomTileCornerRounds(wrap, 4, 1, 1, -1, 1, 0.0, 3.5), isFalse);
    // The wrapper's inner corner: both sides same-room, diagonal in
    // another room.
    expect(roomTileCornerRounds(wrap, 4, 1, 1, -1, -1, 0.0, 0.0), isTrue);
    // Interior same-room corner of a room block: square.
    final block = _roomsFor(4, {
      'r0': [_p(0, 0), _p(0, 1), _p(1, 0), _p(1, 1)],
    });
    expect(roomTileCornerRounds(block, 4, 1, 1, -1, -1, 0.0, 0.0), isFalse);
    // Off-board diagonal never rounds.
    expect(roomTileCornerRounds(block, 4, 0, 0, -1, -1, 0.0, 0.0), isFalse);
  });

  testWidgets('closed-world scan: 4-way X junction leaks nothing '
      '(sticker, comic, candy) (issue 83)', (tester) async {
    await tester.runAsync(() async {
      for (final tokens in allSkins) {
        final page = await _render(
          tokens: tokens,
          g: 2,
          rooms: _x4Rooms,
          seed: tokens.appBackground,
        );
        final canary = await _render(
          tokens: tokens,
          g: 2,
          rooms: _x4Rooms,
          seed: _canary,
        );
        _assertLeakFree(page, canary);
      }
    });
  });

  testWidgets('closed-world scan: X and T interiors are exactly mortar or '
      'the rooms\' tints (all skins) (issue 83)', (tester) async {
    await tester.runAsync(() async {
      for (final tokens in allSkins) {
        for (final (g, rooms) in [(2, _x4Rooms), (2, _t3Rooms)]) {
          final scan = await _render(
            tokens: tokens,
            g: g,
            rooms: rooms,
            seed: null,
          );
          _assertClosedWorld(scan, tokens, strict: true);
        }
      }
    });
  });

  testWidgets('scan: shared walls render exactly lineWidth wide '
      '(all skins) (issue 83)', (tester) async {
    await tester.runAsync(() async {
      for (final tokens in allSkins) {
        final scan = await _render(
          tokens: tokens,
          g: 2,
          rooms: _x4Rooms,
          seed: null,
        );
        // Vertical boundary col 1: r0 | r1 at row 0's mid-tile.
        _assertMortarRun(
          scan,
          alongX: true,
          center: Offset(1 * _cell * scan.s, 0.5 * _cell * scan.s),
          tokens: tokens,
          tintA: _tintAt(tokens, _x4Rooms, _p(0, 0)),
          tintB: _tintAt(tokens, _x4Rooms, _p(0, 1)),
        );
        // Horizontal boundary row 1: r0 above r2 at col 0's mid-tile.
        _assertMortarRun(
          scan,
          alongX: false,
          center: Offset(0.5 * _cell * scan.s, 1 * _cell * scan.s),
          tokens: tokens,
          tintA: _tintAt(tokens, _x4Rooms, _p(0, 0)),
          tintB: _tintAt(tokens, _x4Rooms, _p(1, 0)),
        );
        // T fixture: vertical boundary col 1 in the bottom row: b | c.
        final t3 = await _render(
          tokens: tokens,
          g: 2,
          rooms: _t3Rooms,
          seed: null,
        );
        _assertMortarRun(
          t3,
          alongX: true,
          center: Offset(1 * _cell * t3.s, 1.5 * _cell * t3.s),
          tokens: tokens,
          tintA: _tintAt(tokens, _t3Rooms, _p(1, 0)),
          tintB: _tintAt(tokens, _t3Rooms, _p(1, 1)),
        );
      }
    });
  });

  testWidgets('scan: outer board edges render the full lineWidth band '
      '(all skins) (issue 83)', (tester) async {
    await tester.runAsync(() async {
      for (final tokens in allSkins) {
        final scan = await _render(
          tokens: tokens,
          g: 2,
          rooms: _x4Rooms,
          seed: null,
        );
        final n = scan.n;
        final midTop = _tintAt(tokens, _x4Rooms, _p(0, 0));
        final midBottom = _tintAt(tokens, _x4Rooms, _p(1, 0));
        final midRight = _tintAt(tokens, _x4Rooms, _p(0, 1));
        _assertOuterBand(
          scan,
          origin: (n ~/ 4, 0),
          step: (0, 1),
          tokens: tokens,
          tintBeyond: midTop,
        );
        _assertOuterBand(
          scan,
          origin: (n ~/ 4, n - 1),
          step: (0, -1),
          tokens: tokens,
          tintBeyond: midBottom,
        );
        _assertOuterBand(
          scan,
          origin: (0, n ~/ 4),
          step: (1, 0),
          tokens: tokens,
          tintBeyond: midTop,
        );
        _assertOuterBand(
          scan,
          origin: (n - 1, n ~/ 4),
          step: (-1, 0),
          tokens: tokens,
          tintBeyond: midRight,
        );
      }
    });
  });

  testWidgets('scan: junction centers are pure mortar (all skins) (issue 83)', (
    tester,
  ) async {
    await tester.runAsync(() async {
      for (final tokens in allSkins) {
        for (final (g, rooms) in [(2, _x4Rooms), (2, _t3Rooms)]) {
          final scan = await _render(
            tokens: tokens,
            g: g,
            rooms: rooms,
            seed: null,
          );
          _assertJunctionMortar(scan, _p(1, 1), tokens);
        }
      }
    });
  });

  testWidgets('scan battery: every fixture × every cartoon skin leaks '
      'nothing (issue 83)', (tester) async {
    await tester.runAsync(() async {
      for (final tokens in allSkins) {
        for (final entry in _fixtures.entries) {
          final (g, rooms) = entry.value;
          final page = await _render(
            tokens: tokens,
            g: g,
            rooms: rooms,
            seed: tokens.appBackground,
          );
          final canary = await _render(
            tokens: tokens,
            g: g,
            rooms: rooms,
            seed: _canary,
          );
          _assertLeakFree(page, canary);
        }
      }
    });
  });

  testWidgets('scan battery: interiors are exactly mortar or room tints; '
      'only the donut legacy fallback admits strict-color blends '
      '(issue 83, tightened by 91)', (tester) async {
    await tester.runAsync(() async {
      for (final tokens in allSkins) {
        for (final entry in _fixtures.entries) {
          final (g, rooms) = entry.value;
          final scan = await _render(
            tokens: tokens,
            g: g,
            rooms: rooms,
            seed: null,
          );
          // The donut renders through the legacy per-cell fallback whose
          // anti-aliased arcs blend allowed colors (tint↔mortar↔tint); the
          // blend classifier accepts exactly those 8-bit lerp pairs, never
          // the page. Since issue 94 three fixtures also carry the
          // wrapper-junction ribbon arcs — verified per predicate:
          // lCrook's cell (1, 0) NE (N and E sides same-room with
          // (0, 0) / (1, 1); diagonal (0, 1) is the filler room),
          // wrapCorner's (1, 1) NW and ring's (0, 0) SE — whose quadratic
          // AA blends the same two-color pairs (lCrook's arc tail AA sits
          // at pixel row 160, x = 113, exactly its edge-a tail); every
          // other traced-room fixture keeps tile edges axis-aligned on
          // integer device pixels and stays strictly exact.
          _assertClosedWorld(
            scan,
            tokens,
            strict: !const {
              'donut',
              'wrapCorner',
              'ring',
              'lCrook',
            }.contains(entry.key),
          );
        }
      }
    });
  });

  testWidgets('scan battery: shared and outer wall widths hold across '
      'fixtures and skins (issue 83)', (tester) async {
    await tester.runAsync(() async {
      for (final tokens in allSkins) {
        final crook = await _render(
          tokens: tokens,
          g: 3,
          rooms: _fixtures['lCrook']!.$2,
          seed: null,
        );
        // Vertical boundary col 2 at row 1: r0 | its east filler room.
        _assertMortarRun(
          crook,
          alongX: true,
          center: Offset(2 * _cell * crook.s, 1.5 * _cell * crook.s),
          tokens: tokens,
          tintA: _tintAt(tokens, _fixtures['lCrook']!.$2, _p(1, 1)),
          tintB: _tintAt(tokens, _fixtures['lCrook']!.$2, _p(1, 2)),
        );

        final straight = await _render(
          tokens: tokens,
          g: 4,
          rooms: _fixtures['straight']!.$2,
          seed: null,
        );
        // The same-room edge inside the run (col 1, row 1) tints through
        // with zero inset: no wall, no fringe — just the room's color.
        final runTint = _tintAt(tokens, _fixtures['straight']!.$2, _p(1, 1));
        final edgeX = (1 * _cell * straight.s).round();
        for (var dx = -2; dx <= 2; dx++) {
          expect(
            _pixelAt(straight, edgeX + dx, (1.5 * _cell * straight.s).round()),
            runTint,
            reason: 'same-room tiles abut exactly: no seam at the shared edge',
          );
        }
        // Shared boundary above the run (row 1 at col 1): filler | r0.
        _assertMortarRun(
          straight,
          alongX: false,
          center: Offset(1.5 * _cell * straight.s, 1 * _cell * straight.s),
          tokens: tokens,
          tintA: _tintAt(tokens, _fixtures['straight']!.$2, _p(0, 1)),
          tintB: _tintAt(tokens, _fixtures['straight']!.$2, _p(1, 1)),
        );

        final ring = await _render(
          tokens: tokens,
          g: 3,
          rooms: _fixtures['ring']!.$2,
          seed: null,
        );
        final n = ring.n;
        final ringRooms = _fixtures['ring']!.$2;
        _assertOuterBand(
          ring,
          origin: (n ~/ 2 + 2, 0),
          step: (0, 1),
          tokens: tokens,
          tintBeyond: _tintAt(tokens, ringRooms, _p(0, 1)),
        );
        _assertOuterBand(
          ring,
          origin: (n ~/ 2 + 2, n - 1),
          step: (0, -1),
          tokens: tokens,
          tintBeyond: _tintAt(tokens, ringRooms, _p(2, 1)),
        );
        _assertOuterBand(
          ring,
          origin: (0, n ~/ 2 + 2),
          step: (1, 0),
          tokens: tokens,
          tintBeyond: _tintAt(tokens, ringRooms, _p(1, 0)),
        );
        _assertOuterBand(
          ring,
          origin: (n - 1, n ~/ 2 + 2),
          step: (-1, 0),
          tokens: tokens,
          tintBeyond: _tintAt(tokens, ringRooms, _p(1, 2)),
        );
        // The r1 room's shared boundary with the singleton at (1,1):
        // vertical col 2 at row 1: filler | r1.
        _assertMortarRun(
          ring,
          alongX: true,
          center: Offset(2 * _cell * ring.s, 1.5 * _cell * ring.s),
          tokens: tokens,
          tintA: _tintAt(tokens, ringRooms, _p(1, 1)),
          tintB: _tintAt(tokens, ringRooms, _p(1, 2)),
        );

        final single = await _render(
          tokens: tokens,
          g: 3,
          rooms: _fixtures['single']!.$2,
          seed: null,
        );
        // Both shared sides of the single-cell room: behind | ahead.
        final roomsSingle = _fixtures['single']!.$2;
        _assertMortarRun(
          single,
          alongX: true,
          center: Offset(1 * _cell * single.s, 1.5 * _cell * single.s),
          tokens: tokens,
          tintA: _tintAt(tokens, roomsSingle, _p(1, 0)),
          tintB: _tintAt(tokens, roomsSingle, _p(1, 1)),
        );
        _assertMortarRun(
          single,
          alongX: true,
          center: Offset(2 * _cell * single.s, 1.5 * _cell * single.s),
          tokens: tokens,
          tintA: _tintAt(tokens, roomsSingle, _p(1, 1)),
          tintB: _tintAt(tokens, roomsSingle, _p(1, 2)),
        );
        _assertMortarRun(
          single,
          alongX: false,
          center: Offset(1.5 * _cell * single.s, 2 * _cell * single.s),
          tokens: tokens,
          tintA: _tintAt(tokens, roomsSingle, _p(1, 1)),
          tintB: _tintAt(tokens, roomsSingle, _p(2, 1)),
        );

        final plate = await _render(
          tokens: tokens,
          g: 2,
          rooms: _fixtures['plate2x2']!.$2,
          seed: null,
        );
        // One room covering the whole board: the full plate bands, and the
        // interior is one seamless tint (no same-room seams anywhere).
        _assertOuterBand(
          plate,
          origin: (n ~/ 2, 0),
          step: (0, 1),
          tokens: tokens,
          tintBeyond: _tintAt(tokens, _fixtures['plate2x2']!.$2, _p(0, 1)),
        );
        expect(
          _pixelAt(plate, plate.n ~/ 2, plate.n ~/ 2),
          _tintAt(tokens, _fixtures['plate2x2']!.$2, _p(0, 0)),
          reason: 'the full-plate board interior is its room tint, seamless',
        );
      }
    });
  });

  testWidgets('scan: T-junction pockets are mortar, never the page '
      '(issue 83)', (tester) async {
    await tester.runAsync(() async {
      for (final tokens in allSkins) {
        final page = await _render(
          tokens: tokens,
          g: 2,
          rooms: _t3Rooms,
          seed: tokens.appBackground,
        );
        final canary = await _render(
          tokens: tokens,
          g: 2,
          rooms: _t3Rooms,
          seed: _canary,
        );
        _assertLeakFree(page, canary);
        _assertJunctionMortar(page, _p(1, 1), tokens);
      }
    });
  });

  testWidgets('scan: the outer border band is one solid mortar line, no dot '
      'band (issue 83)', (tester) async {
    await tester.runAsync(() async {
      for (final tokens in allSkins) {
        final (g, rooms) = _fixtures['ring']!;
        final ring = await _render(
          tokens: tokens,
          g: g,
          rooms: rooms,
          seed: null,
        );
        final n = ring.n;
        // March the whole border ring, skipping the rounded corner notches
        // (outside the plate by design): every pixel of the four outer
        // bands is exactly mortar; no leak color inside the border band.
        final notch = (tokens.roomRadius * ring.s).ceil();
        for (var i = notch; i < n - notch; i++) {
          for (final (x, y) in [(i, 0), (i, n - 1), (0, i), (n - 1, i)]) {
            expect(
              _pixelAt(ring, x, y),
              tokens.mortarColor.toARGB32(),
              reason: 'outer border pixel ($x, $y) is not mortar',
            );
          }
          for (final (x, y) in [
            (i, n ~/ 3),
            (i, 2 * n ~/ 3),
            (n ~/ 3, i),
            (2 * n ~/ 3, i),
          ]) {
            // Never-painted sentinels: the board paints mortar + tints
            // only. The canary travels with every skin as the belt. Issue
            // 97 returned candy's page to the sky (≠ mortar ≠ tints), so
            // the page color is a valid candy sentinel again — the
            // issue-86 white page (== candy's white mortar) needed the
            // canary-only blind-spot workaround; sticker/comic always had
            // a distinct page sentinel.
            expect(
              _pixelAt(ring, x, y),
              isNot(anyOf(_canary.toARGB32(), tokens.appBackground.toARGB32())),
              reason:
                  'no leak color may sit inside the border band at ($x, $y)',
            );
          }
        }
        expect(
          _pixelAt(ring, n ~/ 4, n ~/ 4),
          _tintAt(tokens, rooms, _p(0, 0)),
          reason: 'the tile tint begins inside the border band',
        );
      }
    });
  });

  testWidgets('scan: plate corners stay covered on the full-plate board '
      '(issue 83)', (tester) async {
    await tester.runAsync(() async {
      for (final tokens in allSkins) {
        final (g, rooms) = _fixtures['plate2x2']!;
        final page = await _render(
          tokens: tokens,
          g: g,
          rooms: rooms,
          seed: tokens.appBackground,
        );
        final canary = await _render(
          tokens: tokens,
          g: g,
          rooms: rooms,
          seed: _canary,
        );
        // No page (and no canary) shows through anywhere in the plate
        // region, rounded corners included: one device pixel past the
        // plate's arc the plate is already mortar.
        _assertLeakFree(page, canary);
        _assertClosedWorld(page, tokens, strict: true);
        // The corner band: along the 45° diagonal the plate's arc sits at
        // ~(1 − 1/√2)·r device px from the corner; any pixel between that
        // arc and the tile's corner (device width·s) is exact plate mortar.
        // (Candy's 14/4 pair leaves no sliver — its tile corner reaches past
        // the arc, which is the pairing the issue verified, unaltered.)
        final arcCoord = (1 - math.sqrt(2) / 2) * tokens.roomRadius * page.s;
        final tileEdge = (tokens.roomLineWidth * page.s).round();
        for (var k = arcCoord.ceil(); k < tileEdge; k++) {
          expect(
            _pixelAt(page, k, k),
            tokens.mortarColor.toARGB32(),
            reason:
                'plate corner sliver pixel ($k, $k) along the diagonal '
                'is not mortar',
          );
        }
        expect(
          _pixelAt(page, tileEdge, tileEdge),
          _tintAt(tokens, rooms, _p(0, 0)),
          reason:
              'the room tint begins exactly one lineWidth inside the '
              'map corner',
        );
      }
    });
  });

  testWidgets('scan: candy token pairing survives the layered repaint '
      '(issue 83)', (tester) async {
    await tester.runAsync(() async {
      // Candy keeps its design (radius 14, width 4): verify it, don't alter
      // it — leak-free junctions, border and corners with candy's tokens.
      expect(candyTokens.roomRadius, 14.0);
      expect(candyTokens.roomLineWidth, 4.0);
      expect(candyTokens.mortarColor, const Color(0xFFFFFFFF));
      for (final (g, rooms) in [_fixtures['t3']!, _fixtures['plate2x2']!]) {
        final page = await _render(
          tokens: candyTokens,
          g: g,
          rooms: rooms,
          seed: candyTokens.appBackground,
        );
        final canary = await _render(
          tokens: candyTokens,
          g: g,
          rooms: rooms,
          seed: _canary,
        );
        _assertLeakFree(page, canary);
        _assertClosedWorld(page, candyTokens, strict: true);
      }
      final x4 = await _render(
        tokens: candyTokens,
        g: 2,
        rooms: _x4Rooms,
        seed: null,
      );
      _assertJunctionMortar(x4, _p(1, 1), candyTokens);
    });
  });

  testWidgets('scan composite: plate + tiles + wall strokes together leak '
      'nothing across fixtures and skins (issue 83)', (tester) async {
    await tester.runAsync(() async {
      for (final tokens in allSkins) {
        for (final entry in _fixtures.entries) {
          final (g, rooms) = entry.value;
          final page = await _render(
            tokens: tokens,
            g: g,
            rooms: rooms,
            seed: tokens.appBackground,
            withStrokes: true,
          );
          final canary = await _render(
            tokens: tokens,
            g: g,
            rooms: rooms,
            seed: _canary,
            withStrokes: true,
          );
          _assertLeakFree(page, canary);
        }
      }
    });
  });

  testWidgets('scan: the victim tile edges show mortar + stroke, never '
      'victim colors, on all cartoon skins (issue 90)', (tester) async {
    await tester.runAsync(() async {
      for (final tokens in allSkins) {
        final scan = await _render(
          tokens: tokens,
          g: 5,
          rooms: _victimRooms,
          seed: null,
          withStrokes: true,
          victim: _p(0, 0),
        );
        _assertVictimEdgeMortar(
          scan,
          tokens: tokens,
          cellS: (5 * _cell * scan.s).round(),
          origin: (0, 0),
        );
      }
    });
  });

  testWidgets('widget-pumped victim cell matches the tile insets in raster '
      'on all cartoon skins (issue 90)', (tester) async {
    const dpr = 4.0;
    tester.view.physicalSize = const Size(1280, 2276);
    tester.view.devicePixelRatio = dpr;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final tokens in allSkins) {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: SkinScope(
                tokens: tokens,
                child: RepaintBoundary(
                  key: const Key('victim_scan_boundary'),
                  child: BoardView(
                    murderCase: MurderCase(
                      seed: 90,
                      difficulty: Difficulty.easy,
                      rooms: _victimRooms,
                      objects: const [],
                      suspects: [
                        for (var i = 0; i < 5; i++)
                          Suspect(id: 's$i', name: 'S$i'),
                      ],
                      victimPos: _p(0, 0),
                      murdererId: 's0',
                      clues: const [],
                      solution: {'s0': _p(1, 0)},
                    ),
                    placed: const {},
                    xMarks: const {},
                    selectedSuspectId: null,
                    onCellTap: (_) {},
                    onCellDrag: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The boundary wraps the board: the raster's origin is the victim
      // cell's top-left corner, at one device pixel per pixelRatio 1/dpr.
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const Key('victim_scan_boundary')),
      );
      final image = (await tester.runAsync(
        () => boundary.toImage(pixelRatio: dpr),
      ))!;
      final data = await tester.runAsync(image.toByteData);
      final bytes = data!.buffer.asUint8List();
      image.dispose();
      final scan = _Scan(
        bytes: bytes,
        n: image.width,
        s: dpr,
        region: ui.RRect.fromRectAndRadius(
          ui.Rect.fromLTWH(
            0,
            0,
            image.width.toDouble(),
            image.height.toDouble(),
          ),
          ui.Radius.circular(tokens.roomRadius * dpr),
        ),
      );
      _assertVictimEdgeMortar(
        scan,
        tokens: tokens,
        cellS: (320.0 * dpr / 5).round(),
        origin: (0, 0),
      );
    }
  });

  testWidgets('scan: the retuned victim backdrop reaches the raster — both '
      'pair colors appear exactly and the old pair is gone, on every '
      'cartoon skin (issue 102)', (tester) async {
    await tester.runAsync(() async {
      // The pre-#102 pastel pair (candy #FFB8B8/#C2435A,
      // sticker+comic #FFC9C9/#F47C7C) must not survive anywhere in the
      // victim tile.
      const oldPair = {0xFFFFB8B8, 0xFFFFC9C9, 0xFFC2435A, 0xFFF47C7C};
      for (final tokens in allSkins) {
        final scan = await _render(
          tokens: tokens,
          g: 2,
          rooms: _roomsFor(2, {
            'rv': [_p(0, 0)],
          }),
          seed: tokens.mortarColor,
          victim: _p(0, 0),
        );
        // Scan the victim tile's inset rect (roomTileInsets: full
        // lineWidth on the outer N/W edges, half on the E/S boundaries),
        // eroded by 2 device px to skip AA fringes.
        final lw = tokens.roomLineWidth;
        final s = _scaleFor(tokens);
        final left = (lw * s).round() + 2;
        final top = (lw * s).round() + 2;
        final right = ((40 - lw / 2) * s).round() - 2;
        final bottom = ((40 - lw / 2) * s).round() - 2;
        final fill = tokens.victimFill.toARGB32();
        final stripe = tokens.victimStripeColor.toARGB32();
        var fillCount = 0;
        var stripeCount = 0;
        var oldCount = 0;
        for (var y = top; y < bottom; y++) {
          for (var x = left; x < right; x++) {
            final p = _pixelAt(scan, x, y);
            if (p == fill) fillCount++;
            if (p == stripe) stripeCount++;
            if (oldPair.contains(p)) oldCount++;
          }
        }
        expect(
          fillCount,
          greaterThan(0),
          reason:
              '${tokens.skin}: the retuned victim fill '
              '${tokens.victimFill} never reaches the raster',
        );
        expect(
          stripeCount,
          greaterThan(0),
          reason:
              '${tokens.skin}: the retuned victim stripes '
              '${tokens.victimStripeColor} never reach the raster',
        );
        expect(
          oldCount,
          0,
          reason: '${tokens.skin}: old victim pair colors still in the raster',
        );
      }
    });
  });

  testWidgets('scan: classic paints the retuned light error fill and dark '
      'keeps its error container — raster matches the tokens (issue 102)', (
    tester,
  ) async {
    const dpr = 4.0;
    tester.view.physicalSize = const Size(1280, 2276);
    tester.view.devicePixelRatio = dpr;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final brightness in Brightness.values) {
      final theme = brightness == Brightness.dark
          ? AppTheme.dark
          : AppTheme.light;
      final tokens = skinTokensFor(SkinSetting.classic, theme.colorScheme);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: SkinScope(
                tokens: tokens,
                child: RepaintBoundary(
                  key: const Key('victim_scan_boundary_classic'),
                  child: BoardView(
                    murderCase: MurderCase(
                      seed: 90,
                      difficulty: Difficulty.easy,
                      rooms: _victimRooms,
                      objects: const [],
                      suspects: [
                        for (var i = 0; i < 5; i++)
                          Suspect(id: 's$i', name: 'S$i'),
                      ],
                      victimPos: _p(0, 0),
                      murdererId: 's0',
                      clues: const [],
                      solution: {'s0': _p(1, 0)},
                    ),
                    placed: const {},
                    xMarks: const {},
                    selectedSuspectId: null,
                    onCellTap: (_) {},
                    onCellDrag: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const Key('victim_scan_boundary_classic')),
      );
      final image = (await tester.runAsync(
        () => boundary.toImage(pixelRatio: dpr),
      ))!;
      final data = await tester.runAsync(image.toByteData);
      final bytes = data!.buffer.asUint8List();
      final width = image.width;
      image.dispose();
      // The victim cell is 64 logical px (320/5) = 256 device px wide;
      // the border band is 2.5 logical = 10 device px and the centered
      // sprite starts at (256 - 160) / 2 = 48 device px — sample the
      // fill-only corner block (12..46 device px).
      int pixelAt(int x, int y) {
        final i = (y * width + x) * 4;
        return bytes[i + 3] << 24 | // A
            bytes[i] << 16 | // R
            bytes[i + 1] << 8 | // G
            bytes[i + 2]; // B
      }

      final fill = tokens.victimFill.toARGB32();
      var fillCount = 0;
      for (var y = 12; y < 46; y++) {
        for (var x = 12; x < 46; x++) {
          if (pixelAt(x, y) == fill) fillCount++;
        }
      }
      expect(
        fillCount,
        greaterThan(0),
        reason:
            'classic ${brightness.name}: the retuned victim fill '
            '${tokens.victimFill} never reaches the raster',
      );
      if (brightness == Brightness.dark) {
        // Dark keeps the error container: the light scheme's error must
        // not leak into the dark victim cell.
        final lightError = AppTheme.light.colorScheme.error.toARGB32();
        var lightLeak = 0;
        for (var y = 12; y < 46; y++) {
          for (var x = 12; x < 46; x++) {
            if (pixelAt(x, y) == lightError) lightLeak++;
          }
        }
        expect(
          lightLeak,
          0,
          reason:
              'classic dark: the light error fill leaked into the '
              'victim cell — dark must keep its own fill',
        );
      }
    }
  });

  testWidgets('scan: wrapper junction pockets are absorbed by the exact-A '
      'tile union; non-wrapper junctions keep the mortar pocket (issue 101, '
      'amends 90/91/94)', (tester) async {
    await tester.runAsync(() async {
      // Differential decomposition: the absorbed pocket is a fill-layer
      // fact — the junction pocket shows the wrapper tint in the fill-only
      // raster and the stroke cannot cover the pocket corner (its own arc
      // stays ≥ radius/4 away) — so both rasters must assert it. The
      // silhouette probes (tangential band-edge arcs) run on the fill.
      for (final tokens in allSkins) {
        final (g, rooms) = _fixtures['wrapCorner']!;
        final fillOnly = await _render(
          tokens: tokens,
          g: g,
          rooms: rooms,
          seed: null,
        );
        final composite = await _render(
          tokens: tokens,
          g: g,
          rooms: rooms,
          seed: null,
          withStrokes: true,
        );
        // The fixture's two wrapper junctions: cell (1, 1)'s NW at vertex
        // (1, 1) and its SE at vertex (2, 2) — the pocket is absorbed at
        // both, on both layers.
        for (final scan in [fillOnly, composite]) {
          _assertPocketExactA(
            scan,
            vertex: _p(1, 1),
            tokens: tokens,
            dRow: -1,
            dCol: -1,
            wrapperTint: _tintAt(tokens, rooms, _p(1, 1)),
            arcs: identical(scan, fillOnly),
          );
          _assertPocketExactA(
            scan,
            vertex: _p(2, 2),
            tokens: tokens,
            dRow: 1,
            dCol: 1,
            wrapperTint: _tintAt(tokens, rooms, _p(1, 1)),
            arcs: identical(scan, fillOnly),
          );
        }
        // The ring fixture's (1, 1) junction (cell (0, 0)'s SE) and the
        // lCrook fixture's (1, 1) junction (cell (1, 0)'s NE — the room
        // wraps the corner with the filler diagonal) are the same wrapper
        // class: the pocket is absorbed there. The t3 T junction keeps the
        // #82 mortar pocket.
        final (lg, lrooms) = _fixtures['lCrook']!;
        final lscan = await _render(
          tokens: tokens,
          g: lg,
          rooms: lrooms,
          seed: null,
          withStrokes: true,
        );
        _assertPocketExactA(
          lscan,
          vertex: _p(1, 1),
          tokens: tokens,
          dRow: -1,
          dCol: 1,
          wrapperTint: _tintAt(tokens, lrooms, _p(1, 0)),
          arcs: false,
        );
        final t3 = await _render(
          tokens: tokens,
          g: 2,
          rooms: _t3Rooms,
          seed: null,
          withStrokes: true,
        );
        _assertJunctionMortar(t3, _p(1, 1), tokens);
        final (rg, rrooms) = _fixtures['ring']!;
        final rscan = await _render(
          tokens: tokens,
          g: rg,
          rooms: rrooms,
          seed: null,
          withStrokes: true,
        );
        _assertPocketExactA(
          rscan,
          vertex: _p(1, 1),
          tokens: tokens,
          dRow: 1,
          dCol: 1,
          wrapperTint: _tintAt(tokens, rrooms, _p(0, 0)),
          arcs: false,
        );
      }
    });
  });

  testWidgets('scan: wrapper junction hugs the band edges tangentially, '
      'four exits clean on all skins (issue 101, amends 91/94)', (
    tester,
  ) async {
    await tester.runAsync(() async {
      for (final tokens in allSkins) {
        final (g, rooms) = _fixtures['wrapCorner']!;
        final wrapperTint = _tintAt(tokens, rooms, _p(1, 1));
        final fillOnly = await _render(
          tokens: tokens,
          g: g,
          rooms: rooms,
          seed: null,
        );
        final composite = await _render(
          tokens: tokens,
          g: g,
          rooms: rooms,
          seed: null,
          withStrokes: true,
        );
        // The pocket is absorbed (both layers) and the fill's boundary
        // hugging the two band edges is the tangential exact-A quadratic.
        _assertPocketExactA(
          fillOnly,
          vertex: _p(1, 1),
          tokens: tokens,
          dRow: -1,
          dCol: -1,
          wrapperTint: wrapperTint,
          arcs: true,
        );
        _assertPocketExactA(
          composite,
          vertex: _p(1, 1),
          tokens: tokens,
          dRow: -1,
          dCol: -1,
          wrapperTint: wrapperTint,
          arcs: false,
        );
        // The boundary-edge exits (issue 91): both wall bands keep their
        // designed widths — measured on the COMPOSITE at the arms' midpoints
        // (half a cell from the vertex): the fill layer carries the
        // tangential exact-A wedge into the band at the wrapper corner by
        // design (the owner-approved pinch — the tile hugs the band edges
        // tangentially, and the stroke's arc rides the outer edge), so the
        // width cross-section only holds clear of the arc, half a cell out.
        final cx = (1 * _cell * composite.s).round();
        final cy = (1 * _cell * composite.s).round();
        final cellS = (_cell * composite.s).round();
        _assertMortarRun(
          composite,
          alongX: true,
          center: Offset(cx.toDouble(), (cy - cellS * 0.5).toDouble()),
          tokens: tokens,
          tintA: _tintAt(tokens, rooms, _p(0, 0)),
          tintB: _tintAt(tokens, rooms, _p(0, 1)),
        );
        _assertMortarRun(
          composite,
          alongX: false,
          center: Offset((cx - cellS * 0.5).toDouble(), cy.toDouble()),
          tokens: tokens,
          tintA: _tintAt(tokens, rooms, _p(0, 0)),
          tintB: _tintAt(tokens, rooms, _p(1, 0)),
        );
      }
    });
  });

  testWidgets('scan: the exact-A arc bounds the junction pocket, four exits '
      'clean, fill + composite, on all skins (issue 101, amends 94)', (
    tester,
  ) async {
    await tester.runAsync(() async {
      for (final tokens in allSkins) {
        final (g, rooms) = _fixtures['wrapCorner']!;
        final wrapperTint = _tintAt(tokens, rooms, _p(1, 1));
        final fillOnly = await _render(
          tokens: tokens,
          g: g,
          rooms: rooms,
          seed: null,
        );
        final composite = await _render(
          tokens: tokens,
          g: g,
          rooms: rooms,
          seed: null,
          withStrokes: true,
        );
        // The pocket is absorbed at both wrapper junctions (both layers);
        // the fill's boundary is the tangential exact-A quadratic (fill
        // layer). The #82-era junction mortar pocket is gone at wrapper
        // corners only — X/T/crook/straight junctions keep it (checked in
        // the issue 83 battery).
        for (final (scan, arcs) in [(fillOnly, true), (composite, false)]) {
          _assertPocketExactA(
            scan,
            vertex: _p(1, 1),
            tokens: tokens,
            dRow: -1,
            dCol: -1,
            wrapperTint: wrapperTint,
            arcs: arcs,
          );
          _assertPocketExactA(
            scan,
            vertex: _p(2, 2),
            tokens: tokens,
            dRow: 1,
            dCol: 1,
            wrapperTint: wrapperTint,
            arcs: arcs,
          );
        }
        // The two boundary-edge exits keep the designed wall widths on the
        // composite, measured at the arms' midpoints (half a cell from the
        // vertex — clear of the approved tangential wedge: the fill hugs
        // the band edges into the band at the wrapper corner by design).
        final cx = (1 * _cell * composite.s).round();
        final cy = (1 * _cell * composite.s).round();
        final cellS = (_cell * composite.s).round();
        _assertMortarRun(
          composite,
          alongX: true,
          center: Offset(cx.toDouble(), (cy - cellS * 0.5).toDouble()),
          tokens: tokens,
          tintA: _tintAt(tokens, rooms, _p(0, 0)),
          tintB: _tintAt(tokens, rooms, _p(0, 1)),
        );
        _assertMortarRun(
          composite,
          alongX: false,
          center: Offset((cx - cellS * 0.5).toDouble(), cy.toDouble()),
          tokens: tokens,
          tintA: _tintAt(tokens, rooms, _p(0, 0)),
          tintB: _tintAt(tokens, rooms, _p(1, 0)),
        );
      }
    });
  });

  testWidgets('scan A/B: square (aef0cac), K spike (333868b/a832cc0), L-step '
      '(6303b25), ribbon arc (fix) at the wrapCorner junction, fill + '
      'composite (issues 91/94)', (tester) async {
    await tester.runAsync(() async {
      for (final tokens in allSkins) {
        final (g, rooms) = _fixtures['wrapCorner']!;
        final wrapperTint = _tintAt(tokens, rooms, _p(1, 1));
        final mortar = tokens.mortarColor.toARGB32();

        for (final withStrokes in [false, true]) {
          final square = await _renderSpikedVariant(
            tokens,
            _TileVariant.square,
            withStrokes: withStrokes,
          );
          final spike = await _renderSpikedVariant(
            tokens,
            _TileVariant.spikeK,
            withStrokes: withStrokes,
          );
          final lStep = await _renderSpikedVariant(
            tokens,
            _TileVariant.lStep,
            withStrokes: withStrokes,
          );
          final fix = await _render(
            tokens: tokens,
            g: g,
            rooms: rooms,
            seed: null,
            withStrokes: withStrokes,
          );
          expect(
            {square.n, spike.n, lStep.n, fix.n}.length,
            1,
            reason: 'same raster per leg',
          );
          final s = _scaleFor(tokens);
          final cx = (1 * _cell * s).round();
          final cy = (1 * _cell * s).round();
          final half = (tokens.roomLineWidth * s / 2).round();
          // Pre-#90 (square corner): no pocket at all — wrapper tint sits
          // over the junction (the aef0cac defect class; absent from the
          // three recessed states, which all keep the pocket mortar).
          expect(
            _pixelAt(square, cx + 1, cy + 1),
            wrapperTint,
            reason: 'the square corner fills the junction pocket (aef0cac)',
          );
          expect(
            _pixelAt(spike, cx + 1, cy + 1),
            mortar,
            reason: 'the K spike keeps the pocket',
          );
          expect(
            _pixelAt(lStep, cx + 1, cy + 1),
            mortar,
            reason: 'the L step keeps the pocket',
          );
          // The exact-A fix (the real painter): the tile union absorbs the
          // pocket — the junction quarter toward the wrapper carries the
          // tint (like the square corner here)...
          expect(
            _pixelAt(fix, cx + 1, cy + 1),
            wrapperTint,
            reason:
                'the exact-A union covers the pocket quarter toward '
                'the owning tile',
          );
          // ...the spike's thorn class stays reproduced on the historical
          // legs: the bare k-recess leaves mortar beyond the pocket edge
          // (the owner's thorn, 23px sticker / 14-15px comic-candy class) —
          // on both same-room seams.
          expect(
            _pixelAt(spike, cx + half + 2, cy + 1),
            mortar,
            reason:
                'the K spike: mortar beyond the pocket edge on the '
                'north seam',
          );
          expect(
            _pixelAt(spike, cx + 1, cy + half + 2),
            mortar,
            reason:
                'the K spike: mortar beyond the pocket edge on the '
                'west seam',
          );
          // The L-step leg reproduces today's square step: tint resuming
          // at the pocket edge on the seam rows, square-cornered through
          // the pocket's inner corner.
          expect(
            _pixelAt(lStep, cx + half + 2, cy + 1),
            wrapperTint,
            reason:
                'the L step resumes at the pocket edge (the square '
                'step the fix removes)',
          );
          expect(
            _pixelAt(lStep, cx + half, cy + half),
            wrapperTint,
            reason: 'the L step covers from the pocket inner corner',
          );
          // The exact-A fix is pairwise distinguished from every other
          // state: the point just NW of the junction, one pixel into the
          // two-seam corner — solid plate under all three historical
          // recesses (outside their rects, inside their lenses/pockets) —
          // carries the wrapper tint only under the fix: its west-band-edge
          // wedge (the tangential exact-A fill) covers it.
          expect(
            _pixelAt(fix, cx - 1, cy + 1),
            wrapperTint,
            reason:
                'the exact-A west-arm wedge covers the two-seam corner '
                'pixel (all recessed states leave it plate)',
          );
          expect(
            _pixelAt(square, cx - 1, cy + 1),
            mortar,
            reason:
                'the square corner leaves the beyond-rect corner pixel '
                'plate (outside its cell rect)',
          );
          expect(
            _pixelAt(spike, cx - 1, cy + 1),
            mortar,
            reason:
                'the K spike keeps it plate (outside its rect, in its '
                'lens)',
          );
          expect(
            _pixelAt(lStep, cx - 1, cy + 1),
            mortar,
            reason:
                'the L step keeps it plate (outside its rect, in its '
                'pocket)',
          );
          // The exact-A probe bounds the fill on every layer of this leg.
          _assertPocketExactA(
            fix,
            vertex: _p(1, 1),
            tokens: tokens,
            dRow: -1,
            dCol: -1,
            wrapperTint: wrapperTint,
            arcs: !withStrokes,
          );
        }
      }
    });
  });
}
