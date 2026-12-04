import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/models.dart';

/// Issue #98: one widening window of hard 9×9 layouts accepts about half a
/// percent of them, so a seed whose whole first window failed used to
/// exhaust — the later windows re-walked the same layouts with only a wider
/// clue window. Hard now draws fresh layouts per window; easy and standard
/// keep re-walking theirs so their pinned output does not move.
void main() {
  test('hard draws fresh attempt seeds for every widening window', () {
    for (var attempt = 0; attempt < 40; attempt++) {
      final first = attemptSeedFor(Difficulty.hard, 7, 0, attempt);
      for (var widen = 1; widen <= 3; widen++) {
        expect(
          attemptSeedFor(Difficulty.hard, 7, widen, attempt),
          isNot(first),
          reason: 'hard attempt $attempt repeats in window $widen',
        );
      }
    }
  });

  test('easy and standard re-walk their first window in every later one', () {
    for (final difficulty in [Difficulty.easy, Difficulty.standard]) {
      for (var attempt = 0; attempt < 40; attempt++) {
        final first = attemptSeedFor(difficulty, 7, 0, attempt);
        for (var widen = 1; widen <= 3; widen++) {
          expect(
            attemptSeedFor(difficulty, 7, widen, attempt),
            first,
            reason: '$difficulty attempt $attempt moves in window $widen',
          );
        }
      }
    }
  });

  test('the windows of one seed never repeat an attempt seed', () {
    final seen = <int>{};
    for (var widen = 0; widen <= 3; widen++) {
      for (var attempt = 0; attempt < 600; attempt++) {
        expect(
          seen.add(attemptSeedFor(Difficulty.hard, 98, widen, attempt)),
          isTrue,
        );
      }
    }
  });
}
