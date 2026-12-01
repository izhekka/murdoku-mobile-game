import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/deducer.dart';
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
    final pass = Deducer(
      gridSize: 3,
      rooms: rooms,
      clues: oneFits,
      suspectIds: ids,
      victimPos: p(2, 2),
      objects: const [],
      tier: DeduceTier.singles,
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

  test('easy is never gated', () {
    expect(gate(Difficulty.easy, oneFits), isTrue);
  });

  test('standard accepts the A/B/C shape (two guests reach the room)', () {
    expect(gate(Difficulty.standard, abc), isTrue);
  });

  test('standard rejects when only one guest fits the victim room', () {
    expect(gate(Difficulty.standard, oneFits), isFalse);
  });

  test('hard rejects when singles already place the murderer', () {
    expect(gate(Difficulty.hard, oneFits), isFalse);
  });

  test('hard accepts the A/B/C shape when the murderer is unplaced', () {
    expect(gate(Difficulty.hard, abc), isTrue);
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
      }
    }
  });
}
