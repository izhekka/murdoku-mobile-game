// Heavy raster battery (issue 105): skipped by intermediate runs
// (`flutter test --exclude-tags=raster`); the final `make quality` gate
// still executes it.
@Tags(['raster'])
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:murdoku/core/skins.dart';
import 'package:murdoku/core/theme.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/models.dart';
import 'package:murdoku/l10n/generated/app_localizations.dart';
import 'package:murdoku/ui/widgets/avatar.dart';
import 'package:murdoku/ui/widgets/board_view.dart';
import 'package:murdoku/ui/widgets/item_sprite.dart';

/// Issue 131 render-path proofs on raw pixels (no widget-tree rects): the
/// notes marks paint as avatars in the fixed bottom-left-filled 3x3 slots,
/// furniture in a marked cell demotes to the small top-left sprite, and
/// the occupancy fill renders next to a placed guest on classic and on a
/// cartoon skin (issue 138: it no longer turns off while Notes is on).
final MurderCase fixture = generateCase(difficulty: Difficulty.easy, seed: 3);

const _captureKey = Key('notes_pixel_capture');

// Board side 320 logical px at dpr 1, captured at pixelRatio 2.
const double _cellLogical = 64;
const int _pxWidth = 640;

/// The first furniture-free non-victim cell of [c].
Pos _cleanCell(MurderCase c) => [
  for (var row = 0; row < c.gridSize; row++)
    for (var col = 0; col < c.gridSize; col++)
      if (c.objects.every((o) => o.pos != (row: row, col: col)) &&
          (row: row, col: col) != c.victimPos)
        (row: row, col: col),
].first;

/// The first same-row cell of [pos] that is free of guest/victim rules.
Pos _peerOf(Pos pos, MurderCase c) => [
  for (var col = 0; col < c.gridSize; col++)
    if ((row: pos.row, col: col) != pos &&
        (row: pos.row, col: col) != c.victimPos)
      (row: pos.row, col: col),
].first;

/// The first cell outside [pos]'s row and column, not the victim.
Pos _controlCell(Pos pos, MurderCase c) => [
  for (var row = 0; row < c.gridSize; row++)
    for (var col = 0; col < c.gridSize; col++)
      if (row != pos.row &&
          col != pos.col &&
          (row: row, col: col) != c.victimPos)
        (row: row, col: col),
].first;

/// The first cell whose NORTH neighbor sits in the same room (an interior
/// cell edge: no wall stroke runs there, so a dash probe along it can only
/// match the dashed outline), not the victim.
Pos _interiorEdgeCell(MurderCase c) => [
  for (var row = 1; row < c.gridSize; row++)
    for (var col = 0; col < c.gridSize; col++)
      if ((row: row, col: col) != c.victimPos &&
          c.rooms.indexWhere((r) => r.contains((row: row, col: col))) ==
              c.rooms.indexWhere((r) => r.contains((row: row - 1, col: col))))
        (row: row, col: col),
].first;

Rect _cellPx(Pos pos) => Rect.fromLTWH(
  pos.col * _cellLogical * 2,
  pos.row * _cellLogical * 2,
  _cellLogical * 2,
  _cellLogical * 2,
);

Future<void> _pumpMarks(
  WidgetTester tester, {
  Map<String, Pos> placed = const {},
  Map<String, Set<Pos>> notes = const {},
  SkinTokens? tokens,
  Brightness? brightness,
}) async {
  tester.view.physicalSize = const Size(320, 569);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  Widget board() => RepaintBoundary(
    key: _captureKey,
    child: BoardView(
      murderCase: fixture,
      placed: placed,
      xMarks: const {},
      notes: notes,
      selectedSuspectId: null,
      onCellTap: (_) {},
      onCellDrag: (_) {},
    ),
  );

  await tester.pumpWidget(
    MaterialApp(
      theme: brightness == null ? null : ThemeData(brightness: brightness),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MediaQuery(
        data: const MediaQueryData(),
        child: Scaffold(
          body: Center(
            child: tokens == null
                ? board()
                : SkinScope(tokens: tokens, child: board()),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Rasterizes the board boundary at dpr 2 and returns the premultiplied
/// RGBA bytes. `toImage` submits to the real IO task queue, which the
/// fake-async test zone forbids: run the capture in runAsync (like the
/// golden matchers' captureImage does).
Future<Uint8List> _capture(WidgetTester tester) async {
  late Uint8List bytes;
  await tester.runAsync(() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(_captureKey),
    );
    final image = await boundary.toImage(pixelRatio: 2.0);
    bytes = Uint8List.fromList(
      (await image.toByteData())!.buffer.asUint8List(),
    );
    image.dispose();
  });
  return bytes;
}

/// Pixels in [px] whose RGB matches [rgb] within [tol] and that are
/// effectively opaque.
int _countColor(Uint8List bytes, Rect px, int rgb, {int tol = 12}) {
  final tr = (rgb >> 16) & 0xFF;
  final tg = (rgb >> 8) & 0xFF;
  final tb = rgb & 0xFF;
  var count = 0;
  for (var y = px.top.round(); y < px.bottom.round(); y++) {
    for (var x = px.left.round(); x < px.right.round(); x++) {
      final i = (y * _pxWidth + x) * 4;
      if (bytes[i + 3] > 200 &&
          (bytes[i] - tr).abs() <= tol &&
          (bytes[i + 1] - tg).abs() <= tol &&
          (bytes[i + 2] - tb).abs() <= tol) {
        count++;
      }
    }
  }
  return count;
}

/// Pixels in [px] whose RGBA differs between the two captures by more than
/// [tol] on any channel.
int _countDiffering(Uint8List a, Uint8List b, Rect px, {int tol = 6}) {
  var count = 0;
  for (var y = px.top.round(); y < px.bottom.round(); y++) {
    for (var x = px.left.round(); x < px.right.round(); x++) {
      final i = (y * _pxWidth + x) * 4;
      if ((a[i] - b[i]).abs() > tol ||
          (a[i + 1] - b[i + 1]).abs() > tol ||
          (a[i + 2] - b[i + 2]).abs() > tol ||
          (a[i + 3] - b[i + 3]).abs() > tol) {
        count++;
      }
    }
  }
  return count;
}

void main() {
  testWidgets('one mark paints the bottom-left slot, not the top-left '
      '(issue 131)', (tester) async {
    final cell = _cleanCell(fixture);
    await _pumpMarks(
      tester,
      notes: {
        's0': {cell},
      },
    );
    final bytes = await _capture(tester);
    final slot = _cellPx(cell).width / 3;
    final s0 = suspectColor(fixture.suspects.indexWhere((s) => s.id == 's0'))
        .toARGB32();
    expect(
      _countColor(
        bytes,
        Rect.fromLTWH(
          _cellPx(cell).left,
          _cellPx(cell).bottom - slot,
          slot,
          slot,
        ),
        s0,
      ),
      greaterThan(20),
      reason: 'the mark avatar paints in the bottom-left slot',
    );
    expect(
      _countColor(
        bytes,
        Rect.fromLTWH(_cellPx(cell).left, _cellPx(cell).top, slot, slot),
        s0,
      ),
      0,
      reason: 'the top-left slot stays empty',
    );
  });

  testWidgets('furniture under notes stays centered at full size — no '
      'top-left mini sprite (issue 138)', (tester) async {
    final obj = fixture.objects.first;
    final cellPx = _cellPx(obj.pos);
    // Tight corner probe: the centered sprite's top edge starts ~26 capture
    // px in, so a 16px corner can only carry the (removed) mini sprite.
    final topLeft = Rect.fromLTWH(cellPx.left + 2, cellPx.top + 2, 16, 16);
    final center = Rect.fromCenter(
      center: cellPx.center,
      width: 40,
      height: 40,
    );
    await _pumpMarks(
      tester,
      notes: {
        's0': {obj.pos},
      },
    );
    final noted = await _capture(tester);
    final scheme = Theme.of(tester.element(find.byKey(_captureKey)))
        .colorScheme;
    final spriteInk = scheme.onSurface.toARGB32();
    expect(
      _countColor(noted, topLeft, spriteInk, tol: 40),
      0,
      reason:
          'no mini sprite appears top-left when a mark shares the cell '
          '(issue 138 removes the underlay); the corner carries only the '
          'dimmed fill',
    );
    expect(
      _countColor(noted, center, spriteInk, tol: 40),
      greaterThan(100),
      reason:
          'the item keeps rendering centered at full size under the '
          'marks',
    );
  });

  testWidgets('a placed guest on an item keeps the full-size item under the '
      'avatar (issue 138)', (tester) async {
    final seat = fixture.objects.firstWhere((o) => o.occupiable);
    final guest = fixture.suspects[1].id;
    final cellPx = _cellPx(seat.pos);
    // Tight corner probe (see the notes variant above).
    final topLeft = Rect.fromLTWH(cellPx.left + 2, cellPx.top + 2, 16, 16);
    await _pumpMarks(tester, placed: {guest: seat.pos});
    final occupied = await _capture(tester);
    final scheme = Theme.of(tester.element(find.byKey(_captureKey)))
        .colorScheme;
    final spriteInk = scheme.onSurface.toARGB32();
    final avatar = suspectColor(
      fixture.suspects.indexWhere((s) => s.id == guest),
    ).toARGB32();
    expect(
      _countColor(occupied, topLeft, spriteInk, tol: 40),
      0,
      reason:
          'no mini sprite appears top-left when a guest shares the cell '
          '(issue 138 removes the underlay)',
    );
    expect(
      _countColor(occupied, cellPx, avatar, tol: 24),
      greaterThan(100),
      reason: 'the avatar paints over the item cell',
    );
    // The avatar covers the sprite's center, so the full-size claim is a
    // widget-tree one: exactly one item sprite in the cell, at the same
    // size the plain item cell renders.
    final boardRect = tester.getRect(find.byKey(const Key('board_view')));
    final cellGlobal = Rect.fromLTWH(
      boardRect.left + seat.pos.col * _cellLogical,
      boardRect.top + seat.pos.row * _cellLogical,
      _cellLogical,
      _cellLogical,
    );
    final sprites = [
      for (final w in tester.widgetList<ItemSprite>(find.byType(ItemSprite)))
        if (cellGlobal.contains(tester.getRect(find.byWidget(w)).center)) w,
    ];
    expect(sprites, hasLength(1));
    expect(
      tester.getRect(find.byWidget(sprites.first)).width,
      closeTo(28 * 1.35, 0.01),
      reason: 'the item keeps its centered full size under the avatar',
    );
  });

  testWidgets('the occupancy fill renders next to a placed guest on classic '
      '(issue 138: it no longer turns off while Notes is on)', (tester) async {
    await _expectOccupancyDim(tester, null);
  });

  testWidgets('the occupancy fill renders next to a placed guest on a '
      'cartoon skin (issue 138: it no longer turns off while Notes is on)', (
    tester,
  ) async {
    await _expectOccupancyDim(tester, stickerTokens);
  });

  testWidgets('a noted cell carries the dim and its marks keep a 3:1 '
      'boundary against the dimmed fill on classic light (issue 138)', (
    tester,
  ) async {
    await _expectNotedDimAndMarkBoundary(tester, null);
  });

  testWidgets('a noted cell carries the dim and its marks keep a 3:1 '
      'boundary against the dimmed fill on classic dark (issue 138)', (
    tester,
  ) async {
    await _expectNotedDimAndMarkBoundary(
      tester,
      null,
      brightness: Brightness.dark,
    );
  });

  testWidgets('a noted cell carries the dim and its marks keep a 3:1 '
      'boundary against the dimmed fill on sticker (issue 138)', (
    tester,
  ) async {
    await _expectNotedDimAndMarkBoundary(tester, stickerTokens);
  });

  testWidgets('a noted cell carries the dim and its marks keep a 3:1 '
      'boundary against the dimmed fill on candy (issue 138)', (tester) async {
    await _expectNotedDimAndMarkBoundary(tester, candyTokens);
  });

  testWidgets('a noted cell carries the dim and its marks keep a 3:1 '
      'boundary against the dimmed fill on comic (issue 138)', (tester) async {
    await _expectNotedDimAndMarkBoundary(tester, comicTokens);
  });

  testWidgets('tiny dashed cell outlines paint on sticker, candy and comic '
      'along an interior cell edge (issue 138)', (tester) async {
    for (final tokens in [stickerTokens, candyTokens, comicTokens]) {
      await _pumpMarks(tester, tokens: tokens);
      final bytes = await _capture(tester);
      final cell = _interiorEdgeCell(fixture);
      final cellPx = _cellPx(cell);
      // The dash line runs at the 3px inset (6 capture px) with a 1px
      // stroke: probe the 6..9 capture-px band just inside the cell's top
      // edge across the middle of the edge (clear of the rounded corners
      // and the vertical legs).
      final mortar = tokens.mortarColor.toARGB32();
      final band = Rect.fromLTWH(
        cellPx.left + 12,
        cellPx.top + 6,
        cellPx.width - 24,
        3,
      );
      expect(
        _countColor(bytes, band, mortar, tol: 30),
        greaterThan(30),
        reason:
            '${tokens.skin.name}: the dashed outline paints along the '
            'interior cell edge in the skin mortar color',
      );
    }
  });

  testWidgets('classic carries no dashed cell outline along the same '
      'interior edge probe (issue 138)', (tester) async {
    await _pumpMarks(tester);
    final bytes = await _capture(tester);
    final cell = _interiorEdgeCell(fixture);
    final cellPx = _cellPx(cell);
    // Classic's own borders hug the cell edge (thin 0.5 / thick 2.5
    // logical = at most 5 capture px); the dash inset band at 6..9 capture
    // px must stay clear of them — and classic paints no dashes at all.
    final scheme = Theme.of(tester.element(find.byKey(_captureKey)))
        .colorScheme;
    final band = Rect.fromLTWH(
      cellPx.left + 12,
      cellPx.top + 6,
      cellPx.width - 24,
      3,
    );
    expect(
      _countColor(bytes, band, scheme.outline.toARGB32(), tol: 30),
      0,
      reason: 'classic keeps its plain per-cell borders — no dashes',
    );
  });

  testWidgets('notes and the occupancy dim compose once: a noted cell in a '
      'placed guest\u2019s row paints the same fill corner as a blocked-only '
      'cell (issue 138)', (tester) async {
    final guest = fixture.suspects.first.id;
    final pos = fixture.solution[guest]!;
    final peer = _peerOf(pos, fixture);

    await _pumpMarks(tester, placed: {guest: pos});
    final blockedOnly = await _capture(tester);
    await _pumpMarks(
      tester,
      placed: {guest: pos},
      notes: {
        's0': {peer},
      },
    );
    final notedAndBlocked = await _capture(tester);

    final corner = Rect.fromLTWH(
      _cellPx(peer).left + 8,
      _cellPx(peer).top + 8,
      12,
      12,
    );
    expect(
      _countDiffering(blockedOnly, notedAndBlocked, corner),
      0,
      reason:
          'the noted+blocked cell dim is applied once — never '
          'double-darkening',
    );
  });
}

/// The dominant opaque color in [px] (a fill sample away from marks).
int _dominantFill(Uint8List bytes, Rect px) {
  final counts = <int, int>{};
  for (var y = px.top.round(); y < px.bottom.round(); y++) {
    for (var x = px.left.round(); x < px.right.round(); x++) {
      final i = (y * _pxWidth + x) * 4;
      if (bytes[i + 3] < 200) continue;
      final key = Color.fromARGB(
        255,
        bytes[i],
        bytes[i + 1],
        bytes[i + 2],
      ).toARGB32();
      counts[key] = (counts[key] ?? 0) + 1;
    }
  }
  var best = 0;
  var bestKey = 0;
  counts.forEach((key, value) {
    if (value > best) {
      best = value;
      bestKey = key;
    }
  });
  return bestKey;
}

/// WCAG relative luminance of an opaque sRGB [rgb].
double _relativeLuminance(int rgb) {
  double linear(int v8) {
    final v = v8 / 255;
    return v <= 0.04045
        ? v / 12.92
        : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  }

  return 0.2126 * linear((rgb >> 16) & 0xFF) +
      0.7152 * linear((rgb >> 8) & 0xFF) +
      0.0722 * linear(rgb & 0xFF);
}

/// The WCAG contrast ratio between two opaque sRGB colors.
double _contrastRatio(int a, int b) {
  final la = _relativeLuminance(a);
  final lb = _relativeLuminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// Stage-1 evidence follow-up (issue 138): a noted cell must carry the dim
/// (its fill corner changes vs an unnoted pump), and the mark's rim must
/// keep a ≥3:1 WCAG boundary against that dimmed fill — the rim is the
/// better-reading of white vs the skin ink, so the measured bar is
/// `max(contrast(white, fill), contrast(ink, fill))`. The ring itself must
/// paint (8 sampled points on the mark circle's edge).
Future<void> _expectNotedDimAndMarkBoundary(
  WidgetTester tester,
  SkinTokens? tokens, {
  Brightness? brightness,
}) async {
  final cell = _cleanCell(fixture);
  await _pumpMarks(
    tester,
    notes: {
      's0': {cell},
    },
    tokens: tokens,
    brightness: brightness,
  );
  final noted = await _capture(tester);
  await _pumpMarks(tester, tokens: tokens, brightness: brightness);
  final plain = await _capture(tester);

  final cellPx = _cellPx(cell);
  final corner = Rect.fromLTWH(cellPx.left + 8, cellPx.top + 8, 12, 12);
  expect(
    _countDiffering(noted, plain, corner),
    greaterThan(20),
    reason: 'notes dim the cell — the fill corner changes',
  );

  final scheme = Theme.of(tester.element(find.byKey(_captureKey))).colorScheme;
  final ink = (tokens == null ? scheme.onSurface : tokens.ink).toARGB32();
  // The dimmed fill the rim pick must see. Cartoon tiles are opaque, so
  // the capture's dominant corner color IS the rendered fill. Classic's
  // dimmed fill stays semi-transparent inside this boundary-only capture
  // (nothing composites it over the scaffold here), so measure-by-sample
  // is impossible — composite it analytically over the live scaffold
  // color, mirroring production's paint order.
  final int dimFill;
  if (tokens == null) {
    final scaffold = Theme.of(tester.element(find.byKey(_captureKey)))
        .scaffoldBackgroundColor;
    final roomIndex = fixture.rooms.indexWhere((r) => r.contains(cell));
    dimFill = Color.alphaBlend(
      classicBlockedOverlay(scheme),
      Color.alphaBlend(
        AppTheme.roomColors(
          fixture.gridSize,
        )[roomIndex].withValues(alpha: 0.55),
        scaffold,
      ),
    ).toARGB32();
  } else {
    dimFill = _dominantFill(noted, corner);
  }
  final best = math.max(
    _contrastRatio(0xFFFFFFFF, dimFill),
    _contrastRatio(ink, dimFill),
  );
  expect(
    best,
    greaterThanOrEqualTo(3.0),
    reason:
        'the mark rim (better of white/ink vs the dimmed fill) must '
        'hold the 3:1 non-text bar; measured $best:1 on fill $dimFill',
  );
  // The rim must be the BETTER-READING color exactly (review [P1],
  // #138): a wrong pick paints a color that misses the bar on four
  // classic tints. Mirrors production's pick against the measured fill.
  final expectedRim =
      _contrastRatio(0xFFFFFFFF, dimFill) >= _contrastRatio(ink, dimFill)
      ? 0xFFFFFFFF
      : ink;

  // The rim paints the EXPECTED (better-reading) color: walk 8 rays out
  // from the mark's center to the last disc-colored pixel, then require a
  // rim-colored pixel within 5 px past that edge. Self-locating: immune
  // to the per-skin sprite inset and border insets.
  final s0 = suspectColor(fixture.suspects.indexWhere((s) => s.id == 's0'))
      .toARGB32();
  // The marks grid lays out in the cell's INNER box: cartoon cells inset
  // content by the sprite pad (wall pass + 2px), classic keeps zero inset.
  final padDevice = tokens == null ? 0.0 : (tokens.roomLineWidth + 2) * 2;
  final innerSlot = (cellPx.width - 2 * padDevice) / 3;
  final center = Offset(
    cellPx.left + padDevice + innerSlot / 2,
    cellPx.bottom - padDevice - innerSlot / 2,
  );
  var rimPoints = 0;
  for (var i = 0; i < 8; i++) {
    final angle = i * math.pi / 4;
    final dir = Offset(math.cos(angle), math.sin(angle));
    var edgeDist = 2.0;
    var missRun = 0;
    for (var d = 2.0; d < cellPx.width / 2; d += 1) {
      final isDisc = _sameColor(_pixelAt(noted, center + dir * d), s0);
      if (isDisc) {
        edgeDist = d;
        missRun = 0;
      } else if (++missRun > 8) {
        // Left the disc (+ rim) for good: stop before room tints whose
        // luminance can sit near the disc color (comic cyan vs steel blue).
        break;
      }
    }
    var hit = false;
    for (var d = edgeDist + 1; d <= edgeDist + 5 && !hit; d++) {
      final px = _pixelAt(noted, center + dir * d);
      if (_contrastRatio(px, expectedRim) < 1.2) {
        hit = true;
      }
    }
    if (hit) rimPoints++;
  }
  expect(
    rimPoints,
    greaterThanOrEqualTo(6),
    reason:
        'the rim ring paints around the mark disc (measured '
        '$rimPoints/8 rays finding the better-reading rim '
        '($expectedRim) past the disc edge)',
  );
}

/// The opaque sRGB color at capture pixel [p].
int _pixelAt(Uint8List bytes, Offset p) {
  final x = p.dx.round();
  final y = p.dy.round();
  final i = (y * _pxWidth + x) * 4;
  return Color.fromARGB(255, bytes[i], bytes[i + 1], bytes[i + 2]).toARGB32();
}

/// True when two opaque sRGB colors match within a small per-channel
/// tolerance. Luminance alone cannot tell the disc from a dimmed fill
/// (candy: the dimmed pink fill is near-isoluminant with the steel-blue
/// disc) — the hue difference is what separates them.
bool _sameColor(int a, int b) {
  int ch(int rgb, int shift) => (rgb >> shift) & 0xFF;
  return ch(a, 16) - ch(b, 16) <= 24 &&
      ch(b, 16) - ch(a, 16) <= 24 &&
      ch(a, 8) - ch(b, 8) <= 24 &&
      ch(b, 8) - ch(a, 8) <= 24 &&
      ch(a, 0) - ch(b, 0) <= 24 &&
      ch(b, 0) - ch(a, 0) <= 24;
}

/// Captures with vs without a placed guest and asserts raw pixels: the
/// same-row neighbor cell changes while a cell outside the guest's
/// row/column paints byte-identically. The old `dimRowsAndCols: false`
/// toggle is gone (issue 138), so the dim simply always renders.
Future<void> _expectOccupancyDim(
  WidgetTester tester,
  SkinTokens? tokens,
) async {
  final guest = fixture.suspects.first.id;
  final pos = fixture.solution[guest]!;
  final peer = _peerOf(pos, fixture);
  final control = _controlCell(pos, fixture);

  await _pumpMarks(tester, placed: {guest: pos}, tokens: tokens);
  final dimOn = await _capture(tester);
  await _pumpMarks(tester, tokens: tokens);
  final dimOff = await _capture(tester);

  expect(
    _countDiffering(dimOn, dimOff, _cellPx(peer)),
    greaterThan(0),
    reason: 'the same-row occupancy fill disappears when dimming is off',
  );
  expect(
    _countDiffering(dimOn, dimOff, _cellPx(control)),
    0,
    reason: 'cells outside the guest row/column paint identically',
  );
}
