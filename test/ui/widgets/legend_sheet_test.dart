import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:murdoku/core/item_sets.dart';
import 'package:murdoku/core/skins.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/localized_names.dart';
import 'package:murdoku/domain/models.dart';
import 'package:murdoku/l10n/generated/app_localizations.dart';
import 'package:murdoku/ui/widgets/item_sprite.dart';
import 'package:murdoku/ui/widgets/legend_sheet.dart';

final MurderCase fixture = generateCase(difficulty: Difficulty.easy, seed: 3);

Widget wrap([MurderCase? murderCase]) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(
    body: Builder(
      builder: (context) => Center(
        child: IconButton(
          icon: const Icon(Icons.menu_book),
          // The sheet is a root-navigator route: it self-scopes from the
          // case's own set (issue 137).
          onPressed: () => showLegendSheet(context, murderCase ?? fixture),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('the legend self-scopes to the case item set (issue 137)', (
    tester,
  ) async {
    final cozyCase = generateCase(
      difficulty: Difficulty.easy,
      seed: 3,
      itemSet: ItemSetSetting.cozy,
    );
    await tester.pumpWidget(wrap(cozyCase));

    await tester.tap(find.byIcon(Icons.menu_book));
    await tester.pumpAndSettle();

    expect(
      find.byWidgetPredicate(
        (w) => w is ItemSetScope && w.itemSet == ItemSetSetting.cozy,
      ),
      findsOneWidget,
      reason: 'the legend provides the case item set to its sprites',
    );
  });

  testWidgets('legend lists every room with its localized name', (
    tester,
  ) async {
    await tester.pumpWidget(wrap());
    final context = tester.element(find.byType(Scaffold));
    final l10n = AppLocalizations.of(context)!;
    final names = NameForms.forLocale(l10n.localeName, fixture);

    await tester.tap(find.byIcon(Icons.menu_book));
    await tester.pumpAndSettle();

    expect(find.text(l10n.legendTitle), findsOneWidget);
    expect(find.text(l10n.legendRooms), findsOneWidget);
    expect(find.text(l10n.legendItems), findsOneWidget);
    for (var i = 0; i < fixture.rooms.length; i++) {
      expect(
        find.text('${i + 1} — ${names.roomNom(fixture.rooms[i].id)}'),
        findsOneWidget,
        reason: 'room ${fixture.rooms[i].id} numbered in the legend',
      );
    }
  });

  testWidgets('legend lists every item kind with occupiability hint', (
    tester,
  ) async {
    await tester.pumpWidget(wrap());
    final context = tester.element(find.byType(Scaffold));
    final l10n = AppLocalizations.of(context)!;
    final names = NameForms.forLocale(l10n.localeName, fixture);

    await tester.tap(find.byIcon(Icons.menu_book));
    await tester.pumpAndSettle();

    final kinds = fixture.objects.map((o) => o.kind).toSet();
    for (final kind in kinds) {
      expect(
        find.text(names.objectNom(kind)),
        findsOneWidget,
        reason: 'item ${kind.name} named in the legend',
      );
    }
    // Occupiability hint present for both categories present in the case.
    if (fixture.objects.any((o) => o.occupiable)) {
      expect(find.text(l10n.legendOccupiable), findsWidgets);
    }
    if (fixture.objects.any((o) => !o.occupiable)) {
      expect(find.text(l10n.stateBlocked), findsWidgets);
    }
  });

  testWidgets('cartoon skin: solid swatches with mortar borders (issue 23)', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        // Scope at the builder level, mirroring lib/app.dart: the legend is a
        // modal sheet above the navigator.
        builder: (context, child) =>
            SkinScope(tokens: comicTokens, child: child!),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: IconButton(
                icon: const Icon(Icons.menu_book),
                onPressed: () => showLegendSheet(context, fixture),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.menu_book));
    await tester.pumpAndSettle();

    // Every room swatch paints the solid room tint with a mortar border.
    final swatches = find
        .byWidgetPredicate(
          (w) =>
              w is Container &&
              (w.constraints?.maxWidth == 24) &&
              (w.constraints?.maxHeight == 24),
        )
        .evaluate()
        .toList();
    expect(swatches.length, fixture.rooms.length);
    for (var i = 0; i < fixture.rooms.length; i++) {
      final swatch = swatches[i].widget as Container;
      final decoration = swatch.decoration as BoxDecoration;
      expect(
        decoration.color,
        comicTokens.roomTints[i % 8],
        reason: 'swatch ${i + 1} solid tint',
      );
      expect(decoration.border?.top.color, comicTokens.mortarColor);
    }
  });

  testWidgets('compact rows in portrait: every row carries the 6px vertical '
      'padding and room rows measure 36 px (issue 112 readability; the '
      'issue-109 <= 44 px cap is deliberately superseded)', (tester) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(wrap());
    await tester.tap(find.byIcon(Icons.menu_book));
    await tester.pumpAndSettle();

    for (var i = 0; i < fixture.rooms.length; i++) {
      expect(
        tester.widget<Padding>(find.byKey(ValueKey('legend_room_$i'))).padding,
        const EdgeInsets.symmetric(vertical: 6),
        reason: 'room row $i uses the chosen 6px vertical padding',
      );
      expect(
        tester.getRect(find.byKey(ValueKey('legend_room_$i'))).height,
        36,
        reason: 'room row $i: 24px swatch + 2x6px padding',
      );
    }
    for (final kind in fixture.objects.map((o) => o.kind).toSet()) {
      expect(
        tester
            .widget<Padding>(find.byKey(ValueKey('legend_item_${kind.name}')))
            .padding,
        const EdgeInsets.symmetric(vertical: 6),
        reason: 'item ${kind.name} row uses the chosen 6px vertical padding',
      );
      expect(
        tester.getRect(find.byKey(ValueKey('legend_item_${kind.name}'))).height,
        greaterThanOrEqualTo(48),
        reason: 'item ${kind.name} row grew past the old <= 44 px cap',
      );
    }
  });

  /// Pumps the sheet on a logical [size] surface and returns the rects of
  /// the two legend columns.
  Future<(Rect, Rect)> pumpAndGrabColumns(
    WidgetTester tester,
    Size size,
  ) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(wrap());
    await tester.tap(find.byIcon(Icons.menu_book));
    await tester.pumpAndSettle();
    return (
      tester.getRect(find.byKey(const Key('legend_rooms'))),
      tester.getRect(find.byKey(const Key('legend_items'))),
    );
  }

  void expectSideBySide(Rect roomsRect, Rect itemsRect) {
    expect(
      roomsRect.left,
      lessThan(itemsRect.left),
      reason: 'rooms column left, items column right',
    );
    expect(
      itemsRect.left,
      greaterThanOrEqualTo(roomsRect.right),
      reason: 'the two columns sit side by side, not stacked',
    );
  }

  void expectStacked(Rect roomsRect, Rect itemsRect) {
    expect(
      itemsRect.top,
      greaterThanOrEqualTo(roomsRect.bottom),
      reason: 'the items column sits below the rooms column, not beside it',
    );
    expect(
      itemsRect.left,
      roomsRect.left,
      reason: 'stacked columns share the same left edge',
    );
  }

  testWidgets('landscape: the rooms column sits left of the items column '
      '(issue 109)', (tester) async {
    final (roomsRect, itemsRect) = await pumpAndGrabColumns(
      tester,
      const Size(667, 375),
    );
    expectSideBySide(roomsRect, itemsRect);
  });

  testWidgets('landscape on a Pro Max-wide surface: the modal sheet splits '
      'end to end (issue 112; width-independent gate — the bare harness sheet '
      'is 608px wide, so the discriminating regression pin is the '
      'width-capped-host test below)', (tester) async {
    final (roomsRect, itemsRect) = await pumpAndGrabColumns(
      tester,
      const Size(932, 430),
    );
    expectSideBySide(roomsRect, itemsRect);
  });

  testWidgets('landscape regression: the sheet host width-capped under 600 '
      'still splits by orientation (issue 112 Pro Max root cause)', (
    tester,
  ) async {
    // The on-device trigger: Material 3 caps bottom sheets at 640 logical px
    // and real safe-area insets shrank the inner width just under the old
    // `maxWidth >= 600` gate on a 932-wide landscape screen (the bare
    // harness sheet measures 608, so this condition needs a host). Host the
    // sheet body directly in a sub-600 slot under a landscape MediaQuery to
    // pin exactly that condition — the old width-gated code fails this test.
    tester.view.physicalSize = const Size(932, 430);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 560,
              child: LegendSheet(murderCase: fixture),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expectSideBySide(
      tester.getRect(find.byKey(const Key('legend_rooms'))),
      tester.getRect(find.byKey(const Key('legend_items'))),
    );
  });

  testWidgets('portrait: stacked at a narrow phone width (issue 112)', (
    tester,
  ) async {
    final (roomsRect, itemsRect) = await pumpAndGrabColumns(
      tester,
      const Size(375, 812),
    );
    expectStacked(roomsRect, itemsRect);
  });

  testWidgets('portrait: stacked even at a wide phone width (issue 112)', (
    tester,
  ) async {
    final (roomsRect, itemsRect) = await pumpAndGrabColumns(
      tester,
      const Size(440, 956),
    );
    expectStacked(roomsRect, itemsRect);
  });
}
