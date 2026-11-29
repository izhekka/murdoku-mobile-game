import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/models.dart';

/// Issue #118 room-shape sweep: ≥100 seeds × 3 difficulties — exactly one
/// guest in the victim's room (the murderer), easy covers all 4 rooms,
/// standard/hard sweeps exhibit shared rooms AND empty rooms, row/column
/// uniqueness intact.
void main() {
  test('placement obeys the new room rule over 150 seeds per difficulty', () {
    final emptyRoomSeen = <Difficulty, bool>{};
    final sharedRoomSeen = <Difficulty, bool>{};
    for (final difficulty in Difficulty.values) {
      emptyRoomSeen[difficulty] = false;
      sharedRoomSeen[difficulty] = false;
      final g = difficulty.gridSize;
      final (minRooms, maxRooms) = roomCountRange(g);
      for (var seed = 1; seed <= 150; seed++) {
        // The recovery-capable start is the playable path: post-#118 the
        // engine lost the room-quota channels, and bare generation keeps
        // daily-corridor-style basins (measured 1/150 at standard) that
        // the recovery windows resolve (issues 45/71 precedent).
        final c = generateCaseWithRecovery(difficulty: difficulty, seed: seed);

        // Room count within the grid-size caps; suspects stay one per
        // row (board size).
        expect(c.rooms.length, inInclusiveRange(minRooms, maxRooms));
        expect(c.suspects.length, g);
        expect(c.gridSize, g);

        // Room ids stay r0..r(count-1).
        expect(c.rooms.map((r) => r.id).toSet(), {
          for (var i = 0; i < c.rooms.length; i++) 'r$i',
        });

        // Rows and columns keep exactly one guest each.
        expect(
          c.solution.values.map((p) => p.row).toSet().length,
          g,
          reason: 'seed $seed row uniqueness',
        );
        expect(
          c.solution.values.map((p) => p.col).toSet().length,
          g,
          reason: 'seed $seed column uniqueness',
        );

        // Exactly one guest in the victim's room — the murderer.
        final victimRoom = roomOf(c.rooms, c.victimPos)!;
        final occupants = [
          for (final e in c.solution.entries)
            if (roomOf(c.rooms, e.value) == victimRoom) e.key,
        ];
        expect(occupants, [
          c.murdererId,
        ], reason: 'seed $seed: $difficulty victim-room occupants $occupants');

        // Shared/empty room bookkeeping for the sweep-level assertions.
        final guestsPerRoom = <String, int>{};
        for (final cell in c.solution.values) {
          final rid = roomOf(c.rooms, cell)!;
          guestsPerRoom[rid] = (guestsPerRoom[rid] ?? 0) + 1;
        }
        if (guestsPerRoom.values.any((n) => n >= 2)) {
          sharedRoomSeen[difficulty] = true;
        }
        if (guestsPerRoom.length < c.rooms.length) {
          emptyRoomSeen[difficulty] = true;
        }

        // Easy covers every room (5 guests, 4 rooms: one room holds 2).
        if (difficulty == Difficulty.easy) {
          expect(
            guestsPerRoom.keys.toSet(),
            c.rooms.map((r) => r.id).toSet(),
            reason: 'seed $seed: easy must cover all 4 rooms',
          );
          expect(c.rooms.length, 4);
        }
      }

      // Standard and hard: the sweep must include shared rooms AND empty
      // rooms — the whole point of freeing room occupancy.
      if (difficulty != Difficulty.easy) {
        expect(
          sharedRoomSeen[difficulty],
          isTrue,
          reason: '$difficulty sweep never saw a shared room',
        );
        expect(
          emptyRoomSeen[difficulty],
          isTrue,
          reason: '$difficulty sweep never saw an empty room',
        );
      }
    }
  });
}
