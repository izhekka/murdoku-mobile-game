import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:murdoku/core/skins.dart';
import 'package:murdoku/domain/models.dart';
import 'package:murdoku/ui/widgets/suspect_panel.dart';

import '../../support/localized_test_app.dart';
import 'suspect_panel_room_chip_test.dart' show l10nFor, poolRoomFixture;
import 'suspect_panel_test.dart' show fixture, skinWrap;

/// The leaf text spans (no children) of a rendered rich sentence; chip
/// WidgetSpans carry no text spans and are skipped.
List<TextSpan> leafSpans(InlineSpan root) {
  final spans = <TextSpan>[];
  void walk(InlineSpan node) {
    if (node is WidgetSpan) return;
    if (node is TextSpan) {
      if (node.children == null || node.children!.isEmpty) {
        spans.add(node);
      } else {
        for (final child in node.children!) {
          walk(child);
        }
      }
    }
  }

  walk(root);
  return spans;
}

void main() {
  group('negation-word highlight (issue 112, mockup variant 2)', () {
    testWidgets('en: negated InRoom renders "not" bold + danger, the rest of '
        'the sentence at the normal ink', (tester) async {
      final negatedRoom = fixture.copyWith(
        clues: const [InRoom(suspectId: 's0', roomId: 'r0', negated: true)],
      );
      await tester.pumpWidget(skinWrap(stickerTokens, c: negatedRoom));
      await tester.pumpAndSettle();

      final sentence = find.text('— not in the \uFFFC');
      expect(sentence, findsOneWidget);
      final spans = leafSpans(tester.widget<Text>(sentence).textSpan!);
      final not = spans.singleWhere((s) => s.text == 'not');
      expect(not.style!.fontWeight, FontWeight.bold);
      expect(not.style!.color, stickerTokens.dangerColor);

      // Every other piece keeps the sentence's own style: no danger ink, no
      // bold. (The dash span only rescales the font size.)
      for (final span in spans.where((s) => s.text != 'not')) {
        expect(
          span.style!.color,
          isNot(stickerTokens.dangerColor),
          reason: '"${span.text}" stays at the normal ink',
        );
        expect(
          span.style!.fontWeight,
          isNot(FontWeight.bold),
          reason: '"${span.text}" stays at the normal weight',
        );
      }
    });

    testWidgets('ru: negated InRoom renders "не" bold + danger', (
      tester,
    ) async {
      final negatedRoom = poolRoomFixture.copyWith(
        clues: const [InRoom(suspectId: 's0', roomId: 'r1', negated: true)],
      );
      await tester.pumpWidget(
        localizedTestApp(
          locale: const Locale('ru'),
          child: SkinScope(
            tokens: stickerTokens,
            child: Align(
              child: SizedBox(
                width: 320,
                child: SuspectPanel(
                  murderCase: negatedRoom,
                  placed: const {},
                  selectedSuspectId: null,
                  onSuspectTap: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final sentence = find.text('— не \uFFFC');
      expect(sentence, findsOneWidget);
      final spans = leafSpans(tester.widget<Text>(sentence).textSpan!);
      final ne = spans.singleWhere((s) => s.text == 'не');
      expect(ne.style!.fontWeight, FontWeight.bold);
      expect(ne.style!.color, stickerTokens.dangerColor);

      // The rest of the sentence keeps the normal ink and weight.
      for (final span in spans.where((s) => s.text != 'не')) {
        expect(
          span.style!.color,
          isNot(stickerTokens.dangerColor),
          reason: '"${span.text}" stays at the normal ink',
        );
        expect(
          span.style!.fontWeight,
          isNot(FontWeight.bold),
          reason: '"${span.text}" stays at the normal weight',
        );
      }
    });
  });

  group(
    'negation markers are translator markup, never rendered (issue 112)',
    () {
      /// One negated clue per `*Not` arb kind.
      final negatedKinds = <Clue>[
        const InRoom(suspectId: 's0', roomId: 'r0', negated: true),
        const SameRow(suspectId: 's0', targetId: 'V', negated: true),
        const SameCol(suspectId: 's0', targetId: 's4', negated: true),
        const DirectionClue(
          suspectId: 's0',
          targetId: 'V',
          direction: Direction.south,
          negated: true,
        ),
        const Beside(suspectId: 's0', targetId: 'V', negated: true),
        const BesideObject(suspectId: 's0', objectId: 'o1', negated: true),
      ];

      testWidgets(
        'en: every negated kind highlights exactly one "not" segment; '
        'no ~ leaks into the plain sentence or the segments',
        (tester) async {
          final (l10n, names) = await l10nFor(tester, const Locale('en'));
          for (final clue in negatedKinds) {
            final segments = describeClueSegments(clue, fixture, l10n, names);
            final plain = describeClue(clue, fixture, l10n, names);

            // The markers are stripped everywhere renderable.
            expect(
              plain.contains('~'),
              isFalse,
              reason: '$clue: describeClue carries no marker',
            );
            expect(
              segments.map((s) => s.text).join(),
              plain,
              reason: '$clue: segments join back to the plain sentence',
            );
            expect(
              segments.any((s) => s.text.contains('~')),
              isFalse,
              reason: '$clue: no segment renders a marker',
            );

            // Exactly the marked negation word is a NotClueSegment.
            final notSegments = segments.whereType<NotClueSegment>().toList();
            expect(notSegments, hasLength(1), reason: '$clue');
            expect(notSegments.single.text, 'not', reason: '$clue');
          }
        },
      );

      testWidgets('ru: every negated kind highlights exactly one "не" segment; '
          'no ~ leaks', (tester) async {
        final (l10n, names) = await l10nFor(tester, const Locale('ru'));
        for (final clue in negatedKinds) {
          final segments = describeClueSegments(clue, fixture, l10n, names);
          final plain = describeClue(clue, fixture, l10n, names);

          expect(plain.contains('~'), isFalse, reason: '$clue');
          expect(segments.map((s) => s.text).join(), plain, reason: '$clue');
          expect(
            segments.any((s) => s.text.contains('~')),
            isFalse,
            reason: '$clue',
          );

          final notSegments = segments.whereType<NotClueSegment>().toList();
          expect(notSegments, hasLength(1), reason: '$clue');
          expect(notSegments.single.text, 'не', reason: '$clue');
        }
      });
    },
  );
}
