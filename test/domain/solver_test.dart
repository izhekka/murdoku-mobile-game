import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/clue_evaluation.dart';
import 'package:murdoku/domain/models.dart';
import 'package:murdoku/domain/solver.dart';

Pos p(int row, int col) => (row: row, col: col);

final Map<String, Pos> solution = {
  's0': p(0, 4),
  's1': p(1, 0),
  's2': p(2, 1),
  's3': p(3, 3),
  's4': p(4, 2),
};

final List<RoomDef> rooms = [
  RoomDef(
    id: 'r0',
    name: 'Hall',
    cells: [p(0, 0), p(0, 1), p(0, 2), p(1, 0), p(1, 1)],
  ),
  RoomDef(
    id: 'r1',
    name: 'Library',
    cells: [p(0, 3), p(0, 4), p(1, 2), p(1, 3), p(1, 4)],
  ),
  RoomDef(
    id: 'r2',
    name: 'Kitchen',
    cells: [p(2, 0), p(2, 1), p(2, 2), p(3, 0), p(3, 1)],
  ),
  RoomDef(
    id: 'r3',
    name: 'Cellar',
    cells: [p(2, 3), p(2, 4), p(3, 2), p(3, 3), p(3, 4)],
  ),
  RoomDef(
    id: 'r4',
    name: 'Study',
    cells: [p(4, 0), p(4, 1), p(4, 2), p(4, 3), p(4, 4)],
  ),
];

final List<ObjectDef> objects = [
  ObjectDef(id: 'o0', kind: ObjectKind.piano, pos: p(0, 1)),
  ObjectDef(id: 'o1', kind: ObjectKind.clock, pos: p(4, 4)),
];

final Pos victim = p(2, 2);

/// Six-clue set proven unique (exactly 1 valid placement) by exhaustive
/// enumeration over this fixture.
final List<Clue> uniqueClues = [
  Beside(suspectId: 's2', targetId: 'V', negated: false),
  InRoom(suspectId: 's3', roomId: 'r3', negated: false),
  SameCol(suspectId: 's4', targetId: 'V', negated: false),
  DirectionClue(
    suspectId: 's3',
    targetId: 's0',
    direction: Direction.west,
    negated: false,
  ),
  InRoom(suspectId: 's4', roomId: 'r4', negated: false),
  DirectionClue(
    suspectId: 's1',
    targetId: 's0',
    direction: Direction.south,
    negated: false,
  ),
];

const List<String> suspectIds = ['s0', 's1', 's2', 's3', 's4'];

Map<String, Pos> run() => firstSolution(
  gridSize: 5,
  rooms: rooms,
  clues: uniqueClues,
  suspectIds: suspectIds,
  victimPos: victim,
  objects: objects,
)!;

int count({List<Clue>? clues, int cap = 2}) => countSolutions(
  gridSize: 5,
  rooms: rooms,
  clues: clues ?? uniqueClues,
  suspectIds: suspectIds,
  victimPos: victim,
  objects: objects,
  cap: cap,
);

void main() {
  test('unique clue set yields exactly one solution equal to the fixture', () {
    expect(count(), 1);
    expect(run(), equals(solution));
  });

  test('a two-clue subset has more than one solution (capped at 2)', () {
    expect(count(clues: uniqueClues.sublist(0, 2)), 2);
  });

  test('no clues on 5x5 saturates the cap', () {
    expect(count(clues: []), 2);
  });

  test('cap is respected', () {
    expect(count(cap: 1), 1);
  });

  test('firstSolution returns null when not unique', () {
    expect(
      firstSolution(
        gridSize: 5,
        rooms: rooms,
        clues: uniqueClues.sublist(0, 2),
        suspectIds: suspectIds,
        victimPos: victim,
        objects: objects,
      ),
      isNull,
    );
  });

  test('a SoleNearObject card makes an otherwise-two-solution case unique (issue 111)', () {
    // Pins the all-suspects check mask: the card constrains guests it does
    // not name, so the solver may only evaluate it at a complete placement.
    final rooms3 = [
      RoomDef(id: 'r0', name: 'R0', cells: [p(0, 0), p(0, 1), p(1, 0)]),
      RoomDef(id: 'r1', name: 'R1', cells: [p(0, 2), p(1, 1), p(1, 2)]),
      RoomDef(id: 'r2', name: 'R2', cells: [p(2, 0), p(2, 1), p(2, 2)]),
    ];
    final objects3 = [
      ObjectDef(
        id: 'o0',
        kind: ObjectKind.chair,
        pos: p(0, 1),
        occupiable: true,
      ),
    ];
    const ids3 = ['s0', 's1', 's2'];
    final victim3 = p(2, 2);
    final base = [
      InRoom(suspectId: 's0', roomId: 'r0', negated: false),
      InRoom(suspectId: 's1', roomId: 'r1', negated: false),
      InRoom(suspectId: 's2', roomId: 'r2', negated: false),
      Beside(suspectId: 's2', targetId: 'V', negated: false),
    ];
    int count3(List<Clue> clues) => countSolutions(
      gridSize: 3,
      rooms: rooms3,
      clues: clues,
      suspectIds: ids3,
      victimPos: victim3,
      objects: objects3,
    );
    expect(count3(base), 2);
    final pinned = [
      ...base,
      SoleNearObject(suspectId: 's0', objectId: 'o0', negated: false),
    ];
    expect(count3(pinned), 1);
    expect(
      firstSolution(
        gridSize: 3,
        rooms: rooms3,
        clues: pinned,
        suspectIds: ids3,
        victimPos: victim3,
        objects: objects3,
      ),
      {'s0': p(0, 0), 's1': p(1, 2), 's2': p(2, 1)},
    );
  });

  test('a type-level SoleNearObject over two same-kind instances in different '
      'rooms makes an otherwise-two-solution case unique (issue 113)', () {
    // Chairs o0 (0,0) r0 and o1 (1,1) r1. The base's two solutions:
    //   {s0:(0,0), s1:(1,2), s2:(2,1)} — the card guest sits ON o0
    //   {s0:(1,0), s1:(0,2), s2:(2,1)}
    // Under the pre-113 instance reading both survive the card (distance 0
    // counted as near); under the type reading the on-item solution dies —
    // uniqueness exists only because of the type-level card.
    final rooms3 = [
      RoomDef(id: 'r0', name: 'R0', cells: [p(0, 0), p(0, 1), p(1, 0)]),
      RoomDef(id: 'r1', name: 'R1', cells: [p(0, 2), p(1, 1), p(1, 2)]),
      RoomDef(id: 'r2', name: 'R2', cells: [p(2, 0), p(2, 1), p(2, 2)]),
    ];
    final objects3 = [
      ObjectDef(
        id: 'o0',
        kind: ObjectKind.chair,
        pos: p(0, 0),
        occupiable: true,
      ),
      ObjectDef(
        id: 'o1',
        kind: ObjectKind.chair,
        pos: p(1, 1),
        occupiable: true,
      ),
    ];
    const ids3 = ['s0', 's1', 's2'];
    final victim3 = p(2, 2);
    final base = [
      InRoom(suspectId: 's0', roomId: 'r0', negated: false),
      InRoom(suspectId: 's1', roomId: 'r1', negated: false),
      InRoom(suspectId: 's2', roomId: 'r2', negated: false),
      Beside(suspectId: 's2', targetId: 'V', negated: false),
    ];
    int count3(List<Clue> clues) => countSolutions(
      gridSize: 3,
      rooms: rooms3,
      clues: clues,
      suspectIds: ids3,
      victimPos: victim3,
      objects: objects3,
    );
    expect(count3(base), 2);
    final pinned = [
      ...base,
      SoleNearObject(suspectId: 's0', objectId: 'o0', negated: false),
    ];
    expect(count3(pinned), 1);
    expect(
      firstSolution(
        gridSize: 3,
        rooms: rooms3,
        clues: pinned,
        suspectIds: ids3,
        victimPos: victim3,
        objects: objects3,
      ),
      {'s0': p(1, 0), 's1': p(0, 2), 's2': p(2, 1)},
    );
  });

  // -- issue #118: the room rule derives from the case shape ------------

  test(
    'new shape: rooms are free — an empty room and free re-use are legal',
    () {
      // 3×3 with FOUR rooms (rooms.length < gridSize → NEW). Solution:
      // r0 empty, r1 {s1}, r2 {s0}, r3 the victim's room {s2, victim}.
      final newRooms = [
        RoomDef(id: 'r0', name: 'R0', cells: [p(0, 0), p(0, 1)]),
        RoomDef(id: 'r1', name: 'R1', cells: [p(0, 2), p(1, 2)]),
        RoomDef(id: 'r2', name: 'R2', cells: [p(1, 0), p(1, 1)]),
        RoomDef(id: 'r3', name: 'R3', cells: [p(2, 0), p(2, 1), p(2, 2)]),
      ];
      final ids = ['s0', 's1', 's2'];
      final victim3 = p(2, 0);
      final clues = [
        InRoom(suspectId: 's0', roomId: 'r2', negated: false),
        InRoom(suspectId: 's1', roomId: 'r1', negated: false),
        SameRow(suspectId: 's2', targetId: 'V', negated: false),
      ];
      final answer = {'s0': p(1, 0), 's1': p(0, 2), 's2': p(2, 1)};
      expect(
        countSolutions(
          gridSize: 3,
          rooms: newRooms,
          clues: clues,
          suspectIds: ids,
          victimPos: victim3,
          objects: const [],
        ),
        1,
        reason: 'the unique NEW-rule solution shares no legality problem',
      );
      expect(
        firstSolution(
          gridSize: 3,
          rooms: newRooms,
          clues: clues,
          suspectIds: ids,
          victimPos: victim3,
          objects: const [],
        ),
        answer,
      );
    },
  );

  test(
    'new shape: two guests may share a room; the victim room stays alone',
    () {
      // 4×4 with THREE rooms. s1 and s2 share r2; the victim's room r1
      // holds only s3. The legacy one-per-room rule would reject this
      // outright. Pins: one chair + one sofa (each the kind's only
      // instance — object cards mean the KIND, issue 113), the murderer
      // pinned by the victim column and adjacency, the rest by the
      // remaining row/column slots.
      final sharedRooms = [
        RoomDef(
          id: 'r0',
          name: 'R0',
          cells: [p(0, 0), p(0, 1), p(0, 2), p(0, 3)],
        ),
        RoomDef(id: 'r1', name: 'R1', cells: [p(1, 3), p(2, 3), p(3, 3)]),
        RoomDef(
          id: 'r2',
          name: 'R2',
          cells: [
            p(1, 0),
            p(1, 1),
            p(1, 2),
            p(2, 0),
            p(2, 1),
            p(2, 2),
            p(3, 0),
            p(3, 1),
            p(3, 2),
          ],
        ),
      ];
      final pins = [
        ObjectDef(
          id: 'o0',
          kind: ObjectKind.chair,
          pos: p(3, 0),
          occupiable: true,
        ),
        ObjectDef(
          id: 'o1',
          kind: ObjectKind.sofa,
          pos: p(1, 1),
          occupiable: true,
        ),
      ];
      const ids1 = ['s0', 's1', 's2', 's3'];
      final victim4 = p(1, 3);
      final clues = [
        InRoom(suspectId: 's0', roomId: 'r0', negated: false),
        InRoom(suspectId: 's1', roomId: 'r2', negated: false),
        InRoom(suspectId: 's2', roomId: 'r2', negated: false),
        InRoom(suspectId: 's3', roomId: 'r1', negated: false),
        OnObject(suspectId: 's1', objectId: 'o1', negated: false),
        OnObject(suspectId: 's2', objectId: 'o0', negated: false),
        SameCol(suspectId: 's3', targetId: 'V', negated: false),
        Beside(suspectId: 's3', targetId: 'V', negated: false),
      ];
      final answer = {
        's0': p(0, 2),
        's1': p(1, 1),
        's2': p(3, 0),
        's3': p(2, 3),
      };
      expect(
        countSolutions(
          gridSize: 4,
          rooms: sharedRooms,
          clues: clues,
          suspectIds: ids1,
          victimPos: victim4,
          objects: pins,
        ),
        1,
      );
      expect(
        firstSolution(
          gridSize: 4,
          rooms: sharedRooms,
          clues: clues,
          suspectIds: ids1,
          victimPos: victim4,
          objects: pins,
        ),
        answer,
      );
    },
  );

  test('brute-force cross-check: the shape-derived room rule matches a '
      'reference enumerator over many layouts and clue sets', () {
    // The reference counts placements by the same rule the solver derives:
    // rows + columns + victim-cell exclusion + the shape's room rule, with
    // clue truth read through evaluateClue (the clue_evaluation mirror).
    int refCount(
      int g,
      List<RoomDef> rs,
      List<Clue> cs,
      List<String> ids,
      Pos victim,
      List<ObjectDef> objs, {
      required bool legacy,
      required bool cover,
    }) {
      var count = 0;
      final victimRoom = roomOf(rs, victim)!;
      final usedRows = <int>{};
      final usedCols = <int>{};
      final usedRooms = <String>{};
      final placed = <String, Pos>{};

      String? targetOf(Clue clue) => switch (clue) {
        SameRow(:final targetId) => targetId,
        SameCol(:final targetId) => targetId,
        DirectionClue(:final targetId) => targetId,
        _ => null,
      };

      // A clue whose guests are not placed yet defers to the leaf check —
      // same masking as the solver's incremental evaluation.
      bool ready(Clue clue) {
        if (!placed.containsKey(clue.suspectId)) return false;
        final target = targetOf(clue);
        return target == null ||
            target == victimId ||
            placed.containsKey(target);
      }

      void rec(int i) {
        if (i == ids.length) {
          var victimRoomGuests = 0;
          for (final cell in placed.values) {
            if (roomOf(rs, cell) == victimRoom) {
              victimRoomGuests++;
            }
          }
          if (victimRoomGuests != 1) return;
          if (cover &&
              placed.values.map((c) => roomOf(rs, c)!).toSet().length !=
                  rs.length) {
            return;
          }
          for (final clue in cs) {
            if (!evaluateClue(
              clue,
              placement: placed,
              victimPos: victim,
              rooms: rs,
              objects: objs,
            )) {
              return;
            }
          }
          count++;
          return;
        }
        for (var row = 0; row < g; row++) {
          if (usedRows.contains(row)) continue;
          for (var col = 0; col < g; col++) {
            if (usedCols.contains(col)) continue;
            final cell = p(row, col);
            if (cell == victim) continue;
            final rid = roomOf(rs, cell)!;
            if (legacy && usedRooms.contains(rid)) continue;
            usedRows.add(row);
            usedCols.add(col);
            usedRooms.add(rid);
            placed[ids[i]] = cell;
            var ok = true;
            for (final clue in cs) {
              if (!ready(clue)) continue;
              if (!evaluateClue(
                clue,
                placement: placed,
                victimPos: victim,
                rooms: rs,
                objects: objs,
              )) {
                ok = false;
                break;
              }
            }
            if (ok) rec(i + 1);
            placed.remove(ids[i]);
            usedRows.remove(row);
            usedCols.remove(col);
            usedRooms.remove(rid);
          }
        }
      }

      rec(0);
      return count;
    }

    final layout = <(int, List<List<Pos>>, bool)>[
      (
        3,
        [
          [p(0, 0), p(0, 1)],
          [p(0, 2), p(1, 2)],
          [p(1, 0), p(1, 1)],
          [p(2, 0), p(2, 1), p(2, 2)],
        ],
        false,
      ),
      (
        3,
        [
          [p(0, 0), p(0, 1), p(0, 2)],
          [p(1, 0), p(1, 1), p(1, 2)],
          [p(2, 0), p(2, 1), p(2, 2)],
        ],
        true,
      ),
      (
        4,
        [
          [p(0, 0), p(0, 1), p(1, 0), p(1, 1), p(2, 0)],
          [p(0, 2), p(0, 3), p(1, 2), p(1, 3), p(2, 1)],
          [p(2, 2), p(2, 3), p(3, 0), p(3, 1), p(3, 2), p(3, 3)],
        ],
        false,
      ),
      (
        4,
        [
          [p(0, 0), p(0, 1), p(0, 2), p(0, 3)],
          [p(1, 0), p(1, 1), p(1, 2), p(1, 3)],
          [p(2, 0), p(2, 1), p(2, 2), p(2, 3)],
          [p(3, 0), p(3, 1), p(3, 2), p(3, 3)],
        ],
        true,
      ),
    ];

    final rng = Random(118);
    var checkedCombos = 0;
    for (final (g, cellLists, legacy) in layout) {
      final rs = [
        for (var i = 0; i < cellLists.length; i++)
          RoomDef(id: 'r$i', name: 'R$i', cells: cellLists[i]),
      ];
      final ids = List.generate(g, (i) => 's$i');
      // A clue-true full assignment the clue pool is drawn from; the
      // victim sits in the bottom row away from it (s(g-1) is at (g-1, g-1)).
      final solution = <String, Pos>{
        for (var i = 0; i < g; i++) ids[i]: p(i, i),
      };
      final victim = p(g - 1, rng.nextInt(g - 1));
      final pool = <Clue>[];
      for (final id in ids) {
        final sp = solution[id]!;
        final own = roomOf(rs, sp)!;
        for (final r in rs) {
          if (r.id != own) {
            pool.add(InRoom(suspectId: id, roomId: r.id, negated: true));
          }
        }
        for (final other in ids) {
          if (other == id) continue;
          final op = solution[other]!;
          final sameRow = sp.row == op.row;
          final sameCol = sp.col == op.col;
          if (sameRow) {
            pool.add(SameRow(suspectId: id, targetId: other, negated: false));
          }
          if (sameCol) {
            pool.add(SameCol(suspectId: id, targetId: other, negated: false));
          }
          pool.add(SameRow(suspectId: id, targetId: other, negated: !sameRow));
          pool.add(SameCol(suspectId: id, targetId: other, negated: !sameCol));
          if (sp.row < op.row) {
            pool.add(
              DirectionClue(
                suspectId: id,
                targetId: other,
                direction: Direction.north,
                negated: false,
              ),
            );
          }
          if (sp.col < op.col) {
            pool.add(
              DirectionClue(
                suspectId: id,
                targetId: other,
                direction: Direction.west,
                negated: false,
              ),
            );
          }
        }
      }
      for (var round = 0; round < 40; round++) {
        final take = rng.nextInt(5);
        final clues = [...pool]..shuffle(rng);
        final chosen = clues.take(take).toList();
        final cover = !legacy && rng.nextBool();
        final expected = refCount(
          g,
          rs,
          chosen,
          ids,
          victim,
          const [],
          legacy: legacy,
          cover: cover,
        );
        final actual = countSolutions(
          gridSize: g,
          rooms: rs,
          clues: chosen,
          suspectIds: ids,
          victimPos: victim,
          objects: const [],
          cap: 1000,
          coverAllRooms: cover,
        );
        expect(
          actual,
          min(expected, 1000),
          reason:
              'g $g legacy $legacy cover $cover clues ${clues.map((c) => c.toJson()).take(take).toList()}',
        );
        checkedCombos++;
      }
    }
    expect(checkedCombos, 160);
  });
}
