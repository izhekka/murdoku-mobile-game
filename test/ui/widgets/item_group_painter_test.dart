// Headless painter-pixel test for the grouped-furniture lines (issue 125).
@Tags(['raster'])
library;

import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/models.dart';
import 'package:murdoku/ui/widgets/board_painters.dart';

Pos p(int row, int col) => (row: row, col: col);

ObjectDef o(int i, ObjectKind kind, Pos pos) =>
    ObjectDef(id: 'o$i', kind: kind, pos: pos);

const _cell = 20.0;
const _n = 100;

/// A 5x5 board: a run of 3 tables (row 0), two separate plant pairs
/// (rows 2 and 4), a lone bookshelf, and two adjacent lamps (not groupable).
final objects = [
  o(0, ObjectKind.table, p(0, 0)),
  o(1, ObjectKind.table, p(0, 1)),
  o(2, ObjectKind.table, p(0, 2)),
  o(3, ObjectKind.plant, p(2, 0)),
  o(4, ObjectKind.plant, p(2, 1)),
  o(5, ObjectKind.plant, p(4, 3)),
  o(6, ObjectKind.plant, p(4, 4)),
  o(7, ObjectKind.bookshelf, p(3, 2)),
  o(8, ObjectKind.lamp, p(1, 3)),
  o(9, ObjectKind.lamp, p(1, 4)),
];

void main() {
  test('groupRuns: a run of 3, two pairs; lone and non-groupable ignored', () {
    final runs = groupRuns(objects);
    expect(runs.length, 3);
    expect(runs.map((r) => r.length).toList()..sort(), [2, 2, 3]);
    expect(groupRuns([o(0, ObjectKind.sofa, p(1, 1))]), isEmpty);
  });

  test('groupRuns: an L-shaped run stays one run', () {
    final runs = groupRuns([
      o(0, ObjectKind.sofa, p(0, 0)),
      o(1, ObjectKind.sofa, p(0, 1)),
      o(2, ObjectKind.sofa, p(1, 1)),
    ]);
    expect(runs.length, 1);
    expect(runs.single.length, 3);
  });

  test('painting a U-shaped run does not throw', () {
    final recorder = ui.PictureRecorder();
    ItemGroupPainter(
      objects: [
        o(0, ObjectKind.table, p(0, 0)),
        o(1, ObjectKind.table, p(1, 0)),
        o(2, ObjectKind.table, p(1, 1)),
        o(3, ObjectKind.table, p(1, 2)),
        o(4, ObjectKind.table, p(0, 2)),
      ],
      cellSize: _cell,
      color: const ui.Color(0xFF000000),
      lineWidth: 4,
    ).paint(ui.Canvas(recorder), const ui.Size(100, 100));
    recorder.endRecording();
  });

  test('skip: no segment touches a guest cell', () async {
    final recorder = ui.PictureRecorder();
    ItemGroupPainter(
      objects: objects,
      cellSize: _cell,
      color: const ui.Color(0xFF000000),
      lineWidth: 4,
      skip: {p(0, 1)},
    ).paint(ui.Canvas(recorder), const ui.Size(100, 100));
    final image = await recorder.endRecording().toImage(_n, _n);
    final bytes = (await image.toByteData())!.buffer.asUint8List();
    image.dispose();
    // The table 0-1 and 1-2 segments both touch (0,1): centre stays clear.
    expect(bytes[((10 * _n) + 30) * 4 + 3], lessThan(50));
    expect(bytes[((10 * _n) + 50) * 4 + 3], lessThan(50));
    // The plant pair is unaffected.
    expect(bytes[((50 * _n) + 20) * 4 + 3], greaterThan(200));
  });

  test('pixels: lines only between cells of a run', () async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    ItemGroupPainter(
      objects: objects,
      cellSize: _cell,
      color: const ui.Color(0xFF000000),
      lineWidth: 4,
    ).paint(canvas, const ui.Size(100, 100));
    final image = await recorder.endRecording().toImage(_n, _n);
    final bytes = (await image.toByteData())!.buffer.asUint8List();
    image.dispose();
    bool inked(double x, double y) =>
        bytes[((y.toInt() * _n) + x.toInt()) * 4 + 3] > 200;
    double mid(int i) => (i + 0.5) * _cell;
    // Midpoint between two adjacent run cells is inked.
    expect(inked(mid(0) + _cell / 2, mid(0)), isTrue, reason: 'table 0-1');
    expect(inked(mid(1) + _cell / 2, mid(0)), isTrue, reason: 'table 1-2');
    expect(inked(mid(0) + _cell / 2, mid(2)), isTrue, reason: 'plant pair');
    expect(inked(mid(3) + _cell / 2, mid(4)), isTrue, reason: 'plant pair 2');
    // Between the two separate plant pairs, the lone shelf and the lamps.
    expect(inked(mid(1) + _cell / 2, mid(2)), isFalse, reason: 'past pair');
    expect(inked(mid(2), mid(3)), isFalse, reason: 'lone bookshelf');
    expect(inked(mid(3) + _cell / 2, mid(1)), isFalse, reason: 'lamps');
    expect(inked(mid(2), mid(4)), isFalse, reason: 'gap between pairs');
  });
}
