import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/clue_eval.dart';
import 'package:murdoku/domain/models.dart';

Pos p(int row, int col) => (row: row, col: col);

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
  ObjectDef(id: 'o0', kind: ObjectKind.piano, pos: p(0, 2)),
  // Issue 113: a second instance of the SAME kind in another room — the
  // type-anchored BesideObject pins below evaluate over BOTH.
  ObjectDef(id: 'o1', kind: ObjectKind.piano, pos: p(4, 4)),
];

final Pos victimPos = p(2, 2);

/// Rows/cols/rooms differ per suspect so targeted clue cases are expressible.
final Map<String, Pos> placement = {
  's0': p(0, 0), // r0, col 0
  's1': p(0, 4), // r1, col 4 (same row as s0)
  's2': p(2, 1), // r2, col 1 (same row as V)
  's3': p(3, 3), // r3
  's4': p(4, 2), // r4, col 2
};

bool eval(Clue clue, {Map<String, Pos>? at}) => evaluateClue(
  clue,
  placement: at ?? placement,
  victimPos: victimPos,
  rooms: rooms,
  objects: objects,
);

void main() {
  group('InRoom', () {
    test(
      'true when suspect is in that room, false otherwise; negation inverts',
      () {
        expect(
          eval(InRoom(suspectId: 's0', roomId: 'r0', negated: false)),
          isTrue,
        );
        expect(
          eval(InRoom(suspectId: 's0', roomId: 'r1', negated: false)),
          isFalse,
        );
        expect(
          eval(InRoom(suspectId: 's0', roomId: 'r0', negated: true)),
          isFalse,
        );
        expect(
          eval(InRoom(suspectId: 's0', roomId: 'r1', negated: true)),
          isTrue,
        );
      },
    );
    test('unknown room throws', () {
      expect(
        () => eval(InRoom(suspectId: 's0', roomId: 'r9', negated: false)),
        throwsArgumentError,
      );
    });
  });

  group('SameRow', () {
    test('true on equal rows against suspect target and victim target', () {
      expect(
        eval(SameRow(suspectId: 's0', targetId: 's1', negated: false)),
        isTrue,
      );
      expect(
        eval(SameRow(suspectId: 's2', targetId: 'V', negated: false)),
        isTrue,
      );
      expect(
        eval(SameRow(suspectId: 's0', targetId: 's2', negated: false)),
        isFalse,
      );
      expect(
        eval(SameRow(suspectId: 's2', targetId: 'V', negated: true)),
        isFalse,
      );
    });
  });

  group('SameCol', () {
    test('true on equal columns, false otherwise; negation inverts', () {
      // s4 (4,2) and victim (2,2) share column 2.
      expect(
        eval(SameCol(suspectId: 's4', targetId: 'V', negated: false)),
        isTrue,
      );
      expect(
        eval(SameCol(suspectId: 's0', targetId: 's2', negated: false)),
        isFalse,
      );
      expect(
        eval(SameCol(suspectId: 's4', targetId: 'V', negated: true)),
        isFalse,
      );
    });
  });

  group('DirectionClue', () {
    test('north is strict: strictly smaller row than target', () {
      expect(
        eval(
          DirectionClue(
            suspectId: 's0',
            targetId: 's2',
            direction: Direction.north,
            negated: false,
          ),
        ),
        isTrue,
      );
      // Same row is NOT strictly north.
      expect(
        eval(
          DirectionClue(
            suspectId: 's0',
            targetId: 's1',
            direction: Direction.north,
            negated: false,
          ),
        ),
        isFalse,
      );
      // South of the target is not north of it.
      expect(
        eval(
          DirectionClue(
            suspectId: 's3',
            targetId: 's2',
            direction: Direction.north,
            negated: false,
          ),
        ),
        isFalse,
      );
    });
    test('west is strict: strictly smaller column', () {
      expect(
        eval(
          DirectionClue(
            suspectId: 's0',
            targetId: 's2',
            direction: Direction.west,
            negated: false,
          ),
        ),
        isTrue,
      );
      expect(
        eval(
          DirectionClue(
            suspectId: 's4',
            targetId: 's0',
            direction: Direction.west,
            negated: true,
          ),
        ),
        isTrue,
      ); // 2 > 0, so NOT west -> negation true
    });
  });

  group('Beside', () {
    test('true only at Manhattan distance 1; diagonal is not beside', () {
      // (2,1) and victim (2,2): Manhattan 1.
      expect(
        eval(Beside(suspectId: 's2', targetId: 'V', negated: false)),
        isTrue,
      );
      // (3,3) and (4,2) are diagonal: Manhattan 2.
      expect(
        eval(Beside(suspectId: 's3', targetId: 's4', negated: false)),
        isFalse,
      );
      expect(
        eval(Beside(suspectId: 's3', targetId: 's4', negated: true)),
        isTrue,
      );
    });
    test('negated beside against the victim resolves to victimPos', () {
      expect(
        eval(Beside(suspectId: 's2', targetId: 'V', negated: true)),
        isFalse,
      );
    });
  });

  group('BesideObject', () {
    test('true when the guest is in the object room, even far from it', () {
      // s0 (0,0) and piano (0,2) share room r0.
      expect(
        eval(BesideObject(suspectId: 's0', objectId: 'o0', negated: false)),
        isTrue,
      );
      // (1,0) is also r0: same room, Manhattan 3 from the item — still true.
      expect(
        eval(
          BesideObject(suspectId: 's1', objectId: 'o0', negated: false),
          at: {...placement, 's1': p(1, 0)},
        ),
        isTrue,
      );
      // Sitting on the item's cell (occupiable item) is the same room too.
      expect(
        eval(
          BesideObject(suspectId: 's1', objectId: 'o0', negated: false),
          at: {...placement, 's1': p(0, 2)},
        ),
        isTrue,
      );
    });
    test('false in an adjacent cell of another room (behind the wall)', () {
      // (0,3) is r1: Manhattan 1 from piano (0,2) but through the wall.
      expect(
        eval(
          BesideObject(suspectId: 's1', objectId: 'o0', negated: false),
          at: {...placement, 's1': p(0, 3)},
        ),
        isFalse,
      );
      // (2,1) is r2: different room; negation inverts.
      expect(
        eval(BesideObject(suspectId: 's2', objectId: 'o0', negated: false)),
        isFalse,
      );
      expect(
        eval(BesideObject(suspectId: 's2', objectId: 'o0', negated: true)),
        isTrue,
      );
    });
    test('unknown object throws', () {
      expect(
        () =>
            eval(BesideObject(suspectId: 's0', objectId: 'o9', negated: false)),
        throwsArgumentError,
      );
    });
    test(
      'type reading (issue 113): true via a second instance of the kind',
      () {
        // Witness o0 stands in r0, but a second piano (o1) stands in the
        // guest's room r4 — the kind, not the id, decides.
        expect(
          eval(BesideObject(suspectId: 's4', objectId: 'o0', negated: false)),
          isTrue,
        );
        // Negation inverts: the guest's room DOES hold an instance.
        expect(
          eval(BesideObject(suspectId: 's4', objectId: 'o0', negated: true)),
          isFalse,
        );
      },
    );
  });

  test('unknown suspect or target ids throw', () {
    expect(
      () => eval(InRoom(suspectId: 's9', roomId: 'r0', negated: false)),
      throwsArgumentError,
    );
    expect(
      () => eval(SameRow(suspectId: 's0', targetId: 's9', negated: false)),
      throwsArgumentError,
    );
  });

  test('clue referencing itself throws', () {
    expect(
      () => eval(SameRow(suspectId: 's0', targetId: 's0', negated: false)),
      throwsArgumentError,
    );
    expect(
      () => eval(SameCol(suspectId: 's0', targetId: 's0', negated: false)),
      throwsArgumentError,
    );
    expect(
      () => eval(
        DirectionClue(
          suspectId: 's0',
          targetId: 's0',
          direction: Direction.north,
          negated: false,
        ),
      ),
      throwsArgumentError,
    );
    expect(
      () => eval(Beside(suspectId: 's1', targetId: 's1', negated: false)),
      throwsArgumentError,
    );
  });

  group('possibleRooms (card analyzer for issue 119)', () {
    test('single InRoom card restricts to that room only', () {
      final cards = [InRoom(suspectId: 's0', roomId: 'r0', negated: false)];
      final possible = possibleRooms(
        's0',
        cards,
        rooms,
        placement,
        victimPos,
        objects,
      );
      expect(possible, {'r0'});
    });

    test('single negated room card excludes that room only', () {
      final cards = [InRoom(suspectId: 's0', roomId: 'r1', negated: true)];
      final possible = possibleRooms(
        's0',
        cards,
        rooms,
        placement,
        victimPos,
        objects,
      );
      expect(possible, {'r0', 'r2', 'r3', 'r4'});
    });

    test('multiple negated room cards accumulate exclusions', () {
      final cards = [
        InRoom(suspectId: 's0', roomId: 'r1', negated: true),
        InRoom(suspectId: 's0', roomId: 'r2', negated: true),
      ];
      final possible = possibleRooms(
        's0',
        cards,
        rooms,
        placement,
        victimPos,
        objects,
      );
      expect(possible, {'r0', 'r3', 'r4'});
    });

    test('no cards returns all rooms', () {
      final cards = <Clue>[];
      final possible = possibleRooms(
        's0',
        cards,
        rooms,
        placement,
        victimPos,
        objects,
      );
      expect(possible, {'r0', 'r1', 'r2', 'r3', 'r4'});
    });

    test('conflicting constraints returns empty set', () {
      final cards = [
        InRoom(suspectId: 's0', roomId: 'r0', negated: false),
        InRoom(suspectId: 's0', roomId: 'r0', negated: true),
      ];
      final possible = possibleRooms(
        's0',
        cards,
        rooms,
        placement,
        victimPos,
        objects,
      );
      expect(possible, <String>{});
    });
  });

  group('clueReferencesVictimPosition (issue 119)', () {
    test('SameRow targeting victim is detected', () {
      expect(
        clueReferencesVictimPosition(
          SameRow(suspectId: 's0', targetId: 'V', negated: false),
          victimPos,
          rooms,
        ),
        isTrue,
      );
    });

    test('SameRow not targeting victim is not detected', () {
      expect(
        clueReferencesVictimPosition(
          SameRow(suspectId: 's0', targetId: 's1', negated: false),
          victimPos,
          rooms,
        ),
        isFalse,
      );
    });

    test('SameCol targeting victim is detected', () {
      expect(
        clueReferencesVictimPosition(
          SameCol(suspectId: 's0', targetId: 'V', negated: false),
          victimPos,
          rooms,
        ),
        isTrue,
      );
    });

    test('negated SameRow targeting victim is detected', () {
      expect(
        clueReferencesVictimPosition(
          SameRow(suspectId: 's0', targetId: 'V', negated: true),
          victimPos,
          rooms,
        ),
        isTrue,
      );
    });

    test('negated SameCol targeting victim is detected', () {
      expect(
        clueReferencesVictimPosition(
          SameCol(suspectId: 's0', targetId: 'V', negated: true),
          victimPos,
          rooms,
        ),
        isTrue,
      );
    });

    test('InRoom clues are not victim-position anchored', () {
      expect(
        clueReferencesVictimPosition(
          InRoom(suspectId: 's0', roomId: 'r0', negated: false),
          victimPos,
          rooms,
        ),
        isFalse,
      );
    });
  });

  group('isTautology (issue 119)', () {
    test('InRoom is not tautological if guest lacks InRoom', () {
      final pickedCards = <Clue>[];
      final testClue = InRoom(suspectId: 's0', roomId: 'r0', negated: false);
      expect(
        isTautology(
          testClue,
          pickedCards,
          placement,
          victimPos,
          rooms,
          objects,
        ),
        isFalse,
      );
    });

    test('InRoom is not tautological if guest lacks InRoom negated', () {
      final pickedCards = <Clue>[];
      final testClue = InRoom(suspectId: 's0', roomId: 'r0', negated: true);
      expect(
        isTautology(
          testClue,
          pickedCards,
          placement,
          victimPos,
          rooms,
          objects,
        ),
        isFalse,
      );
    });

    test('InRoom targeting different room adds info (not tautological)', () {
      final pickedCards = [
        InRoom(suspectId: 's0', roomId: 'r0', negated: false),
      ];
      final testClue = InRoom(suspectId: 's0', roomId: 'r1', negated: false);
      expect(
        isTautology(
          testClue,
          pickedCards,
          placement,
          victimPos,
          rooms,
          objects,
        ),
        isFalse,
      );
    });
  });

  group('object-cell kinds (issue 111, type-anchored per issue 113)', () {
    // 3x3 fixture matching the deducer test's; TWO chairs of one kind in
    // different rooms: o0 at (0,1) r0, o1 at (1,2) r1. The card's objectId
    // is only the witness whose KIND the predicate reads.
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
      ObjectDef(
        id: 'o1',
        kind: ObjectKind.chair,
        pos: p(1, 2),
        occupiable: true,
      ),
    ];
    final objectsSingle = [objects3.first];
    bool eval3(
      Clue clue,
      Map<String, Pos> at, {
      List<ObjectDef> items = const [],
    }) => evaluateClue(
      clue,
      placement: at,
      victimPos: p(2, 2),
      rooms: rooms3,
      objects: items.isEmpty ? objects3 : items,
    );

    test('OnObject holds on any seat instance of the kind', () {
      // On the witness cell...
      expect(
        eval3(OnObject(suspectId: 's0', objectId: 'o0', negated: false), {
          's0': p(0, 1),
          's1': p(2, 0),
          's2': p(2, 1),
        }),
        isTrue,
      );
      // ...and on the SECOND instance's cell — same kind, other room.
      expect(
        eval3(OnObject(suspectId: 's0', objectId: 'o0', negated: false), {
          's0': p(1, 2),
          's1': p(2, 0),
          's2': p(2, 1),
        }),
        isTrue,
      );
      expect(
        eval3(OnObject(suspectId: 's0', objectId: 'o0', negated: false), {
          's0': p(0, 0),
          's1': p(1, 2),
          's2': p(2, 1),
        }),
        isFalse,
      );
      expect(
        eval3(OnObject(suspectId: 's0', objectId: 'o0', negated: true), {
          's0': p(1, 2),
          's1': p(2, 0),
          's2': p(2, 1),
        }),
        isFalse,
      );
    });

    test('NearObject: false at distance 0, true at same-room distance 1, '
        'false behind a wall, false at distance 2', () {
      bool near(Pos at) => eval3(
        NearObject(suspectId: 's0', objectId: 'o0', negated: false),
        {'s0': at, 's1': p(2, 0), 's2': p(2, 1)},
        items: objectsSingle,
      );
      // Distance 0 — the item's own cell is ON it, never near (issue 113).
      expect(near(p(0, 1)), isFalse);
      // Distance 1 in the same room: near.
      expect(near(p(0, 0)), isTrue);
      // Distance 1 behind the room wall ((0,2) and (1,1) are r1, o0 is r0).
      expect(near(p(0, 2)), isFalse);
      expect(near(p(1, 1)), isFalse);
      // Distance 2.
      expect(near(p(1, 0)), isFalse);
      // Negation inverts.
      expect(
        eval3(NearObject(suspectId: 's0', objectId: 'o0', negated: true), {
          's0': p(0, 0),
          's1': p(2, 0),
          's2': p(2, 1),
        }, items: objectsSingle),
        isFalse,
      );
      expect(
        eval3(NearObject(suspectId: 's0', objectId: 'o0', negated: true), {
          's0': p(1, 0),
          's1': p(2, 0),
          's2': p(2, 1),
        }, items: objectsSingle),
        isTrue,
      );
    });

    test('NearObject holds via a SECOND instance of the kind', () {
      // Witness o0 (r0) is neither adjacent-same-room; the guest sits next
      // to o1 (r1) instead — the type reading makes the card true.
      expect(
        eval3(NearObject(suspectId: 's0', objectId: 'o0', negated: false), {
          's0': p(1, 1), // r1, Manhattan 1 from o1 (1,2), same room.
          's1': p(2, 0),
          's2': p(2, 1),
        }),
        isTrue,
      );
      expect(
        eval3(NearObject(suspectId: 's0', objectId: 'o0', negated: false), {
          's0': p(0, 2), // r1, Manhattan 1 from o1, same room.
          's1': p(2, 0),
          's2': p(2, 1),
        }),
        isTrue,
      );
    });

    test('SoleNearObject fails when another guest is near or on any '
        'instance of the kind, map-wide', () {
      Clue sole() =>
          SoleNearObject(suspectId: 's0', objectId: 'o0', negated: false);
      // Holds: s0 near o0 (same-room adjacent), every other guest neither
      // near nor on any chair. s1 at (2,2) is Manhattan-1 from o1 (1,2) but
      // behind the wall (r2 vs r1) — that is NOT near.
      expect(
        eval3(sole(), {'s0': p(0, 0), 's1': p(2, 2), 's2': p(2, 1)}),
        isTrue,
      );
      // Another guest same-room adjacent to an instance: fails.
      expect(
        eval3(sole(), {'s0': p(0, 0), 's1': p(1, 1), 's2': p(2, 0)}),
        isFalse,
      );
      // Another guest SITTING on an instance (distance 0 counts against
      // the others even though it is not near for the card's guest): fails.
      expect(
        eval3(sole(), {'s0': p(0, 0), 's1': p(1, 2), 's2': p(2, 0)}),
        isFalse,
      );
      // Another guest near a DIFFERENT instance of the kind in another
      // room (map-wide rule): fails.
      expect(
        eval3(sole(), {'s0': p(0, 0), 's1': p(0, 2), 's2': p(2, 0)}),
        isFalse,
      );
      // The card's own guest on the seat (distance 0 is not near): fails.
      expect(
        eval3(sole(), {'s0': p(0, 1), 's1': p(2, 0), 's2': p(2, 1)}),
        isFalse,
      );
    });
  });
}
