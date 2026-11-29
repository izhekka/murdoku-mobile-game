import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/models.dart';

import 'golden_digest_test.dart';

/// Issue #115: hard boards place 12 blocking items drawn from 3-6 distinct
/// sprite-backed kinds, every present kind 2-4 times (duplicated kinds
/// weaken the item cards' keep-masks). Easy/standard keep their old shape:
/// all-distinct blocking kinds at counts 5/8, byte-identical output.
void main() {
  test('hard property: 12 blocking items, kinds 3-6 distinct, every kind 2-4 times (issue #115)', () {
    for (var seed = 1; seed <= 100; seed++) {
      final c = generateCase(difficulty: Difficulty.hard, seed: seed);

      final blocking = c.objects.where((o) => !o.occupiable).toList();
      expect(blocking.length, 12, reason: 'seed $seed: hard blocking count');

      // Per-kind counts all in [2, 4]; distinct kinds in [3, 6].
      final counts = <ObjectKind, int>{};
      for (final o in blocking) {
        counts[o.kind] = (counts[o.kind] ?? 0) + 1;
      }
      expect(
        counts.keys.length,
        inInclusiveRange(3, 6),
        reason: 'seed $seed: distinct blocking kinds ${counts.keys.length}',
      );
      for (final entry in counts.entries) {
        expect(
          entry.value,
          inInclusiveRange(2, 4),
          reason: 'seed $seed: kind ${entry.key.name} count',
        );
      }

      // Occupiable side untouched: 5 seats, chair/sofa cycling. The seat
      // kinds cycle the shuffled [chair, sofa] list, so the 5-seat pattern
      // must be [a, b, a, b, a] with {a, b} == {chair, sofa}.
      final seats = c.objects.where((o) => o.occupiable).toList();
      expect(seats.length, 5, reason: 'seed $seed: seat count');
      expect(seats.map((o) => o.id).toList(), [
        'o0',
        'o1',
        'o2',
        'o3',
        'o4',
      ], reason: 'seed $seed: occupiable ids precede blocking ids');
      final seatKinds = seats.map((o) => o.kind).toList();
      expect(seatKinds.toSet(), {
        ObjectKind.chair,
        ObjectKind.sofa,
      }, reason: 'seed $seed: seats are chair/sofa only');
      expect(seatKinds, [
        seatKinds[0],
        seatKinds[1],
        seatKinds[0],
        seatKinds[1],
        seatKinds[0],
      ], reason: 'seed $seed: chair/sofa cycle broken');
      for (final s in seats) {
        expect(kindOccupiable(s.kind), isTrue, reason: 'seed $seed');
      }

      // Blocking items never on the victim cell, a guest cell, or a used
      // cell (no stacking at all; every cell holds at most one object).
      final positions = c.objects.map((o) => o.pos).toSet();
      expect(
        positions.length,
        c.objects.length,
        reason: 'seed $seed: one item per cell',
      );
      for (final o in blocking) {
        expect(
          o.pos,
          isNot(c.victimPos),
          reason: 'seed $seed: victim cell bare',
        );
        expect(
          c.solution.values.contains(o.pos),
          isFalse,
          reason: 'seed $seed: blocking furniture never under a guest',
        );
        expect(
          kindOccupiable(o.kind),
          isFalse,
          reason: 'seed $seed: blocking kind is not occupiable',
        );
      }
    }
  });

  test('easy/standard keep all-distinct blocking kinds and counts 5/8 (issue #115)', () {
    for (final difficulty in [Difficulty.easy, Difficulty.standard]) {
      for (var seed = 1; seed <= 50; seed++) {
        final c = generateCase(difficulty: difficulty, seed: seed);
        final blocking = c.objects.where((o) => !o.occupiable).toList();
        expect(
          blocking.length,
          difficulty.blockingCount,
          reason: 'seed $seed/${difficulty.name}: blocking count',
        );
        expect(
          blocking.map((o) => o.kind).toSet().length,
          blocking.length,
          reason: 'seed $seed/${difficulty.name}: kinds must stay distinct',
        );
      }
    }
  });

  test(
    'non-hard golden entries re-measure byte-identical (issues #115, #116)',
    () {
      // The #115 hard placement draws its extra rng ONLY on the hard path.
      // Since then, #116's ADR 0012 skips deliberately changed standard clue
      // output — so this pin now checks that every non-hard committed golden
      // entry matches live generation (a drift is a pin/bookkeeping error,
      // not a hard-path rng leak).
      for (final entry in golden.entries) {
        if (entry.key.startsWith('hard/')) continue;
        final parts = entry.key.split('/');
        final digest = digestCase(
          generateCase(
            difficulty: DifficultyX.fromName(parts[0]),
            seed: int.parse(parts[1]),
          ),
        );
        expect(
          digest,
          entry.value,
          reason: '${entry.key} drifted — easy/standard stream leak',
        );
      }
    },
  );

  test('hard split helper: k=3/4/5/6 each produce parts in [2,4] summing to 12 (issue #115)', () {
    final kinds = spriteBackedBlockingKinds.toList();
    for (final k in [3, 4, 5, 6]) {
      final chosen = kinds.sublist(0, k);
      final counts = hardBlockingCounts(chosen);
      expect(
        counts.keys.toSet(),
        chosen.toSet(),
        reason: 'k=$k: counts keyed by exactly the chosen kinds',
      );
      expect(
        counts.values.every((v) => v >= 2 && v <= 4),
        isTrue,
        reason: 'k=$k: parts ${counts.values} out of [2, 4]',
      );
      expect(
        counts.values.fold<int>(0, (a, b) => a + b),
        12,
        reason: 'k=$k: parts must sum to 12',
      );
    }
  });
}
