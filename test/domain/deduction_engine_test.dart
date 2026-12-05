import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/deduction_engine.dart';
import 'package:murdoku/domain/models.dart';
import 'package:murdoku/domain/solver.dart';

import '../support/generated_case.dart';

/// Unit tests for the deduction engine (issue #106).
///
/// Fixed 3×3 fixture: rooms r0 = {(0,0),(0,1),(1,0)}, r1 = {(0,2),(1,1),
/// (1,2)}, r2 = {(2,0),(2,1),(2,2)}; suspects s0..s2; victim at (2,2).
/// `filter()` exposes the init + clue-filter fixpoint, so every filter rule
/// (six kinds × two polarities, victim-target unary vs suspect-target
/// relational) is asserted against hand-computed surviving cell sets.
void main() {
  Pos p(int row, int col) => (row: row, col: col);

  final rooms = [
    RoomDef(id: 'r0', name: 'R0', cells: [p(0, 0), p(0, 1), p(1, 0)]),
    RoomDef(id: 'r1', name: 'R1', cells: [p(0, 2), p(1, 1), p(1, 2)]),
    RoomDef(id: 'r2', name: 'R2', cells: [p(2, 0), p(2, 1), p(2, 2)]),
  ];

  /// Every cell minus the victim cell — the no-objects init candidate set.
  final all8 = {
    p(0, 0),
    p(0, 1),
    p(0, 2),
    p(1, 0),
    p(1, 1),
    p(1, 2),
    p(2, 0),
    p(2, 1),
  };

  DeductionEngine engine(
    List<Clue> clues, {
    List<ObjectDef> objects = const [],
  }) => DeductionEngine(
    gridSize: 3,
    rooms: rooms,
    clues: clues,
    suspectIds: const ['s0', 's1', 's2'],
    victimPos: p(2, 2),
    objects: objects,
    tier: DeductionTier.probes,
  );

  Set<Pos> surviving(Map<String, Set<Pos>> f, String id) => f[id]!;

  group('unary clue filters (victim/room/object anchored)', () {
    test('InRoom positive keeps the room cells', () {
      final f = engine([InRoom(suspectId: 's0', roomId: 'r1', negated: false)])
          .filter();
      expect(surviving(f, 's0'), {p(0, 2), p(1, 1), p(1, 2)});
    });

    test('InRoom negated removes the room cells', () {
      final f = engine([InRoom(suspectId: 's0', roomId: 'r1', negated: true)])
          .filter();
      expect(surviving(f, 's0'), all8.difference({p(0, 2), p(1, 1), p(1, 2)}));
    });

    test('BesideObject positive keeps the item-room cells (ADR 0004)', () {
      final obj = ObjectDef(id: 'o0', kind: ObjectKind.table, pos: p(1, 0));
      final f = engine(
        [BesideObject(suspectId: 's0', objectId: 'o0', negated: false)],
        objects: [obj],
      ).filter();
      // The room's blocking cell itself is gone from the init candidates.
      expect(surviving(f, 's0'), {p(0, 0), p(0, 1)});
    });

    test('BesideObject negated removes the item-room cells', () {
      final obj = ObjectDef(id: 'o0', kind: ObjectKind.table, pos: p(1, 0));
      final f = engine(
        [BesideObject(suspectId: 's0', objectId: 'o0', negated: true)],
        objects: [obj],
      ).filter();
      expect(surviving(f, 's0'), all8.difference({p(0, 0), p(0, 1), p(1, 0)}));
    });

    test(
      'SameRow(victim) positive keeps the victim row minus the victim cell',
      () {
        final f = engine([
          SameRow(suspectId: 's0', targetId: victimId, negated: false),
        ]).filter();
        expect(surviving(f, 's0'), {p(2, 0), p(2, 1)});
      },
    );

    test('SameRow(victim) negated removes the victim row', () {
      final f = engine([
        SameRow(suspectId: 's0', targetId: victimId, negated: true),
      ]).filter();
      expect(surviving(f, 's0'), {
        p(0, 0),
        p(0, 1),
        p(0, 2),
        p(1, 0),
        p(1, 1),
        p(1, 2),
      });
    });

    test(
      'SameCol(victim) positive keeps the victim column minus the victim',
      () {
        final f = engine([
          SameCol(suspectId: 's0', targetId: victimId, negated: false),
        ]).filter();
        expect(surviving(f, 's0'), {p(0, 2), p(1, 2)});
      },
    );

    test('SameCol(victim) negated removes the victim column', () {
      final f = engine([
        SameCol(suspectId: 's0', targetId: victimId, negated: true),
      ]).filter();
      expect(surviving(f, 's0'), {
        p(0, 0),
        p(0, 1),
        p(1, 0),
        p(1, 1),
        p(2, 0),
        p(2, 1),
      });
    });

    test('Direction north(victim) positive keeps the rows above', () {
      final f = engine([
        DirectionClue(
          suspectId: 's0',
          targetId: victimId,
          direction: Direction.north,
          negated: false,
        ),
      ]).filter();
      expect(surviving(f, 's0'), {
        p(0, 0),
        p(0, 1),
        p(0, 2),
        p(1, 0),
        p(1, 1),
        p(1, 2),
      });
    });

    test('Direction north(victim) negated keeps row ≥ victim row', () {
      final f = engine([
        DirectionClue(
          suspectId: 's0',
          targetId: victimId,
          direction: Direction.north,
          negated: true,
        ),
      ]).filter();
      expect(surviving(f, 's0'), {p(2, 0), p(2, 1)});
    });

    test('Beside(victim) positive keeps Manhattan-1 neighbors', () {
      final f = engine([
        Beside(suspectId: 's0', targetId: victimId, negated: false),
      ]).filter();
      expect(surviving(f, 's0'), {p(1, 2), p(2, 1)});
    });

    test('Beside(victim) negated removes the Manhattan-1 neighbors', () {
      final f = engine([
        Beside(suspectId: 's0', targetId: victimId, negated: true),
      ]).filter();
      expect(surviving(f, 's0'), {
        p(0, 0),
        p(0, 1),
        p(0, 2),
        p(1, 0),
        p(1, 1),
        p(2, 0),
      });
    });
  });

  group('relational clue filters (suspect target, arc-consistent)', () {
    /// s1 pinned to the single cell (2,1): west-of-victim ∩ beside-victim.
    List<Clue> pinS1To21() => [
      DirectionClue(
        suspectId: 's1',
        targetId: victimId,
        direction: Direction.west,
        negated: false,
      ),
      Beside(suspectId: 's1', targetId: victimId, negated: false),
    ];

    test('SameRow positive intersects both guests into the shared row', () {
      final f = engine([
        ...pinS1To21(),
        SameRow(suspectId: 's0', targetId: 's1', negated: false),
      ]).filter();
      expect(surviving(f, 's0'), {p(2, 0), p(2, 1)});
      expect(surviving(f, 's1'), {p(2, 1)});
    });

    test('SameRow negated removes a single-row target row', () {
      final f = engine([
        ...pinS1To21(),
        SameRow(suspectId: 's0', targetId: 's1', negated: true),
      ]).filter();
      expect(surviving(f, 's0'), {
        p(0, 0),
        p(0, 1),
        p(0, 2),
        p(1, 0),
        p(1, 1),
        p(1, 2),
      });
      // Target keeps its candidates: s0 spans ≥ 2 rows, so nothing to remove.
      expect(surviving(f, 's1'), {p(2, 1)});
    });

    test('SameRow negated is a no-op when the target spans several rows', () {
      // s1 restricted to r1 (rows 0 and 1): no single row to subtract, so
      // arc-consistent filtering removes nothing anywhere.
      final f = engine([
        InRoom(suspectId: 's1', roomId: 'r1', negated: false),
        SameRow(suspectId: 's0', targetId: 's1', negated: true),
      ]).filter();
      expect(surviving(f, 's0'), all8);
      expect(surviving(f, 's1'), {p(0, 2), p(1, 1), p(1, 2)});
    });

    test('SameCol positive intersects both guests into the shared column', () {
      final f = engine([
        ...pinS1To21(),
        SameCol(suspectId: 's0', targetId: 's1', negated: false),
      ]).filter();
      expect(surviving(f, 's0'), {p(0, 1), p(1, 1), p(2, 1)});
      expect(surviving(f, 's1'), {p(2, 1)});
    });

    test('SameCol negated removes a single-column target column', () {
      final f = engine([
        ...pinS1To21(),
        SameCol(suspectId: 's0', targetId: 's1', negated: true),
      ]).filter();
      expect(surviving(f, 's0'), {p(0, 0), p(0, 2), p(1, 0), p(1, 2), p(2, 0)});
      expect(surviving(f, 's1'), {p(2, 1)});
    });

    test(
      'Direction north positive keeps rows strictly above the target span',
      () {
        final f = engine([
          ...pinS1To21(),
          DirectionClue(
            suspectId: 's0',
            targetId: 's1',
            direction: Direction.north,
            negated: false,
          ),
        ]).filter();
        expect(surviving(f, 's0'), {
          p(0, 0),
          p(0, 1),
          p(0, 2),
          p(1, 0),
          p(1, 1),
          p(1, 2),
        });
        expect(surviving(f, 's1'), {p(2, 1)});
      },
    );

    test('Direction north negated keeps rows at or below the target', () {
      final f = engine([
        ...pinS1To21(),
        DirectionClue(
          suspectId: 's0',
          targetId: 's1',
          direction: Direction.north,
          negated: true,
        ),
      ]).filter();
      expect(surviving(f, 's0'), {p(2, 0), p(2, 1)});
      expect(surviving(f, 's1'), {p(2, 1)});
    });

    test('Direction west positive keeps columns left of the target', () {
      final f = engine([
        ...pinS1To21(),
        DirectionClue(
          suspectId: 's0',
          targetId: 's1',
          direction: Direction.west,
          negated: false,
        ),
      ]).filter();
      expect(surviving(f, 's0'), {p(0, 0), p(1, 0), p(2, 0)});
      expect(surviving(f, 's1'), {p(2, 1)});
    });

    test('Direction west negated keeps columns at or right of the target', () {
      final f = engine([
        ...pinS1To21(),
        DirectionClue(
          suspectId: 's0',
          targetId: 's1',
          direction: Direction.west,
          negated: true,
        ),
      ]).filter();
      expect(surviving(f, 's0'), {p(0, 1), p(0, 2), p(1, 1), p(1, 2), p(2, 1)});
      expect(surviving(f, 's1'), {p(2, 1)});
    });

    test('Direction east positive keeps columns right of the target', () {
      final f = engine([
        ...pinS1To21(),
        DirectionClue(
          suspectId: 's0',
          targetId: 's1',
          direction: Direction.east,
          negated: false,
        ),
      ]).filter();
      expect(surviving(f, 's0'), {p(0, 2), p(1, 2)});
      expect(surviving(f, 's1'), {p(2, 1)});
    });

    test('Direction east negated keeps columns at or left of the target', () {
      final f = engine([
        ...pinS1To21(),
        DirectionClue(
          suspectId: 's0',
          targetId: 's1',
          direction: Direction.east,
          negated: true,
        ),
      ]).filter();
      expect(surviving(f, 's0'), {
        p(0, 0),
        p(0, 1),
        p(1, 0),
        p(1, 1),
        p(2, 0),
        p(2, 1),
      });
      expect(surviving(f, 's1'), {p(2, 1)});
    });

    test(
      'Direction positive cascades over a multi-row target span (arc fixpoint)',
      () {
        // s1 spans rows {0,1} in column 2; s0 must sit strictly above row 1,
        // which in turn drops s1's row-0 support.
        final f = engine([
          SameCol(suspectId: 's1', targetId: victimId, negated: false),
          InRoom(suspectId: 's1', roomId: 'r1', negated: false),
          DirectionClue(
            suspectId: 's0',
            targetId: 's1',
            direction: Direction.north,
            negated: false,
          ),
        ]).filter();
        expect(surviving(f, 's0'), {p(0, 0), p(0, 1), p(0, 2)});
        expect(surviving(f, 's1'), {p(1, 2)});
      },
    );

    test('Beside positive keeps only cells adjacent to the pinned target', () {
      final f = engine([
        ...pinS1To21(),
        Beside(suspectId: 's0', targetId: 's1', negated: false),
      ]).filter();
      expect(surviving(f, 's0'), {p(1, 1), p(2, 0)});
      expect(surviving(f, 's1'), {p(2, 1)});
    });

    test(
      'Beside negated removes only cells adjacent to every target candidate',
      () {
        final f = engine([
          ...pinS1To21(),
          Beside(suspectId: 's0', targetId: 's1', negated: true),
        ]).filter();
        // Neighbors of (2,1) are {(1,1),(2,0),(2,2)} — the victim cell is
        // already gone at init, so exactly {(1,1),(2,0)} lose support.
        expect(surviving(f, 's0'), {
          p(0, 0),
          p(0, 1),
          p(0, 2),
          p(1, 0),
          p(1, 2),
          p(2, 1),
        });
        expect(surviving(f, 's1'), {p(2, 1)});
      },
    );

    test('Direction south positive over a pinned target kills the case', () {
      // s0 must sit strictly below row 2 — nothing left.
      final f = engine([
        ...pinS1To21(),
        DirectionClue(
          suspectId: 's0',
          targetId: 's1',
          direction: Direction.south,
          negated: false,
        ),
      ]).filter();
      expect(surviving(f, 's0'), isEmpty);
      expect(surviving(f, 's1'), isEmpty);
    });

    test('Direction south negated is a no-op over the bottom target', () {
      final f = engine([
        ...pinS1To21(),
        DirectionClue(
          suspectId: 's0',
          targetId: 's1',
          direction: Direction.south,
          negated: true,
        ),
      ]).filter();
      expect(surviving(f, 's0'), all8);
      expect(surviving(f, 's1'), {p(2, 1)});
    });

    test('SameRow negated also removes the suspect-side single row', () {
      // s0 pinned to (2,1) on the SUSPECT side: the negated SameRow(s1, s0)
      // removes row 2 from s1 — the symmetric half of the negated rule.
      final f = engine([
        DirectionClue(
          suspectId: 's0',
          targetId: victimId,
          direction: Direction.west,
          negated: false,
        ),
        Beside(suspectId: 's0', targetId: victimId, negated: false),
        SameRow(suspectId: 's1', targetId: 's0', negated: true),
      ]).filter();
      expect(surviving(f, 's0'), {p(2, 1)});
      expect(surviving(f, 's1'), {
        p(0, 0),
        p(0, 1),
        p(0, 2),
        p(1, 0),
        p(1, 1),
        p(1, 2),
      });
    });

    test('a relational clue on an emptied mask is a no-op (guard path)', () {
      // Contradictory room pins empty s0 mid-pass; the following direction
      // clue then runs against an empty mask and must not crash.
      final f = engine([
        const InRoom(suspectId: 's0', roomId: 'r0', negated: false),
        const InRoom(suspectId: 's0', roomId: 'r1', negated: false),
        const DirectionClue(
          suspectId: 's0',
          targetId: 's1',
          direction: Direction.north,
          negated: false,
        ),
      ]).filter();
      expect(surviving(f, 's0'), isEmpty);
      expect(surviving(f, 's1'), all8);
    });
  });

  group('unary victim strips from the top-left victim', () {
    // Victim at (0,0): south/east strips are the populated halves here.
    DeductionEngine engineTopLeft(List<Clue> clues) => DeductionEngine(
      gridSize: 3,
      rooms: rooms,
      clues: clues,
      suspectIds: const ['s0', 's1', 's2'],
      victimPos: p(0, 0),
      objects: const [],
      tier: DeductionTier.probes,
    );

    test('Direction south(victim) positive keeps the rows below', () {
      final f = engineTopLeft([
        DirectionClue(
          suspectId: 's0',
          targetId: victimId,
          direction: Direction.south,
          negated: false,
        ),
      ]).filter();
      expect(surviving(f, 's0'), {
        p(1, 0),
        p(1, 1),
        p(1, 2),
        p(2, 0),
        p(2, 1),
        p(2, 2),
      });
    });

    test('Direction south(victim) negated keeps the victim row', () {
      final f = engineTopLeft([
        DirectionClue(
          suspectId: 's0',
          targetId: victimId,
          direction: Direction.south,
          negated: true,
        ),
      ]).filter();
      expect(surviving(f, 's0'), {p(0, 1), p(0, 2)});
    });

    test('Direction east(victim) positive keeps the columns right', () {
      final f = engineTopLeft([
        DirectionClue(
          suspectId: 's0',
          targetId: victimId,
          direction: Direction.east,
          negated: false,
        ),
      ]).filter();
      expect(surviving(f, 's0'), {
        p(0, 1),
        p(0, 2),
        p(1, 1),
        p(1, 2),
        p(2, 1),
        p(2, 2),
      });
    });

    test('Direction east(victim) negated keeps the victim column', () {
      final f = engineTopLeft([
        DirectionClue(
          suspectId: 's0',
          targetId: victimId,
          direction: Direction.east,
          negated: true,
        ),
      ]).filter();
      expect(surviving(f, 's0'), {p(1, 0), p(2, 0)});
    });
  });

  group('9×9 board (high word of the candidate bitmask)', () {
    // Cells 63..80 live in the mask's high word — only a 9×9 board reaches
    // them (the #98 sizing). Row rooms make row 7 exactly cells 63..71.
    Pos p9(int row, int col) => (row: row, col: col);
    final rooms9 = [
      for (var row = 0; row < 9; row++)
        RoomDef(
          id: 'r$row',
          name: 'R$row',
          cells: [for (var col = 0; col < 9; col++) p9(row, col)],
        ),
    ];
    final allButVictim = {
      for (var row = 0; row < 9; row++)
        for (var col = 0; col < 9; col++) p9(row, col),
    }..remove(p9(0, 0));
    final row7 = {for (var col = 0; col < 9; col++) p9(7, col)};

    DeductionEngine engine9(List<Clue> clues) => DeductionEngine(
      gridSize: 9,
      rooms: rooms9,
      clues: clues,
      suspectIds: [for (var i = 0; i < 9; i++) 's$i'],
      victimPos: p9(0, 0),
      objects: const [],
      tier: DeductionTier.probes,
    );

    test('InRoom into row 7 keeps only high-word cells', () {
      final f = engine9([InRoom(suspectId: 's1', roomId: 'r7', negated: false)])
          .filter();
      expect(surviving(f, 's1'), row7);
    });

    test('InRoom negated out of row 7 clears high-word cells', () {
      final f = engine9([InRoom(suspectId: 's2', roomId: 'r7', negated: true)])
          .filter();
      expect(surviving(f, 's2'), allButVictim.difference(row7));
    });

    test('Direction south of the top-left victim spans both words', () {
      final f = engine9([
        DirectionClue(
          suspectId: 's3',
          targetId: victimId,
          direction: Direction.south,
          negated: false,
        ),
      ]).filter();
      expect(surviving(f, 's3'), allButVictim.where((c) => c.row >= 1).toSet());
    });
  });

  group('tier selection', () {
    test('easy maps to tier 1 (singles), standard/hard to tier 3 (probes)', () {
      expect(deductionTierFor(Difficulty.easy), DeductionTier.singles);
      expect(deductionTierFor(Difficulty.standard), DeductionTier.probes);
      expect(deductionTierFor(Difficulty.hard), DeductionTier.probes);
    });
  });

  group('init candidates', () {
    test(
      'blocking cells and the victim cell are removed; occupiable cells stay',
      () {
        final objects = [
          ObjectDef(
            id: 'oChair',
            kind: ObjectKind.chair,
            pos: p(2, 0),
            occupiable: true,
          ),
          ObjectDef(id: 'oTable', kind: ObjectKind.table, pos: p(2, 1)),
        ];
        final f = engine(const [], objects: objects).filter();
        expect(surviving(f, 's0'), all8.difference({p(2, 1)}));
      },
    );
  });

  group('tier-1 solve (propagation + naked/hidden singles)', () {
    // Hand-checked tier-1 chain, solution {s0:(0,0), s1:(1,2), s2:(2,1)}:
    // s2's room∩beside pin places it naked; the south direction then holds
    // s1 to row ≥ s0's span and column 0 / column 2 leave only s0 / s1
    // (hidden singles) — both placed as hidden singles.
    final chain = engine([
      const InRoom(suspectId: 's0', roomId: 'r0', negated: false),
      const InRoom(suspectId: 's1', roomId: 'r1', negated: false),
      const InRoom(suspectId: 's2', roomId: 'r2', negated: false),
      const Beside(suspectId: 's2', targetId: victimId, negated: false),
      const DirectionClue(
        suspectId: 's1',
        targetId: 's0',
        direction: Direction.south,
        negated: false,
      ),
    ]);

    test('returns the ordered placement trace with the right rules', () {
      expect(chain.solve(), [
        DeductionStep(
          guestId: 's2',
          cell: p(2, 1),
          rule: DeductionRule.nakedSingle,
        ),
        DeductionStep(
          guestId: 's0',
          cell: p(0, 0),
          rule: DeductionRule.hiddenSingle,
        ),
        DeductionStep(
          guestId: 's1',
          cell: p(1, 2),
          rule: DeductionRule.hiddenSingle,
        ),
      ]);
    });

    test(
      'structural propagation pins a guest only after others are placed',
      () {
        // Solution {s0:(2,1), s1:(0,0), s2:(1,2)}: s0 and s2 are room∩beside
        // pins (naked); s1's (0,0) falls out ONLY after both placements
        // structurally remove column 1 (kills (0,1)) and row 1 (kills (1,0)).
        final structural = engine([
          const InRoom(suspectId: 's0', roomId: 'r2', negated: false),
          const InRoom(suspectId: 's1', roomId: 'r0', negated: false),
          const InRoom(suspectId: 's2', roomId: 'r1', negated: false),
          const Beside(suspectId: 's0', targetId: victimId, negated: false),
          const Beside(suspectId: 's2', targetId: victimId, negated: false),
        ]);
        final trace = structural.solve();
        expect(
          [
            for (final step in trace ?? <DeductionStep>[])
              (step.guestId, step.cell),
          ],
          [('s0', p(2, 1)), ('s2', p(1, 2)), ('s1', p(0, 0))],
        );
      },
    );

    test('a stalled case returns null (tier 1)', () {
      final stalled = engine([
        const InRoom(suspectId: 's0', roomId: 'r0', negated: false),
      ]);
      expect(stalled.solve(), isNull);
    });
  });

  group('tier-3 uniqueness probes', () {
    // Unique-but-propagation-stalled fixture (searched 2026-11-28): the
    // shipped clue cards pin every guest only via contradiction probes —
    // tier 1 stalls, tier 3 must solve. Solution {s0:(0,0), s1:(1,1),
    // s2:(2,2)}, victim (0,1).
    final clues = [
      const DirectionClue(
        suspectId: 's1',
        targetId: 's2',
        direction: Direction.north,
        negated: false,
      ),
      const SameRow(suspectId: 's2', targetId: 's0', negated: true),
      const DirectionClue(
        suspectId: 's1',
        targetId: 's0',
        direction: Direction.west,
        negated: true,
      ),
      const DirectionClue(
        suspectId: 's2',
        targetId: 's1',
        direction: Direction.west,
        negated: true,
      ),
      const Beside(suspectId: 's1', targetId: 's2', negated: true),
      const Beside(suspectId: 's2', targetId: 's0', negated: true),
      const InRoom(suspectId: 's0', roomId: 'r2', negated: true),
      const DirectionClue(
        suspectId: 's1',
        targetId: victimId,
        direction: Direction.south,
        negated: false,
      ),
      const DirectionClue(
        suspectId: 's2',
        targetId: 's0',
        direction: Direction.south,
        negated: false,
      ),
      const DirectionClue(
        suspectId: 's0',
        targetId: victimId,
        direction: Direction.east,
        negated: true,
      ),
      const InRoom(suspectId: 's1', roomId: 'r1', negated: false),
    ];
    DeductionEngine fixture(DeductionTier tier) => DeductionEngine(
      gridSize: 3,
      rooms: rooms,
      clues: clues,
      suspectIds: const ['s0', 's1', 's2'],
      victimPos: p(0, 1),
      objects: const [],
      tier: tier,
    );

    test('tier 1 stalls on the fixture', () {
      expect(fixture(DeductionTier.singles).solve(), isNull);
    });

    test('tier 3 solves it, placements equal the brute-force solution', () {
      final trace = fixture(DeductionTier.probes).solve();
      expect(trace, isNotNull);
      final placed = {for (final s in trace!) s.guestId: s.cell};
      expect(placed, {'s0': p(0, 0), 's1': p(1, 1), 's2': p(2, 2)});
    });

    test('solve() is deterministic (same input → same trace)', () {
      final a = fixture(DeductionTier.probes).solve();
      final b = fixture(DeductionTier.probes).solve();
      expect(a, b);
    });

    test('fixture is unique — countSolutions cross-check', () {
      expect(
        countSolutions(
          gridSize: 3,
          rooms: rooms,
          clues: clues,
          suspectIds: const ['s0', 's1', 's2'],
          victimPos: p(0, 1),
          objects: const [],
        ),
        1,
      );
    });

    test('an empty candidate mask kills the case (contradiction form 1)', () {
      // Two exclusive room pins empty s0 outright.
      final dead = engine([
        const InRoom(suspectId: 's0', roomId: 'r0', negated: false),
        const InRoom(suspectId: 's0', roomId: 'r1', negated: false),
      ]);
      expect(dead.solve(), isNull);
    });

    test('an unfilled room no guest can take kills the case (form 2)', () {
      // s0 and s1 are both pinned to r0, and row 2 pins s2 — room r1 is
      // left with no possible guest, which the dead-check must catch.
      final dead = engine([
        const InRoom(suspectId: 's0', roomId: 'r0', negated: false),
        const InRoom(suspectId: 's1', roomId: 'r0', negated: false),
      ]);
      expect(dead.solve(), isNull);
    });
  });

  group('object-cell clue filters (issue 111, type unions per issue 113)', () {
    // Two chairs of ONE kind in different rooms: o0 (0,1) r0, o1 (1,2) r1.
    // Every keep-mask is a union over the kind's instances.
    final chair0 = ObjectDef(
      id: 'o0',
      kind: ObjectKind.chair,
      pos: p(0, 1),
      occupiable: true,
    );
    final chair1 = ObjectDef(
      id: 'o1',
      kind: ObjectKind.chair,
      pos: p(1, 2),
      occupiable: true,
    );

    test('OnObject keeps the union of instance cells; negated removes it', () {
      final f = engine(
        [OnObject(suspectId: 's0', objectId: 'o0', negated: false)],
        objects: [chair0, chair1],
      ).filter();
      expect(surviving(f, 's0'), {p(0, 1), p(1, 2)});
      final g = engine(
        [OnObject(suspectId: 's0', objectId: 'o0', negated: true)],
        objects: [chair0, chair1],
      ).filter();
      // No room clue here, so the negated mask applies to the full init set.
      expect(surviving(g, 's0'), all8.difference({p(0, 1), p(1, 2)}));
    });

    test('NearObject keeps the same-room neighbour union over all instances; '
        'instance cells and wall-only neighbours stay out', () {
      // o0 (0,1) r0 contributes {(0,0)} — its other neighbours (0,2),(1,1)
      // are r1 (behind the wall). o1 (1,2) r1 contributes {(0,2),(1,1)} —
      // (2,2) is r2. The instance cells themselves are NOT near (issue 113).
      final f = engine(
        [NearObject(suspectId: 's1', objectId: 'o0', negated: false)],
        objects: [chair0, chair1],
      ).filter();
      expect(surviving(f, 's1'), {p(0, 0), p(0, 2), p(1, 1)});
      final g = engine(
        [NearObject(suspectId: 's1', objectId: 'o0', negated: true)],
        objects: [chair0, chair1],
      ).filter();
      expect(surviving(g, 's1'), all8.difference({p(0, 0), p(0, 2), p(1, 1)}));
    });

    test(
      'NearObject with one instance keeps only its same-room neighbours',
      () {
        // Pre-113 this mask was the item cell plus ALL orthogonal neighbours;
        // now the wall neighbours and the item's own cell stay out.
        final f = engine(
          [NearObject(suspectId: 's1', objectId: 'o0', negated: false)],
          objects: [chair0],
        ).filter();
        expect(surviving(f, 's1'), {p(0, 0)});
        final g = engine(
          [NearObject(suspectId: 's1', objectId: 'o0', negated: true)],
          objects: [chair0],
        ).filter();
        expect(surviving(g, 's1'), all8.difference({p(0, 0)}));
      },
    );

    test('SoleNearObject keeps the near union for its guest and removes '
        '(near union ∪ instance cells) from every other guest', () {
      final f = engine(
        [SoleNearObject(suspectId: 's0', objectId: 'o0', negated: false)],
        objects: [chair0, chair1],
      ).filter();
      expect(surviving(f, 's0'), {p(0, 0), p(0, 2), p(1, 1)});
      final others = all8.difference({
        p(0, 0),
        p(0, 2),
        p(1, 1), // near union
        p(0, 1),
        p(1, 2), // instance cells
      });
      expect(surviving(f, 's1'), others);
      expect(surviving(f, 's2'), others);
    });

    test('BesideObject keeps the union of instance room masks; negated '
        'removes it', () {
      final f = engine(
        [BesideObject(suspectId: 's0', objectId: 'o0', negated: false)],
        objects: [chair0, chair1],
      ).filter();
      // r0 ∪ r1 (both hold a chair), occupiable cells included.
      expect(surviving(f, 's0'), {
        p(0, 0), p(0, 1), p(1, 0), // r0
        p(0, 2), p(1, 1), p(1, 2), // r1
      });
      final g = engine(
        [BesideObject(suspectId: 's0', objectId: 'o0', negated: true)],
        objects: [chair0, chair1],
      ).filter();
      expect(surviving(g, 's0'), {p(2, 0), p(2, 1)});
    });

    test('negated SoleNearObject throws ArgumentError (never ships)', () {
      expect(
        () => engine(
          [SoleNearObject(suspectId: 's0', objectId: 'o0', negated: true)],
          objects: [chair0],
        ).filter(),
        throwsArgumentError,
      );
    });
  });

  // -- issue #118: the room rule derives from the case shape ------------

  group('new-shape room rule', () {
    // 3×3 with FOUR rooms (rooms.length != gridSize → NEW). Victim at
    // (2,0) inside r3; the murderer s2 must end up alone in r3.
    final newRooms = [
      RoomDef(id: 'r0', name: 'R0', cells: [p(0, 0), p(0, 1)]),
      RoomDef(id: 'r1', name: 'R1', cells: [p(0, 2), p(1, 2)]),
      RoomDef(id: 'r2', name: 'R2', cells: [p(1, 0), p(1, 1)]),
      RoomDef(id: 'r3', name: 'R3', cells: [p(2, 0), p(2, 1), p(2, 2)]),
    ];

    DeductionEngine newEngine(
      List<Clue> clues, {
      List<ObjectDef> objects = const [],
      DeductionTier tier = DeductionTier.probes,
    }) => DeductionEngine(
      gridSize: 3,
      rooms: newRooms,
      clues: clues,
      suspectIds: const ['s0', 's1', 's2'],
      victimPos: p(2, 0),
      objects: objects,
      tier: tier,
    );

    test('the victim room acts as an exactly-one hidden-single house', () {
      // s0 is pinned to r2, s1 to r1 — neither can enter the victim's
      // room r3, so s2 is its sole possible entrant. A blocking item on
      // (2,2) leaves s2 exactly one victim-room cell; the intersection
      // with the pseudo-house places him and the trace records it.
      final clues = [
        InRoom(suspectId: 's0', roomId: 'r2', negated: false),
        InRoom(suspectId: 's1', roomId: 'r1', negated: false),
      ];
      final objects = [
        ObjectDef(id: 'o0', kind: ObjectKind.piano, pos: p(2, 2)),
      ];
      final trace = newEngine(clues, objects: objects).solve();
      expect(trace, isNotNull);
      expect(
        trace!.first,
        DeductionStep(
          guestId: 's2',
          cell: p(2, 1),
          rule: DeductionRule.hiddenSingle,
        ),
        reason: 'the victim-room pseudo-house places the murderer first',
      );
    });

    test('a placed guest does not clear his room (only the victim room)', () {
      // s0 pinned into r2 and later placed there must NOT push s2's
      // r2 candidates away — s2 may freely share r0. The chain completes
      // only if placed rooms stop being removed (legacy behavior would
      // starve the second guest for no structural reason on r3).
      final clues = [
        InRoom(suspectId: 's0', roomId: 'r2', negated: false),
        InRoom(suspectId: 's1', roomId: 'r1', negated: false),
      ];
      final objects = [
        ObjectDef(id: 'o0', kind: ObjectKind.piano, pos: p(2, 2)),
        ObjectDef(
          id: 'o1',
          kind: ObjectKind.chair,
          pos: p(1, 1),
          occupiable: true,
        ),
      ];
      final trace = newEngine(clues, objects: objects).solve();
      expect(trace, isNotNull);
      final placed = {for (final step in trace!) step.guestId: step.cell};
      expect(placed['s2'], p(2, 1));
      // s0 and s1 fill rows 0/1 around the fixed cells.
      expect(placed['s1'], p(0, 2));
      expect(placed['s0'], p(1, 0));
    });

    test('once the victim room holds a guest nobody else may enter it', () {
      // s2 pinned INTO the victim's room by a positive InRoom; after the
      // murderer enters, the whole room is removed — no second guest can
      // stay inside, so the case dies loudly instead of drifting.
      final clues = [
        InRoom(suspectId: 's1', roomId: 'r3', negated: false),
        InRoom(suspectId: 's2', roomId: 'r3', negated: false),
      ];
      expect(newEngine(clues).solve(), isNull);
    });

    test(
      'a case where nobody can enter the victim room is a contradiction',
      () {
        final clues = [
          for (final s in const ['s0', 's1', 's2'])
            InRoom(suspectId: s, roomId: 'r3', negated: true),
        ];
        expect(newEngine(clues).solve(), isNull);
      },
    );

    test('cross-check: a solved trace is always the unique solution', () {
      // Soundness mirror (issue #118): whenever the engine produces a full
      // trace, the brute-force count must be exactly 1 and the trace must
      // place every guest on the counted solution's cell.
      final solution = {'s0': p(1, 0), 's1': p(0, 2), 's2': p(2, 1)};
      final pool = <Clue>[
        InRoom(suspectId: 's0', roomId: 'r2', negated: false),
        InRoom(suspectId: 's1', roomId: 'r1', negated: false),
        InRoom(suspectId: 's2', roomId: 'r3', negated: false),
        InRoom(suspectId: 's0', roomId: 'r0', negated: true),
        InRoom(suspectId: 's1', roomId: 'r2', negated: true),
        InRoom(suspectId: 's2', roomId: 'r1', negated: true),
        SameRow(suspectId: 's0', targetId: 'V', negated: true),
        SameCol(suspectId: 's1', targetId: 'V', negated: true),
        SameRow(suspectId: 's2', targetId: 'V', negated: false),
      ];
      for (var mask = 1; mask < (1 << pool.length); mask++) {
        final clues = [
          for (var i = 0; i < pool.length; i++)
            if ((mask >> i) & 1 == 1) pool[i],
        ];
        final count = countSolutions(
          gridSize: 3,
          rooms: newRooms,
          clues: clues,
          suspectIds: const ['s0', 's1', 's2'],
          victimPos: p(2, 0),
          objects: const [],
        );
        final trace = newEngine(
          clues,
          tier: count == 1 ? DeductionTier.singles : DeductionTier.probes,
        ).solve();
        if (trace != null) {
          expect(count, 1, reason: 'clues ${clues.map((c) => c.toJson())}');
          final placed = {for (final step in trace) step.guestId: step.cell};
          expect(placed, solution);
        }
      }
    });
  });

  group('issue 120: a true card added to a solvable set stays solvable', () {
    // Standard requested seed 7 (7x7, 5 rooms): the 12-clue set stalled the
    // probe tier because a probe hypothesis placed two guests in the
    // victim's room in one pass and nothing flagged the conflict.
    Pos at(int col, int row) => (col: col, row: row);
    RoomDef room(String id, List<List<int>> cells) => RoomDef(
      id: id,
      name: id,
      cells: [for (final c in cells) at(c[0], c[1])],
    );
    final rooms7 = [
      room('r0', [
        [4, 6],
        [5, 6],
        [3, 6],
        [2, 6],
        [1, 6],
        [3, 5],
        [2, 5],
        [1, 5],
        [0, 5],
        [0, 6],
        [0, 4],
      ]),
      room('r1', [
        [1, 0],
        [0, 0],
        [2, 0],
        [2, 1],
        [3, 0],
        [3, 1],
        [1, 1],
        [4, 0],
        [0, 1],
      ]),
      room('r2', [
        [5, 4],
        [4, 4],
        [4, 5],
        [5, 5],
        [6, 4],
        [6, 3],
        [6, 5],
        [6, 6],
      ]),
      room('r3', [
        [4, 2],
        [5, 2],
        [4, 1],
        [3, 2],
        [5, 1],
        [5, 3],
        [6, 2],
        [5, 0],
        [6, 1],
        [6, 0],
      ]),
      room('r4', [
        [2, 3],
        [1, 3],
        [2, 2],
        [3, 3],
        [4, 3],
        [1, 4],
        [3, 4],
        [1, 2],
        [0, 2],
        [2, 4],
        [0, 3],
      ]),
    ];
    final objects7 = [
      for (final (i, o) in [
        (ObjectKind.chair, 1, 1, true),
        (ObjectKind.chair, 6, 0, true),
        (ObjectKind.chair, 2, 1, true),
        (ObjectKind.sofa, 5, 1, true),
        (ObjectKind.sofa, 0, 0, true),
        (ObjectKind.plant, 5, 6, false),
        (ObjectKind.plant, 6, 5, false),
        (ObjectKind.plant, 4, 6, false),
        (ObjectKind.portrait, 6, 6, false),
        (ObjectKind.portrait, 1, 4, false),
        (ObjectKind.portrait, 0, 1, false),
        (ObjectKind.clock, 3, 6, false),
        (ObjectKind.clock, 3, 4, false),
      ].indexed)
        ObjectDef(id: 'o$i', kind: o.$1, pos: at(o.$2, o.$3), occupiable: o.$4),
    ];
    final base = <Clue>[
      InLine(suspectId: 's4', index: 4, isCol: false, negated: false),
      InLine(suspectId: 's6', index: 6, isCol: false, negated: false),
      InLine(suspectId: 's5', index: 5, isCol: false, negated: false),
      InLine(suspectId: 's0', index: 5, isCol: true, negated: false),
      InLine(suspectId: 's2', index: 4, isCol: true, negated: false),
      InLine(suspectId: 's1', index: 2, isCol: true, negated: false),
      InLine(suspectId: 's0', index: 0, isCol: false, negated: false),
      InLine(suspectId: 's3', index: 0, isCol: true, negated: false),
      InRoom(suspectId: 's6', roomId: 'r0', negated: false),
      SameRoomAs(suspectId: 's4', targetId: 's0', negated: true),
      InRoom(suspectId: 's1', roomId: 'r0', negated: true),
    ];
    final topped = BesideObject(
      suspectId: 's2',
      objectId: 'o11',
      negated: true,
    );

    Map<String, Pos>? solve(List<Clue> clues) {
      final trace = DeductionEngine(
        gridSize: 7,
        rooms: rooms7,
        clues: clues,
        suspectIds: [for (var i = 0; i < 7; i++) 's$i'],
        victimPos: at(1, 2),
        objects: objects7,
        tier: DeductionTier.probes,
      ).solve();
      return trace == null
          ? null
          : {for (final step in trace) step.guestId: step.cell};
    }

    test('solves with and without the topped-up negated besideObject', () {
      final expected = {
        's0': at(5, 0),
        's1': at(2, 1),
        's2': at(4, 2),
        's3': at(0, 3),
        's4': at(6, 4),
        's5': at(3, 5),
        's6': at(1, 6),
      };
      expect(solve(base), expected);
      expect(solve([...base, topped]), expected);
    });
  });

  group('deductionChainOrder (issue 133)', () {
    /// A minimal valid 3×3 case on the shared fixture rooms; the clues and
    /// the victim vary per test.
    MurderCase handCase({
      required List<Clue> clues,
      List<ObjectDef> objects = const [],
      Pos? victimPos,
    }) => MurderCase(
      seed: 1,
      difficulty: Difficulty.easy,
      rooms: rooms,
      objects: objects,
      suspects: const [
        Suspect(id: 's0', name: 'G0'),
        Suspect(id: 's1', name: 'G1'),
        Suspect(id: 's2', name: 'G2'),
      ],
      victimPos: victimPos ?? p(2, 2),
      murdererId: 's0',
      clues: clues,
      solution: {'s0': p(0, 0), 's1': p(1, 1), 's2': p(2, 0)},
    );

    List<DeductionStep> directTrace(MurderCase c) => DeductionEngine(
      gridSize: c.gridSize,
      rooms: c.rooms,
      clues: c.clues,
      suspectIds: [for (final s in c.suspects) s.id],
      victimPos: c.victimPos,
      objects: c.objects,
      tier: deductionTierFor(c.difficulty),
    ).solve()!;

    test('generated cases of every difficulty: full coverage, solve() '
        'order, solution cells, deterministic', () {
      for (final difficulty in Difficulty.values) {
        final c = generatedCase(difficulty, 1);
        final chain = deductionChainOrder(c);
        expect(chain, isNotNull);
        final ids = [for (final s in c.suspects) s.id];
        final trace = directTrace(c);
        expect(chain!.length, ids.length, reason: '$difficulty');
        expect(
          chain.toSet(),
          ids.toSet(),
          reason: '$difficulty covers every guest exactly once',
        );
        expect(chain, [
          for (final step in trace) step.guestId,
        ], reason: '$difficulty in solve() order');
        expect(
          [for (final id in chain) c.solution[id]!],
          [for (final step in trace) step.cell],
          reason: '$difficulty step cells equal the solution cells',
        );
        expect(
          deductionChainOrder(c),
          chain,
          reason: '$difficulty deterministic',
        );
      }
    });

    test('a case with an empty clue list has no chain (null)', () {
      expect(deductionChainOrder(handCase(clues: const [])), isNull);
    });

    test('a case the engine rejects returns null instead of throwing', () {
      // Negated SoleNearObject: the solve()-time ArgumentError (line 665).
      final negated = handCase(
        clues: [SoleNearObject(suspectId: 's0', objectId: 'o0', negated: true)],
        objects: [ObjectDef(id: 'o0', kind: ObjectKind.piano, pos: p(0, 0))],
      );
      expect(deductionChainOrder(negated), isNull);

      // A victim standing in no room: the construction-time ArgumentError
      // (line 183). Room r2 leaves (2,2) uncovered.
      final noRoom = MurderCase(
        seed: 1,
        difficulty: Difficulty.easy,
        rooms: [
          RoomDef(id: 'r0', name: 'R0', cells: [p(0, 0), p(0, 1), p(1, 0)]),
          RoomDef(id: 'r1', name: 'R1', cells: [p(0, 2), p(1, 1), p(1, 2)]),
          RoomDef(id: 'r2', name: 'R2', cells: [p(2, 0), p(2, 1)]),
        ],
        objects: const [],
        suspects: const [
          Suspect(id: 's0', name: 'G0'),
          Suspect(id: 's1', name: 'G1'),
          Suspect(id: 's2', name: 'G2'),
        ],
        victimPos: p(2, 2),
        murdererId: 's0',
        clues: const [],
        solution: {'s0': p(0, 0), 's1': p(1, 1), 's2': p(2, 0)},
      );
      expect(deductionChainOrder(noRoom), isNull);
    });
  });
}
