import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/deduction_engine.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/models.dart';
import 'package:murdoku/domain/solver.dart';

import '../../support/generated_case.dart';

/// Issue #106: every generated case must be verified solvable by a human
/// chain of deductions. 50-seed sweep per difficulty (issue #98: a 9×9 hard
/// case takes ~0.8 s to generate and chain-solve, and the file was the
/// quality gate's slowest): the shipped clue set fully solves under the
/// difficulty's tier, the trace places all guests on the stored solution,
/// uniqueness still holds (soundness cross-check), easy solves tier-1-only,
/// and the unchanged difficulty knobs are respected. The generator's own
/// chain gate still verifies every shipped case in the wider sweeps.
///
/// The two sweeps share one generated case per seed ([generatedCase]); the
/// counter pin runs first because it measures the cases' first generation.
void main() {
  test('the final chain gate drops no attempt (seeds 1..50, issue #120)', () {
    for (final difficulty in Difficulty.values) {
      final before = chainGateDrops;
      for (var seed = 1; seed <= 50; seed++) {
        generatedCase(difficulty, seed);
      }
      expect(chainGateDrops, before, reason: '$difficulty dropped attempts');
    }
  });

  test('every generated case solves by a full deduction chain (50 seeds per difficulty, issue #106)', () {
    for (final difficulty in Difficulty.values) {
      for (var seed = 1; seed <= 50; seed++) {
        final c = generatedCase(difficulty, seed);
        final g = difficulty.gridSize;
        final ids = c.suspects.map((s) => s.id).toList();
        final reason = '$difficulty seed $seed';

        // 1. chain found: the shipped set solves under the difficulty tier.
        final trace = DeductionEngine(
          gridSize: g,
          rooms: c.rooms,
          clues: c.clues,
          suspectIds: ids,
          victimPos: c.victimPos,
          objects: c.objects,
          tier: deductionTierFor(difficulty),
        ).solve();
        expect(trace, isNotNull, reason: '$reason: no deduction chain');

        // 2. trace complete and equal to the stored solution (soundness).
        final placed = {for (final step in trace!) step.guestId: step.cell};
        expect(placed.length, g, reason: '$reason: incomplete trace');
        expect(placed, c.solution, reason: '$reason: trace ≠ solution');

        // 3. uniqueness cross-check on the shipped set.
        expect(
          countSolutions(
            gridSize: g,
            rooms: c.rooms,
            clues: c.clues,
            suspectIds: ids,
            victimPos: c.victimPos,
            objects: c.objects,
          ),
          1,
          reason: '$reason: shipped set not unique',
        );

        // 4. easy additionally solves without the uniqueness probes.
        if (difficulty == Difficulty.easy) {
          final tier1 = DeductionEngine(
            gridSize: g,
            rooms: c.rooms,
            clues: c.clues,
            suspectIds: ids,
            victimPos: c.victimPos,
            objects: c.objects,
            tier: DeductionTier.singles,
          ).solve();
          expect(tier1, isNotNull, reason: '$reason: easy not tier-1-solvable');
        }

        // 5. unchanged knobs: clue window (attempts may widen max by up to
        // +3), negated cap, per-suspect coverage.
        expect(
          c.clues.length,
          inInclusiveRange(difficulty.minClues, difficulty.maxClues + 3),
          reason: '$reason: clue count ${c.clues.length} out of window',
        );
        expect(
          c.clues.where((cl) => cl.negated).length,
          lessThanOrEqualTo(difficulty.maxNegatedClues),
          reason: '$reason: negated cap exceeded',
        );
        final covered = c.clues.map((cl) => cl.suspectId).toSet();
        for (final s in c.suspects) {
          expect(
            covered.contains(s.id),
            isTrue,
            reason: '$reason: suspect ${s.id} has no clue',
          );
        }
      }
    }
  });

  test('generateCaseWithRecovery reproduces the same case per seed (#120)', () {
    for (final difficulty in Difficulty.values) {
      for (final seed in [7, 23, 51]) {
        final a = generateCaseWithRecovery(difficulty: difficulty, seed: seed);
        final b = generateCaseWithRecovery(difficulty: difficulty, seed: seed);
        expect(a.seed, b.seed);
        expect(
          [for (final c in a.clues) c.toJson()],
          [for (final c in b.clues) c.toJson()],
        );
      }
    }
  });

  test('ensureChainSolvable: passes a shipped set, throws on a dead set', () {
    final c = generateCase(difficulty: Difficulty.easy, seed: 1);
    final ids = c.suspects.map((s) => s.id).toList();
    expect(
      () => ensureChainSolvable(
        g: c.gridSize,
        rooms: c.rooms,
        clues: c.clues,
        ids: ids,
        victimPos: c.victimPos,
        objects: c.objects,
        tier: deductionTierFor(Difficulty.easy),
      ),
      returnsNormally,
    );
    // Two exclusive room pins for s0 — no chain can ever place it.
    final dead = [
      InRoom(suspectId: 's0', roomId: c.rooms.first.id, negated: false),
      InRoom(suspectId: 's0', roomId: c.rooms.last.id, negated: false),
    ];
    expect(
      () => ensureChainSolvable(
        g: c.gridSize,
        rooms: c.rooms,
        clues: dead,
        ids: ids,
        victimPos: c.victimPos,
        objects: c.objects,
        tier: deductionTierFor(Difficulty.easy),
      ),
      throwsStateError,
    );
  });
}
