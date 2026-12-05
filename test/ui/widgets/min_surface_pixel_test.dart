// Heavy raster battery (issue 105): skipped by intermediate runs
// (`flutter test --exclude-tags=raster`); the final `make quality` gate
// still executes it.
@Tags(['raster'])
library;

import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:murdoku/core/theme.dart';
import 'package:murdoku/storage/prefs_repository.dart' show SkinSetting;

/// Issue #99 (from #80): the painted-surface pins for the two Material
/// families the iOS fidelity pass measured at ~37-40pt against the 44x44
/// rubric — `SegmentedButton` rows and `AlertDialog` text-action rows.
///
/// The distinction the issue demands is kept: the assertions measure the
/// PAINTED extent (rasterized non-background pixels), not the layout box —
/// the existing F1 test (test/ui/screens/settings_screen_test.dart) already
/// pins the layout box at >= 44pt while the painted control surface lagged
/// behind it (the M3 tap-target padding widens the box, not the ink).
/// Measured at the capture viewport: 402x874 logical @3x, so 44 logical pt
/// = 132 device px and logical getRect coordinates map 1:1 onto physical
/// pixels at 3x.
///
/// Themes: classic light + dark (`AppTheme._build`) and sticker
/// (`AppTheme.forSkin` — the same `_buildCartoon` code path serves candy and
/// comic). Sticker is the shipped default skin and the light-sweep skin of
/// the 16 re-captured states.
final _themes = <(String, ThemeData?)>[
  ('classic-light', AppTheme.light),
  ('classic-dark', AppTheme.dark),
  ('sticker-light', null), // resolved below: forSkin(sticker, light)
];

/// Page sentinel behind the controls: nothing in either widget family
/// paints this purple.
const _sentinel = Color(0xFFB400DC);

/// 44 logical pt at 3x.
const _minPaintedDevice = 132;

/// Rasterizes the whole-window boundary at 3x.
Future<Uint8List> captureWindow(WidgetTester tester, Key key) async {
  var bytes = Uint8List(0);
  await tester.runAsync(() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(key),
    );
    final image = await boundary.toImage(pixelRatio: 3.0);
    bytes = Uint8List.fromList(
      (await image.toByteData())!.buffer.asUint8List(),
    );
    image.dispose();
  });
  return bytes;
}

int _px(Uint8List bytes, int width, int x, int y, int channel) =>
    bytes[(y * width + x) * 4 + channel];

/// The painted bounding box (device px) of everything that differs from
/// [bg] (a raw ARGB32 value) by more than [tol] per channel, scanned within
/// [region].
Rect paintedBBox(
  Uint8List bytes,
  int width,
  Rect region,
  int bg, {
  int tol = 4,
}) {
  final br = (bg >> 16) & 0xFF;
  final bgG = (bg >> 8) & 0xFF;
  final bb = bg & 0xFF;
  var left = 1 << 30;
  var top = 1 << 30;
  var right = -1;
  var bottom = -1;
  for (var y = region.top.round(); y < region.bottom.round(); y++) {
    for (var x = region.left.round(); x < region.right.round(); x++) {
      final differs =
          (_px(bytes, width, x, y, 0) - br).abs() > tol ||
          (_px(bytes, width, x, y, 1) - bgG).abs() > tol ||
          (_px(bytes, width, x, y, 2) - bb).abs() > tol;
      if (!differs) continue;
      if (x < left) left = x;
      if (x > right) right = x;
      if (y < top) top = y;
      if (y > bottom) bottom = y;
    }
  }
  return Rect.fromLTRB(
    left.toDouble(),
    top.toDouble(),
    (right + 1).toDouble(),
    (bottom + 1).toDouble(),
  );
}

void main() {
  testWidgets('segmented rows paint >= 44pt tall in every sweep theme '
      '(issue 99, painted extent)', (tester) async {
    tester.view.physicalSize = const Size(1206, 2622); // 402x874 @3x
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final (name, themeOrNull) in _themes) {
      final theme =
          themeOrNull ??
          AppTheme.forSkin(SkinSetting.sticker, Brightness.light);
      await tester.pumpWidget(
        RepaintBoundary(
          key: const ValueKey('seg-capture'),
          child: MaterialApp(
            theme: theme,
            home: Scaffold(
              backgroundColor: _sentinel,
              body: Center(
                child: SizedBox(
                  width: 380,
                  child: SegmentedButton<String>(
                    segments: const [
                      // Single letters: the test font's glyph boxes are wide
                      // enough to wrap word labels at quarter width, which
                      // would mask the segment height this pin measures.
                      ButtonSegment(value: 'a', label: Text('A')),
                      ButtonSegment(value: 'b', label: Text('B')),
                      ButtonSegment(value: 'c', label: Text('C')),
                      ButtonSegment(value: 'd', label: Text('D')),
                    ],
                    selected: const {'a'},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final bytes = await captureWindow(tester, const ValueKey('seg-capture'));
      final width =
          tester
              .renderObject<RenderRepaintBoundary>(
                find.byKey(const ValueKey('seg-capture')),
              )
              .size
              .width
              .round() *
          3;
      final buttonRect = tester.getRect(find.byType(SegmentedButton<String>));
      final physical = Rect.fromLTRB(
        buttonRect.left * 3,
        buttonRect.top * 3,
        buttonRect.right * 3,
        buttonRect.bottom * 3,
      );
      // Per touched column (the four segments): the painted extent of each
      // quarter of the control must reach 44pt tall.
      final quarterWidth = physical.width / 4;
      for (var i = 0; i < 4; i++) {
        final quarter = Rect.fromLTWH(
          physical.left + i * quarterWidth - 3,
          physical.top - 3,
          quarterWidth + 6,
          physical.height + 6,
        );
        final bbox = paintedBBox(bytes, width, quarter, _sentinel.toARGB32());
        expect(
          bbox.height,
          greaterThanOrEqualTo(_minPaintedDevice),
          reason:
              '$name segment $i paints ${bbox.height}px tall, below the '
              '44pt rubric (132 device px)',
        );
        // The rubric is 44x44: the painted extent must clear the floor on
        // BOTH axes (review round, issue 99 — width was previously unpinned
        // on the segmented family; the dialog family already pins it).
        expect(
          bbox.width,
          greaterThanOrEqualTo(_minPaintedDevice),
          reason:
              '$name segment $i paints ${bbox.width}px wide, below the '
              '44pt rubric (132 device px)',
        );
      }
    }
  });

  testWidgets('dialog text-action rows paint >= 44pt tall and wide in every '
      'sweep theme (issue 99, painted extent)', (tester) async {
    tester.view.physicalSize = const Size(1206, 2622); // 402x874 @3x
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final (name, themeOrNull) in _themes) {
      final theme =
          themeOrNull ??
          AppTheme.forSkin(SkinSetting.sticker, Brightness.light);
      await tester.pumpWidget(
        RepaintBoundary(
          key: const ValueKey('dialog-capture'),
          child: MaterialApp(
            theme: theme,
            home: Builder(
              builder: (context) => Scaffold(
                backgroundColor: _sentinel,
                body: Center(
                  child: TextButton(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (dialogContext) => AlertDialog(
                        title: const Text('Dialog title'),
                        actions: [
                          TextButton(
                            onPressed: Navigator.of(dialogContext).pop,
                            child: const Text('Cancel'),
                          ),
                          TextButton(
                            onPressed: Navigator.of(dialogContext).pop,
                            child: const Text('Confirm'),
                          ),
                        ],
                      ),
                    ),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Confirm'), findsOneWidget);

      // Press and hold the Confirm action so its ink overlay paints, then
      // measure the painted extent (overlay + label), not the layout box.
      final gesture = await tester.startGesture(
        tester.getCenter(find.widgetWithText(TextButton, 'Confirm')),
      );
      await tester.pumpAndSettle();

      final bytes = await captureWindow(
        tester,
        const ValueKey('dialog-capture'),
      );
      final width =
          tester
              .renderObject<RenderRepaintBoundary>(
                find.byKey(const ValueKey('dialog-capture')),
              )
              .size
              .width
              .round() *
          3;
      // The dialog's Material carries the real surface color (closed world:
      // read, not assumed).
      final dialogMaterial = tester.widget<Material>(
        find
            .ancestor(of: find.text('Confirm'), matching: find.byType(Material))
            .last,
      );
      final dialogBg = dialogMaterial.color ?? theme.colorScheme.surface;
      final buttonRect = tester.getRect(
        find.widgetWithText(TextButton, 'Confirm'),
      );
      final physical = Rect.fromLTRB(
        buttonRect.left * 3,
        buttonRect.top * 3,
        buttonRect.right * 3,
        buttonRect.bottom * 3,
      ).inflate(3);
      final bbox = paintedBBox(bytes, width, physical, dialogBg.toARGB32());

      expect(
        bbox.height,
        greaterThanOrEqualTo(_minPaintedDevice),
        reason:
            '$name dialog action paints ${bbox.height}px tall, below the '
            '44pt rubric (132 device px)',
      );
      expect(
        bbox.width,
        greaterThanOrEqualTo(_minPaintedDevice),
        reason:
            '$name dialog action paints ${bbox.width}px wide, below the '
            '44pt rubric (132 device px)',
      );

      await gesture.up();
      await tester.pumpAndSettle();
    }
  });
}
