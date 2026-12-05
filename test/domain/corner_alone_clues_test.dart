import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/clue_evaluation.dart';
import 'package:murdoku/domain/deduction_engine.dart';
import 'package:murdoku/domain/models.dart';
import 'package:murdoku/domain/solver.dart';

/// Issue 129: InCorner and AloneInRoom agree across clue_evaluation, solver and
/// engine, and survive a JSON round trip.
void main() {
  Pos p(int row, int col) => (row: row, col: col);

  Map<String, Object?> fixtureJson() => MurderCase(
    seed: 1,
    difficulty: Difficulty.easy,
    rooms: [
      RoomDef(id: 'r0', name: 'A', cells: [p(0, 0), p(0, 1)]),
    ],
    objects: const [],
    suspects: const [Suspect(id: 's0', name: 'J', poolIndex: 0)],
    victimPos: p(1, 0),
    murdererId: 's0',
    clues: const [],
    solution: {'s0': p(0, 0)},
  ).toJson();

  // 4x4, two rooms: r0 = left three columns, r1 = the last. Victim
  // at (0, 3) in r1 (that room holds exactly one guest).
  final rooms = [
    RoomDef(
      id: 'r0',
      name: 'West',
      cells: [
        for (var r = 0; r < 4; r++)
          for (var c = 0; c < 3; c++) p(r, c),
      ],
    ),
    RoomDef(
      id: 'r1',
      name: 'East',
      cells: [for (var r = 0; r < 4; r++) p(r, 3)],
    ),
  ];
  const ids = ['s0', 's1', 's2', 's3'];
  final victim = p(0, 3);

  /// Every one-guest-per-row-and-column placement of the four guests with
  /// exactly one guest in the victim's room (the last column).
  List<Map<String, Pos>> placements() {
    final out = <Map<String, Pos>>[];
    void walk(int guest, Map<String, Pos> at) {
      if (guest == 4) {
        if (at.values.where((c) => c.col == 3).length == 1) out.add({...at});
        return;
      }
      for (var r = 0; r < 4; r++) {
        for (var c = 0; c < 4; c++) {
          final cell = p(r, c);
          final clash = at.values.any((o) => o.row == r || o.col == c);
          if (clash || cell == victim) continue;
          walk(guest + 1, {...at, ids[guest]: cell});
        }
      }
    }

    walk(0, {});
    return out;
  }

  int solverCount(List<Clue> clues) => countSolutions(
    gridSize: 4,
    rooms: rooms,
    clues: clues,
    suspectIds: ids,
    victimPos: victim,
    objects: const [],
    cap: 1000,
  );

  DeductionEngine engine(List<Clue> clues) => DeductionEngine(
    gridSize: 4,
    rooms: rooms,
    clues: clues,
    suspectIds: ids,
    victimPos: victim,
    objects: const [],
    tier: DeductionTier.probes,
  );

  Iterable<Clue> allClues() sync* {
    for (final id in ids) {
      for (final negated in [false, true]) {
        yield InCorner(suspectId: id, negated: negated);
        yield AloneInRoom(suspectId: id, negated: negated);
      }
    }
  }

  test('eval, solver and engine agree on every placement', () {
    final all = placements();
    expect(all, isNotEmpty);
    for (final clue in allClues()) {
      final holding = [
        for (final at in all)
          if (evaluateClue(
            clue,
            placement: at,
            victimPos: victim,
            rooms: rooms,
            objects: const [],
          ))
            at,
      ];
      expect(solverCount([clue]), holding.length, reason: '$clue');
      final filter = engine([clue]).filter();
      for (final at in holding) {
        for (final id in ids) {
          expect(filter[id], contains(at[id]), reason: '$clue keeps $id');
        }
      }
    }
  });

  test('engine narrows a corner card to the room corners', () {
    final clues = <Clue>[
      const InCorner(suspectId: 's0', negated: false),
      const AloneInRoom(suspectId: 's1', negated: false),
    ];
    final trace = engine(clues).filter();
    expect(trace['s0'], everyElement((Pos c) => isRoomCorner(rooms, c)));
  });

  test('both kinds round-trip through JSON; unknown types still throw', () {
    final json = {'type': 'inCorner', 'suspectId': 's0', 'negated': true};
    final back = MurderCase.fromJson({
      ...fixtureJson(),
      'clues': [
        json,
        {'type': 'aloneInRoom', 'suspectId': 's1', 'negated': false},
      ],
    });
    expect(back.clues, [
      const InCorner(suspectId: 's0', negated: true),
      const AloneInRoom(suspectId: 's1', negated: false),
    ]);
    expect(jsonDecode(jsonEncode(back.clues.map((c) => c.toJson()).toList())), [
      json,
      {'type': 'aloneInRoom', 'suspectId': 's1', 'negated': false},
    ]);
  });
}
