@Tags(['raster'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/deduction_engine.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/models.dart';

/// Issue 130 / ADR 0021: on seeds 0..150 per level (issue #98 pins every
/// generator battery leg at 0..150 — a 9×9 case takes about 0.8 s) every
/// shipped standard and hard case keeps at least [minVictimRoomReach]
/// guests able to reach the victim's room after the singles pass, never
/// places the murderer there, and ships at most one InLine/SameRow/SameCol
/// card (easy: cap only).
({int reach, bool murdererPlaced, int placed}) _measure(MurderCase c) {
  final pass = DeductionEngine(
    gridSize: c.gridSize,
    rooms: c.rooms,
    clues: c.clues,
    suspectIds: [for (final s in c.suspects) s.id],
    victimPos: c.victimPos,
    objects: c.objects,
    tier: DeductionTier.singles,
  ).singlesPass()!;
  final room = c.rooms.firstWhere((r) => r.cells.contains(c.victimPos));
  return (
    reach: pass.candidates.values
        .where((v) => v.any(room.cells.contains))
        .length,
    murdererPlaced: pass.placed.contains(c.murdererId),
    placed: pass.placed.length,
  );
}

void main() {
  for (final d in Difficulty.values) {
    test('${d.name} seeds 0..150: candidate gate and positional cap', () {
      for (var s = 0; s <= 150; s++) {
        final c = generateCase(difficulty: d, seed: s);
        final m = _measure(c);
        expect(overPositionalCap(c.clues), isFalse, reason: '${d.name} $s');
        if (d == Difficulty.easy) {
          // ADR 0021: easy is singles-solvable, so the pass places the
          // murderer and only him reaches the victim's room (reach 1).
          expect(m.reach, 1, reason: 'easy $s');
          continue;
        }
        expect(m.murdererPlaced, isFalse, reason: '${d.name} $s');
        expect(
          m.reach,
          greaterThanOrEqualTo(minVictimRoomReach(d)),
          reason: '${d.name} $s',
        );
      }
    }, timeout: const Timeout(Duration(minutes: 4)));
  }
}
