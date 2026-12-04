import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/models.dart';

import '../../tool/probe_latency.dart';

void main() {
  group('percentile', () {
    test('nearest rank on the sorted list: index ceil(p * n) - 1', () {
      expect(percentile([10, 20, 30, 40], 0.5), 20);
      expect(percentile([10, 20, 30, 40], 0.95), 40);
      expect(percentile([100, 300], 0.5), 100);
      expect(percentile([100, 300], 0.95), 300);
      expect(percentile(List.generate(100, (i) => i + 1), 0.95), 95);
      expect(percentile(List.generate(100, (i) => i + 1), 0.5), 50);
    });

    test('a single value is every quantile; an empty list is -1', () {
      expect(percentile([5], 0.95), 5);
      expect(percentile(const [], 0.5), -1);
    });
  });

  group('summarizeSweep', () {
    test('counts ok and exhausted seeds, quantiles and the clue histogram', () {
      final rows = const [
        (seed: 1, ms: 300, clues: 5),
        (seed: 2, ms: 100, clues: 7),
        (seed: 3, ms: 50, clues: null),
      ];
      final s = summarizeSweep(rows);
      expect(s.n, 3);
      expect(s.ok, 2);
      expect(s.exhausts, 1);
      // Successful seeds only: an exhausted seed's budget burn is not a
      // shipped case's latency.
      expect(s.totalMs, 400);
      expect(s.p50, 100);
      expect(s.p95, 300);
      expect(s.max, 300);
      expect(s.clueCounts, {5: 1, 7: 1});
    });

    test('an exhaust-only sweep reports ok 0 and no quantiles', () {
      final s = summarizeSweep(const [(seed: 1, ms: 9000, clues: null)]);
      expect(s.ok, 0);
      expect(s.exhausts, 1);
      expect(s.p50, -1);
      expect(s.p95, -1);
      expect(s.max, -1);
      expect(s.clueCounts, isEmpty);
    });
  });

  group('sweepLatency', () {
    test('measures every seed in order and streams each row (#98)', () {
      final seen = <SweepRow>[];
      final rows = sweepLatency(Difficulty.easy, end: 5, onRow: seen.add);
      expect([for (final r in rows) r.seed], [1, 2, 3, 4, 5]);
      expect(seen, rows);
      for (final r in rows) {
        expect(r.ms, greaterThanOrEqualTo(0));
        expect(
          r.clues,
          inInclusiveRange(Difficulty.easy.minClues, Difficulty.easy.maxClues),
          reason: 'easy seed ${r.seed} ships a clue count outside its window',
        );
      }
    });

    test('the default range is the 150-seed evidence sweep', () {
      // The CLI's default span; asserted through the parser so the tool and
      // the documented method cannot drift apart.
      final parsed = parseArgs(const []);
      expect(parsed!.difficulty, Difficulty.hard);
      expect((parsed.start, parsed.end), (1, 150));
      final narrow = parseArgs(const ['standard', '7', '9'])!;
      expect(narrow.difficulty, Difficulty.standard);
      expect((narrow.start, narrow.end), (7, 9));
      expect(parseArgs(const ['hard', '9', '7']), isNull, reason: 'inverted');
      // A lone difficulty sweeps its default range, per the advertised
      // `[<difficulty> [<start> <end>]]` usage (review of issue #98).
      final bare = parseArgs(const ['standard'])!;
      expect(bare.difficulty, Difficulty.standard);
      expect((bare.start, bare.end), (1, 150));
      expect(parseArgs(const ['nope']), isNull, reason: 'unknown difficulty');
      expect(parseArgs(const ['hard', '1']), isNull, reason: 'lone bound');
    });

    test('an exhausted seed is reported, not thrown', () {
      final rows = sweepLatency(
        Difficulty.easy,
        end: 2,
        generate: (_) => throw StateError('no case'),
      );
      expect([for (final r in rows) r.clues], [null, null]);
      expect(summarizeSweep(rows).exhausts, 2);
    });
  });

  group('formatRow', () {
    test('one line per seed: the clue count, or the exhaust', () {
      expect(
        formatRow(Difficulty.hard, (seed: 1, ms: 555, clues: 17)),
        'hard 1 -> 555 ms clues=17',
      );
      expect(
        formatRow(Difficulty.hard, (seed: 7, ms: 1234, clues: null)),
        'hard 7 -> exhausts after 1234 ms',
      );
    });
  });
}
