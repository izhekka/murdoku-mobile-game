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
import 'package:murdoku/domain/models.dart';
import 'package:murdoku/l10n/generated/app_localizations.dart';
import 'package:murdoku/ui/widgets/suspect_panel.dart';

/// Issue #99 (run-15 seed): four-exit silhouette probes for the comic skin's
/// avatar-card offset shadow. The card's hard black (7,7) BoxShadow is by
/// design — the probes pin the DESIGNED silhouette (card rounded rect ∪ the
/// shadow rect shifted (7,7)) and forbid any ink speck beyond it: outside the
/// silhouette only page white may paint (within a 1-device-px AA fringe), and
/// the edge marches measure the designed band widths (border-only on the
/// top/left exits, border+offset on the right/bottom exits).
///
/// Scan reach (review round, issue 99): the run-15 sighting measured ~9
/// device px of spill, so every exit's scan must run past that exit's
/// designed ink by at least that magnitude — the right/bottom margins reach
/// far past the 21 px shadow band (a speck landing just beyond it stays
/// visible), and the right/bottom marches sample the quarter points too, not
/// only the edge centres.
Pos p(int row, int col) => (row: row, col: col);

final MurderCase shadowCase = MurderCase(
  seed: 5,
  difficulty: Difficulty.easy,
  rooms: [
    RoomDef(
      id: 'r0',
      name: 'Kitchen',
      cells: [p(0, 0), p(0, 1), p(1, 0), p(1, 1)],
      poolIndex: 2,
    ),
  ],
  objects: const [],
  suspects: const [Suspect(id: 's0', name: 'Ash')],
  victimPos: p(0, 1),
  murdererId: 's0',
  clues: const [SameRow(suspectId: 's0', targetId: 'V', negated: false)],
  solution: {'s0': p(0, 0)},
);

/// Black-ish ink (the comic border and shadow are both 0xFF111111; AA blends
/// toward the white page stay ink until past mid-gray).
bool isInk(Uint8List bytes, int width, int x, int y) {
  final i = (y * width + x) * 4;
  return bytes[i] < 128 && bytes[i + 1] < 128 && bytes[i + 2] < 128;
}

/// True when the pixel at (x, y) is page white (every channel ≥ 247).
bool isWhite(Uint8List bytes, int width, int x, int y) {
  final i = (y * width + x) * 4;
  return bytes[i] >= 247 && bytes[i + 1] >= 247 && bytes[i + 2] >= 247;
}

/// The first ink run marching from (x, y) along (dx, dy): skip up to
/// [maxSkip] non-ink pixels (the white gap between the march start and the
/// silhouette), then count consecutive ink pixels, capped at [maxSteps].
int firstInkRunFrom(
  Uint8List bytes,
  int width,
  int x,
  int y,
  int dx,
  int dy, {
  int maxSkip = 30,
  int maxSteps = 60,
}) {
  var skipped = 0;
  while (skipped < maxSkip &&
      !isInk(bytes, width, x + dx * skipped, y + dy * skipped)) {
    skipped++;
  }
  if (skipped == maxSkip) return -1;
  var run = 0;
  while (run < maxSteps &&
      isInk(bytes, width, x + dx * (skipped + run), y + dy * (skipped + run))) {
    run++;
  }
  return run;
}

void main() {
  testWidgets('comic avatar-card shadow: four-exit silhouette probes '
      '(issue 99)', (tester) async {
    // The capture viewport, 402x874 LOGICAL at dpr 3 (physical 1206x2622):
    // the size the run-15 fidelity captures measured the speck at, and the
    // card rect's logical coordinates map 1:1 onto physical pixels at 3x.
    tester.view.physicalSize = const Size(1206, 2622);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('shadow-capture'),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                height: 640,
                child: SkinScope(
                  tokens: comicTokens,
                  child: SuspectPanel(
                    murderCase: shadowCase,
                    placed: const {},
                    selectedSuspectId: null,
                    onSuspectTap: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The avatar-card's decorated container: the nearest Container ancestor
    // of the suspect name that carries the token card's shadow.
    final cardFinder = find
        .ancestor(
          of: find.text('Ash'),
          matching: find.byWidgetPredicate(
            (w) =>
                w is Container &&
                w.decoration is BoxDecoration &&
                (w.decoration! as BoxDecoration).boxShadow != null,
          ),
        )
        .first;
    final cardRect = tester.getRect(cardFinder);
    final card = Rect.fromLTRB(
      cardRect.left * 3,
      cardRect.top * 3,
      cardRect.right * 3,
      cardRect.bottom * 3,
    );

    var bytes = Uint8List(0);
    var width = 0;
    await tester.runAsync(() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('shadow-capture')),
      );
      final image = await boundary.toImage(pixelRatio: 3.0);
      width = image.width;
      bytes = Uint8List.fromList(
        (await image.toByteData())!.buffer.asUint8List(),
      );
      image.dispose();
    });

    // The designed silhouette: the card's rounded rect plus the shadow's
    // rounded rect shifted (7,7) logical, each inflated by 1 device px for
    // the AA fringe.
    final radius = Radius.circular(comicTokens.card.radius * 3 + 1);
    final cardRRect = RRect.fromRectAndRadius(card.inflate(1), radius);
    final shadowRRect = RRect.fromRectAndRadius(
      card.shift(const Offset(21, 21)).inflate(1),
      radius,
    );
    bool inSilhouette(double x, double y) =>
        cardRRect.contains(Offset(x, y)) || shadowRRect.contains(Offset(x, y));

    // A: outside the silhouette only page white paints — no shadow speck
    // crosses the card silhouette on any exit. Per-exit margins (device px):
    // top/left 23 (> the ~10.5 px border + AA, ~12 px headroom); right 33
    // and bottom 60 — the scan sweeps 12/38 px of white PAST the 21 px
    // designed shadow edge, so a recorded-magnitude (~9 px) speck just
    // beyond it stays visible (review round, issue 99). Right stops at 33:
    // the panel's clue-card border (designed neighbour ink) starts 36 px
    // right of the card, so the full white gap is swept but never crosses
    // into it. The geometry guard below keeps any future margin shrink
    // from silently reopening the blind spot.
    const marginSide = 23;
    const marginRight = 33;
    const marginBottom = 60;
    final scanRegion = Rect.fromLTRB(
      card.left - marginSide,
      card.top - marginSide,
      card.right + marginRight,
      card.bottom + marginBottom,
    );
    // Guard: every exit's scan must clear its designed ink (border + AA
    // ~11 px top/left, shadow band + AA ~22 px right/bottom) by at least the
    // recorded speck magnitude.
    const recordedSpeck = 9;
    expect(marginSide - 11, greaterThanOrEqualTo(recordedSpeck));
    expect(marginRight - 22, greaterThanOrEqualTo(recordedSpeck));
    expect(marginBottom - 22, greaterThanOrEqualTo(recordedSpeck));
    var specks = 0;
    Offset? firstSpeck;
    for (var y = scanRegion.top.round(); y < scanRegion.bottom.round(); y++) {
      for (var x = scanRegion.left.round(); x < scanRegion.right.round(); x++) {
        if (inSilhouette(x + 0.5, y + 0.5)) continue;
        if (!isWhite(bytes, width, x, y)) {
          specks++;
          firstSpeck ??= Offset(x.toDouble(), y.toDouble());
        }
      }
    }
    expect(
      specks,
      0,
      reason:
          '$specks non-white device pixels sit outside the designed '
          'card+shadow silhouette (first at ${firstSpeck?.dx}, '
          '${firstSpeck?.dy}) — shadow specks cross the card silhouette',
    );

    // B: the designed band widths, measured on mid-edge marches from outside.
    final cx = ((card.left + card.right) / 2).round();
    final cy = ((card.top + card.bottom) / 2).round();
    // Top/left exits: the border only (3.5 logical = 10.5 device px).
    expect(
      firstInkRunFrom(bytes, width, cx, card.top.round() - 24, 0, 1),
      inInclusiveRange(9, 13),
      reason: 'top exit: border-only ink run',
    );
    expect(
      firstInkRunFrom(bytes, width, card.left.round() - 24, cy, 1, 0),
      inInclusiveRange(9, 13),
      reason: 'left exit: border-only ink run',
    );
    // Right/bottom exits: the offset band + border (7 + 3.5 logical ≈ 31.5
    // device px), sampled at the edge centre AND the quarter points so a
    // band-width defect off-centre cannot hide (review round, issue 99).
    for (final dy in [-card.height / 4, 0.0, card.height / 4]) {
      expect(
        firstInkRunFrom(
          bytes,
          width,
          card.right.round() + 24,
          (cy + dy).round(),
          -1,
          0,
        ),
        inInclusiveRange(29, 35),
        reason: 'right exit at dy=$dy: offset shadow + border ink run',
      );
    }
    for (final dx in [-card.width / 4, 0.0, card.width / 4]) {
      expect(
        firstInkRunFrom(
          bytes,
          width,
          (cx + dx).round(),
          card.bottom.round() + 24,
          0,
          -1,
        ),
        inInclusiveRange(29, 35),
        reason: 'bottom exit at dx=$dx: offset shadow + border ink run',
      );
    }
  });
}
