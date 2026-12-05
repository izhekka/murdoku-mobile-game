// Heavy raster battery (issue 105): skipped by intermediate runs
// (`flutter test --exclude-tags=raster`); the final `make quality` gate
// still executes it.
@Tags(['raster'])
library;

import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:murdoku/core/skins.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/models.dart';
import 'package:murdoku/l10n/generated/app_localizations.dart';
import 'package:murdoku/ui/widgets/avatar.dart';
import 'package:murdoku/ui/widgets/board_view.dart';

/// Issue 131 render-path proofs on raw pixels (no widget-tree rects): the
/// notes marks paint as avatars in the fixed bottom-left-filled 3x3 slots,
/// furniture in a marked cell demotes to the small top-left sprite, and
/// `dimRowsAndCols: false` removes the occupancy fill next to a placed
/// guest on classic and on a cartoon skin.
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
  bool dimRowsAndCols = true,
  SkinTokens? tokens,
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
      dimRowsAndCols: dimRowsAndCols,
      selectedSuspectId: null,
      onCellTap: (_) {},
      onCellDrag: (_) {},
    ),
  );

  await tester.pumpWidget(
    MaterialApp(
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

  testWidgets('furniture in a marked cell demotes to the small top-left '
      'sprite (issue 131)', (tester) async {
    final obj = fixture.objects.first;
    final topLeft = Rect.fromLTWH(
      _cellPx(obj.pos).left,
      _cellPx(obj.pos).top,
      28,
      28,
    );
    await _pumpMarks(tester);
    final before = await _capture(tester);
    await _pumpMarks(
      tester,
      notes: {
        's0': {obj.pos},
      },
    );
    final after = await _capture(tester);
    expect(
      _countDiffering(before, after, topLeft),
      greaterThan(30),
      reason: 'the small sprite appears top-left when a mark shares the cell',
    );
  });

  testWidgets('dimRowsAndCols false removes the occupancy fill next to a '
      'placed guest on classic (issue 131)', (tester) async {
    await _expectDimToggle(tester, null);
  });

  testWidgets('dimRowsAndCols false removes the occupancy fill next to a '
      'placed guest on a cartoon skin (issue 131)', (tester) async {
    await _expectDimToggle(tester, stickerTokens);
  });
}

/// Captures dim-on vs dim-off next to a placed guest and asserts raw
/// pixels: the same-row neighbor cell changes while a cell outside the
/// guest's row/column paints byte-identically.
Future<void> _expectDimToggle(WidgetTester tester, SkinTokens? tokens) async {
  final guest = fixture.suspects.first.id;
  final pos = fixture.solution[guest]!;
  final peer = _peerOf(pos, fixture);
  final control = _controlCell(pos, fixture);

  await _pumpMarks(tester, placed: {guest: pos}, tokens: tokens);
  final dimOn = await _capture(tester);
  await _pumpMarks(
    tester,
    placed: {guest: pos},
    dimRowsAndCols: false,
    tokens: tokens,
  );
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
