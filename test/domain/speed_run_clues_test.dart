import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/clue_evaluation.dart';
import 'package:murdoku/domain/deduction_engine.dart';
import 'package:murdoku/domain/models.dart';
import 'package:murdoku/domain/solver.dart';

/// Issue 119: SameRoomAs, Seated and InLine — evaluator truth tables,
/// engine masks, solver agreement and JSON round-trips on a 3x3 fixture.
/// Rooms: r0 = {(0,0),(0,1),(1,0)}, r1 = {(0,2),(1,1),(1,2)},
/// r2 = {(2,0),(2,1),(2,2)}; victim at (2,2); a chair at (1,1).
void main() {
  Pos p(int row, int col) => (row: row, col: col);
  final rooms = [
    RoomDef(id: 'r0', name: 'R0', cells: [p(0, 0), p(0, 1), p(1, 0)]),
    RoomDef(id: 'r1', name: 'R1', cells: [p(0, 2), p(1, 1), p(1, 2)]),
    RoomDef(id: 'r2', name: 'R2', cells: [p(2, 0), p(2, 1), p(2, 2)]),
  ];
  final chair = ObjectDef(
    id: 'o0',
    kind: ObjectKind.chair,
    pos: p(1, 1),
    occupiable: true,
  );
  final table = ObjectDef(id: 'o1', kind: ObjectKind.table, pos: p(0, 2));
  final objects = [chair, table];
  final placement = {'s0': p(0, 0), 's1': p(1, 0), 's2': p(1, 1)};

  bool eval(Clue c) => evaluateClue(
    c,
    placement: placement,
    victimPos: p(2, 2),
    rooms: rooms,
    objects: objects,
  );

  test('SameRoomAs truth table, both polarities', () {
    expect(
      eval(const SameRoomAs(suspectId: 's0', targetId: 's1', negated: false)),
      isTrue,
    );
    expect(
      eval(const SameRoomAs(suspectId: 's0', targetId: 's1', negated: true)),
      isFalse,
    );
    expect(
      eval(const SameRoomAs(suspectId: 's0', targetId: 's2', negated: false)),
      isFalse,
    );
    expect(
      eval(const SameRoomAs(suspectId: 's0', targetId: 's2', negated: true)),
      isTrue,
    );
  });

  test('Seated: on the chair only; negated flips', () {
    expect(eval(const Seated(suspectId: 's2', negated: false)), isTrue);
    expect(eval(const Seated(suspectId: 's0', negated: false)), isFalse);
    expect(eval(const Seated(suspectId: 's0', negated: true)), isTrue);
  });

  test('Seated ignores blocking furniture cells', () {
    final onTable = {'s0': p(0, 2)};
    expect(
      evaluateClue(
        const Seated(suspectId: 's0', negated: false),
        placement: onTable,
        victimPos: p(2, 2),
        rooms: rooms,
        objects: objects,
      ),
      isFalse,
    );
  });

  test('InLine: row and column index', () {
    expect(
      eval(
        const InLine(suspectId: 's1', index: 1, isCol: false, negated: false),
      ),
      isTrue,
    );
    expect(
      eval(
        const InLine(suspectId: 's1', index: 0, isCol: true, negated: false),
      ),
      isTrue,
    );
    expect(
      eval(
        const InLine(suspectId: 's1', index: 0, isCol: false, negated: false),
      ),
      isFalse,
    );
    expect(
      eval(const InLine(suspectId: 's1', index: 2, isCol: true, negated: true)),
      isTrue,
    );
  });

  test('JSON round-trip and equality', () {
    final clues = <Clue>[
      const SameRoomAs(suspectId: 's0', targetId: 's1', negated: true),
      const Seated(suspectId: 's2', negated: true),
      const InLine(suspectId: 's1', index: 2, isCol: true, negated: false),
    ];
    final c = MurderCase(
      seed: 1,
      difficulty: Difficulty.easy,
      rooms: rooms,
      objects: objects,
      suspects: const [
        Suspect(id: 's0', name: 'A'),
        Suspect(id: 's1', name: 'B'),
        Suspect(id: 's2', name: 'C'),
      ],
      victimPos: p(2, 2),
      murdererId: 's2',
      clues: clues,
      solution: placement,
    );
    final back = MurderCase.fromJson(c.toJson());
    expect(back.clues, clues);
    expect(back.clues.map((x) => x.hashCode), clues.map((x) => x.hashCode));
    expect(
      const InLine(suspectId: 's1', index: 2, isCol: true, negated: false) ==
          const InLine(suspectId: 's1', index: 2, isCol: false, negated: false),
      isFalse,
    );
  });

  Map<String, Set<Pos>> filter(List<Clue> clues) => DeductionEngine(
    gridSize: 3,
    rooms: rooms,
    clues: clues,
    suspectIds: const ['s0', 's1', 's2'],
    victimPos: p(2, 2),
    objects: objects,
    tier: DeductionTier.probes,
  ).filter();

  test(
    'engine: Seated negated drops the chair cell, InLine keeps the line',
    () {
      final f = filter([
        const Seated(suspectId: 's0', negated: true),
        const InLine(suspectId: 's1', index: 2, isCol: true, negated: false),
      ]);
      expect(f['s0']!.contains(p(1, 1)), isFalse);
      expect(f['s0']!.length, 6); // 9 cells - victim - table - chair
      expect(f['s1'], {p(1, 2)}); // (2,2) victim, (0,2) table
    },
  );

  test('engine: SameRoomAs is arc-consistent', () {
    // s1 confined to room r2 (row 2), so s0 must also be in r2.
    final f = filter([
      const InLine(suspectId: 's1', index: 2, isCol: false, negated: false),
      const SameRoomAs(suspectId: 's0', targetId: 's1', negated: false),
    ]);
    expect(f['s0'], {p(2, 0), p(2, 1)});
    // Negated: s1 confined to r2 means s0 loses r2.
    final n = filter([
      const InLine(suspectId: 's1', index: 2, isCol: false, negated: false),
      const SameRoomAs(suspectId: 's0', targetId: 's1', negated: true),
    ]);
    expect(n['s0']!.any((c) => c.row == 2), isFalse);
  });

  test('solver counts the same solutions as brute-force evaluation', () {
    final clues = <Clue>[
      const SameRoomAs(suspectId: 's0', targetId: 's1', negated: false),
      const Seated(suspectId: 's2', negated: true),
      const InLine(suspectId: 's1', index: 0, isCol: true, negated: false),
    ];
    final solverCount = countSolutions(
      gridSize: 3,
      rooms: rooms,
      clues: clues,
      suspectIds: const ['s0', 's1', 's2'],
      victimPos: p(2, 2),
      objects: objects,
      cap: 100,
    );
    var brute = 0;
    final cells = [
      for (var r = 0; r < 3; r++)
        for (var c = 0; c < 3; c++) p(r, c),
    ];
    final blocked = {p(2, 2), p(0, 2)};
    for (final a in cells) {
      for (final b in cells) {
        for (final c in cells) {
          final ps = [a, b, c];
          if (ps.any(blocked.contains)) continue;
          if ({a.row, b.row, c.row}.length != 3) continue;
          if ({a.col, b.col, c.col}.length != 3) continue;
          final pl = {'s0': a, 's1': b, 's2': c};
          final rid = [for (final x in ps) roomOf(rooms, x)];
          if (rid[0] == 'r2' && rid[1] == rid[0]) {
            // fine, victim room holds exactly one guest check below
          }
          final inVictimRoom = rid.where((r) => r == 'r2').length;
          if (inVictimRoom != 1) continue;
          final ok = clues.every(
            (cl) => evaluateClue(
              cl,
              placement: pl,
              victimPos: p(2, 2),
              rooms: rooms,
              objects: objects,
            ),
          );
          if (ok) brute++;
        }
      }
    }
    expect(solverCount, brute);
  });
}
