import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/deduction_engine.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/models.dart';

/// Issue 121 / ADR 0016: the murderer-ambiguity gate on hand-built 3x3
/// cases. Rooms r0 = {(0,0),(0,1),(1,0)}, r1 = {(0,2),(1,1),(1,2)},
/// r2 = {(2,0),(2,1),(2,2)}; victim at (2,2), so r2 is the victim's room.
void main() {
  Pos p(int row, int col) => (row: row, col: col);

  final rooms = [
    RoomDef(id: 'r0', name: 'R0', cells: [p(0, 0), p(0, 1), p(1, 0)]),
    RoomDef(id: 'r1', name: 'R1', cells: [p(0, 2), p(1, 1), p(1, 2)]),
    RoomDef(id: 'r2', name: 'R2', cells: [p(2, 0), p(2, 1), p(2, 2)]),
  ];
  const ids = ['s0', 's1', 's2'];

  InRoom inRoom(String s, String r, {bool neg = false}) =>
      InRoom(suspectId: s, roomId: r, negated: neg);

  bool gate(Difficulty d, List<Clue> clues, {String murderer = 's0'}) =>
      murdererAmbiguityOk(
        difficulty: d,
        gridSize: 3,
        rooms: rooms,
        clues: clues,
        suspectIds: ids,
        victimPos: p(2, 2),
        objects: const [],
        murdererId: murderer,
      );

  // A and B may be in r1 or r2 (not r0); C is in r0.
  final abc = <Clue>[
    inRoom('s0', 'r0', neg: true),
    inRoom('s1', 'r0', neg: true),
    inRoom('s2', 'r0'),
  ];
  // Only s0 can reach the victim's room r2.
  final oneFits = <Clue>[
    inRoom('s0', 'r2'),
    inRoom('s1', 'r2', neg: true),
    inRoom('s2', 'r2', neg: true),
  ];

  test('singlesPass exposes post-singles candidates', () {
    final pass = DeductionEngine(
      gridSize: 3,
      rooms: rooms,
      clues: oneFits,
      suspectIds: ids,
      victimPos: p(2, 2),
      objects: const [],
      tier: DeductionTier.singles,
    ).singlesPass();
    expect(pass, isNotNull);
    final inVictimRoom = pass!.candidates.entries
        .where((e) => e.value.any((c) => c.row == 2))
        .map((e) => e.key);
    expect(inVictimRoom, ['s0']);
  });

  test('a contradictory set yields no pass and the gate rejects it', () {
    final bad = <Clue>[inRoom('s0', 'r0'), inRoom('s0', 'r0', neg: true)];
    expect(gate(Difficulty.standard, bad), isFalse);
  });

  test('thresholds: easy ungated, standard and hard 3 (ADR 0021)', () {
    expect(minVictimRoomReach(Difficulty.standard), 3);
    expect(minVictimRoomReach(Difficulty.hard), 3);
  });

  test('easy is never gated', () {
    expect(gate(Difficulty.easy, oneFits), isTrue);
  });

  test('standard and hard reject a single reacher', () {
    expect(gate(Difficulty.standard, oneFits), isFalse);
    expect(gate(Difficulty.hard, oneFits), isFalse);
  });

  test('the 3x3 A/B/C shape (two reachers) is below the threshold', () {
    expect(gate(Difficulty.standard, abc), isFalse);
    expect(gate(Difficulty.hard, abc), isFalse);
  });

  test('all three reach the room: both levels accept', () {
    expect(gate(Difficulty.standard, const <Clue>[]), isTrue);
    expect(gate(Difficulty.hard, const <Clue>[]), isTrue);
  });

  // 5x5, one room per row, five guests, victim at (4,4) in room r4.
  // `k` guests carry a "not in r4" card, so 5 - k can reach the room.
  group('thresholds on a 5x5 fixture', () {
    final rows = [
      for (var r = 0; r < 5; r++)
        RoomDef(
          id: 'r$r',
          name: 'R$r',
          cells: [for (var c = 0; c < 5; c++) p(r, c)],
        ),
    ];
    final five = [for (var i = 0; i < 5; i++) 's$i'];

    bool gate5(Difficulty d, int excluded) => murdererAmbiguityOk(
      difficulty: d,
      gridSize: 5,
      rooms: rows,
      clues: [
        for (var i = 0; i < excluded; i++) inRoom('s${4 - i}', 'r4', neg: true),
      ],
      suspectIds: five,
      victimPos: p(4, 4),
      objects: const [],
      murdererId: 's0',
    );

    test('reach 3 passes standard and hard', () {
      expect(gate5(Difficulty.standard, 2), isTrue);
      expect(gate5(Difficulty.hard, 2), isTrue);
    });

    test('reach 2 fails standard and hard, easy stays open', () {
      expect(gate5(Difficulty.standard, 3), isFalse);
      expect(gate5(Difficulty.hard, 3), isFalse);
      expect(gate5(Difficulty.easy, 3), isTrue);
    });
  });

  group('positional cap (at most one InLine/SameRow/SameCol)', () {
    final line = InLine(
      suspectId: 's0',
      index: 0,
      isCol: false,
      negated: false,
    );
    final sameRow = SameRow(suspectId: 's0', targetId: 's1', negated: false);
    final sameCol = SameCol(suspectId: 's1', targetId: 's2', negated: true);

    test('counts the three kinds', () {
      expect(positionalClueCount(const <Clue>[]), 0);
      expect(positionalClueCount([line, inRoom('s0', 'r0')]), 1);
      expect(positionalClueCount([line, sameRow, sameCol]), 3);
    });

    test('over the cap above one', () {
      expect(overPositionalCap([line]), isFalse);
      expect(overPositionalCap([line, sameRow]), isTrue);
    });
  });

  test('generated standard and hard cases pass their gate; easy generates', () {
    for (final d in Difficulty.values) {
      for (var seed = 1; seed <= 20; seed++) {
        final c = generateCase(difficulty: d, seed: seed);
        expect(
          murdererAmbiguityOk(
            difficulty: d,
            gridSize: c.gridSize,
            rooms: c.rooms,
            clues: c.clues,
            suspectIds: [for (final s in c.suspects) s.id],
            victimPos: c.victimPos,
            objects: c.objects,
            murdererId: c.murdererId,
          ),
          isTrue,
          reason: '${d.name} seed $seed',
        );
        expect(overPositionalCap(c.clues), isFalse, reason: '${d.name} $seed');
      }
    }
  });
}
