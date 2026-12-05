import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/core/item_sets.dart';
import 'package:murdoku/domain/models.dart';

import '../support/legacy_case_fixture.dart';

Pos p(int row, int col) => (row: row, col: col);

/// Hand-written 5x5 fixture covering every [Clue] subtype, positive and
/// negated. Structurally valid: one guest per row/col/room, victim cell
/// empty, murderer shares the victim's room.
MurderCase fixture({ItemSetSetting itemSet = ItemSetSetting.classic}) {
  Pos p(int row, int col) => (row: row, col: col);
  return MurderCase(
    itemSet: itemSet,
    seed: 42,
    difficulty: Difficulty.easy,
    rooms: [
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
    ],
    objects: [
      ObjectDef(id: 'o0', kind: ObjectKind.piano, pos: p(0, 1)),
      ObjectDef(id: 'o1', kind: ObjectKind.clock, pos: p(4, 4)),
    ],
    suspects: [
      Suspect(id: 's0', name: 'Ash'),
      Suspect(id: 's1', name: 'Blair'),
      Suspect(id: 's2', name: 'Casey'),
      Suspect(id: 's3', name: 'Drew'),
      Suspect(id: 's4', name: 'Ellis'),
    ],
    victimPos: p(2, 2),
    murdererId: 's2',
    clues: [
      InRoom(suspectId: 's0', roomId: 'r0', negated: false),
      InRoom(suspectId: 's1', roomId: 'r1', negated: true),
      SameRow(suspectId: 's2', targetId: 'V', negated: false),
      SameRow(suspectId: 's0', targetId: 's4', negated: true),
      SameCol(suspectId: 's1', targetId: 's3', negated: false),
      SameCol(suspectId: 's2', targetId: 'V', negated: true),
      DirectionClue(
        suspectId: 's3',
        targetId: 'V',
        direction: Direction.north,
        negated: false,
      ),
      DirectionClue(
        suspectId: 's4',
        targetId: 's0',
        direction: Direction.west,
        negated: true,
      ),
      Beside(suspectId: 's0', targetId: 's1', negated: false),
      Beside(suspectId: 's3', targetId: 's4', negated: true),
      BesideObject(suspectId: 's2', objectId: 'o0', negated: false),
      BesideObject(suspectId: 's4', objectId: 'o1', negated: true),
      OnObject(suspectId: 's0', objectId: 'o0', negated: false),
      NearObject(suspectId: 's1', objectId: 'o1', negated: false),
      SoleNearObject(suspectId: 's2', objectId: 'o0', negated: false),
      InCorner(suspectId: 's3', negated: false),
      InCorner(suspectId: 's4', negated: true),
      AloneInRoom(suspectId: 's0', negated: false),
      AloneInRoom(suspectId: 's1', negated: true),
    ],
    solution: {
      's0': p(0, 0),
      's1': p(1, 4),
      's2': p(2, 1),
      's3': p(3, 3),
      's4': p(4, 2),
    },
  );
}

void main() {
  test('difficulty extension values match the spec table', () {
    // Issue #93 sizing: easy 5x5, standard 7x7; hard moved to 9x9 in #98.
    expect(Difficulty.easy.gridSize, 5);
    expect(Difficulty.standard.gridSize, 7);
    expect(Difficulty.hard.gridSize, 9);
    // Issue 125 budget: round(g*g/3) + level*level.
    expect(Difficulty.easy.minClues, 6);
    expect(Difficulty.standard.minClues, 9);
    // Issue #98 knob row for the 9x9 board: 12-20 clues.
    expect(Difficulty.hard.minClues, 12);
    expect(Difficulty.easy.maxClues, 9);
    expect(Difficulty.standard.maxClues, 15);
    expect(Difficulty.hard.maxClues, 20);
    expect(Difficulty.easy.maxNegatedClues, 0);
    // Issue #118 retune pass: standard's negated cap 1 -> 3 (see models).
    expect(Difficulty.standard.maxNegatedClues, 3);
    expect(Difficulty.hard.maxNegatedClues, 5);
  });

  test('occupiable kinds are chairs and sofas only', () {
    expect(kindOccupiable(ObjectKind.chair), isTrue);
    expect(kindOccupiable(ObjectKind.sofa), isTrue);
    expect(kindOccupiable(ObjectKind.table), isFalse);
    expect(kindOccupiable(ObjectKind.piano), isFalse);
    expect(kindOccupiable(ObjectKind.flowers), isFalse);
  });

  test('furniture counts per difficulty', () {
    // Issue 125: objectCount = round(g*g/3) + level*level, seats ~1/3.
    expect(Difficulty.easy.objectCount, 8);
    expect(Difficulty.standard.objectCount, 17);
    expect(Difficulty.hard.objectCount, 31);
    expect(Difficulty.easy.occupiableCount, 3);
    expect(Difficulty.easy.blockingCount, 5);
    expect(Difficulty.standard.occupiableCount, 6);
    expect(Difficulty.standard.blockingCount, 11);
    expect(Difficulty.hard.occupiableCount, 10);
    expect(Difficulty.hard.blockingCount, 21);
  });

  test('canGroup: table, bookshelf, sofa, plant only', () {
    final grouped = ObjectKind.values.where((k) => k.canGroup).toSet();
    expect(grouped, {
      ObjectKind.table,
      ObjectKind.bookshelf,
      ObjectKind.sofa,
      ObjectKind.plant,
    });
  });

  test('legacy save shape: gridSize derives from rooms.length (issue #93)', () {
    // A pre-change 6x6 case stamped difficulty.standard must keep reporting
    // 6 once difficulty.gridSize moves to the interim 5/7/7 knob (and later
    // to #98's 9), so in-progress saves render on their stored grid.
    expect(legacyStandardCase.difficulty.gridSize, 7);
    expect(legacyStandardCase.rooms.length, 6);
    expect(legacyStandardCase.gridSize, 6);
  });

  test('ObjectDef occupiable flag round-trips', () {
    final o = ObjectDef(
      id: 'o0',
      kind: ObjectKind.chair,
      pos: p(0, 1),
      occupiable: true,
    );
    final restored = ObjectDef.fromJson(o.toJson());
    expect(restored, equals(o));
    expect(restored.occupiable, isTrue);
  });

  test('MurderCase json round-trip preserves every clue subtype', () {
    final c = fixture();
    final restored = MurderCase.fromJson(c.toJson());
    expect(restored, equals(c));
    expect(restored.toJson(), equals(c.toJson()));
  });

  test(
    'MurderCase carries its item set through a json round-trip (issue 137)',
    () {
      final c = fixture(itemSet: ItemSetSetting.cozy);
      expect(c.itemSet, ItemSetSetting.cozy);
      expect(c.toJson()['itemSet'], 'cozy');
      final restored = MurderCase.fromJson(c.toJson());
      expect(restored.itemSet, ItemSetSetting.cozy);
      expect(restored, equals(c));
    },
  );

  test('legacy json without itemSet loads as classic (issue 137)', () {
    final legacyJson = fixture().toJson()..remove('itemSet');
    expect(MurderCase.fromJson(legacyJson).itemSet, ItemSetSetting.classic);
  });

  test(
    'an unknown itemSet name degrades to classic, never throws (issue 137)',
    () {
      final garbageJson = fixture().toJson()..['itemSet'] = 'nope';
      expect(MurderCase.fromJson(garbageJson).itemSet, ItemSetSetting.classic);
    },
  );

  test('equality distinguishes two cases differing only in itemSet (137)', () {
    expect(fixture(itemSet: ItemSetSetting.cozy), isNot(equals(fixture())));
    expect(fixture(), equals(fixture()));
  });

  test(
    'object-cell clue kinds: typeName, json shape, equality (issue 111)',
    () {
      final on = OnObject(suspectId: 's0', objectId: 'o0', negated: false);
      expect(on.typeName, 'onObject');
      expect(on.toJson(), {
        'type': 'onObject',
        'suspectId': 's0',
        'negated': false,
        'objectId': 'o0',
      });
      final near = NearObject(suspectId: 's1', objectId: 'o1', negated: false);
      expect(near.typeName, 'nearObject');
      final sole = SoleNearObject(
        suspectId: 's2',
        objectId: 'o0',
        negated: false,
      );
      expect(sole.typeName, 'soleNearObject');
      expect(
        sole,
        SoleNearObject(suspectId: 's2', objectId: 'o0', negated: false),
      );
      expect(
        sole,
        isNot(
          equals(
            SoleNearObject(suspectId: 's2', objectId: 'o1', negated: false),
          ),
        ),
      );
      // Round-trip through the persisted type discriminants.
      final restored = MurderCase.fromJson(fixture().toJson());
      expect(restored.clues.whereType<OnObject>().first, on);
      expect(restored.clues.whereType<NearObject>().first, near);
      expect(restored.clues.whereType<SoleNearObject>().first, sole);
    },
  );

  test('value equality distinguishes different cases', () {
    final a = fixture();
    final b = fixture().copyWith(murdererId: 's3');
    expect(a, equals(fixture()));
    expect(a, isNot(equals(b)));
  });

  test('copyWith replaces only the given field', () {
    final c = fixture();
    final copy = c.copyWith(seed: 7);
    expect(copy.seed, 7);
    expect(copy.copyWith(seed: c.seed), equals(c));
  });

  test('MurderCase stores its grid size (issue #118)', () {
    final c = fixture();
    expect(c.rooms.length, 5);
    expect(c.gridSize, 5);
    // Legacy shape: rooms.length == gridSize keeps the old room rule.
    expect(c.legacyRoomRule, isTrue);
  });

  test('a new-shape case reports its stored grid size (issue #118)', () {
    final c = fixture();
    final fewerRooms = c.copyWith(gridSize: 7, rooms: c.rooms.sublist(0, 4));
    expect(fewerRooms.gridSize, 7);
    expect(fewerRooms.legacyRoomRule, isFalse);
    expect(fewerRooms.suspects.length, 5);
  });

  test(
    'toJson always writes gridSize; fromJson reads it back (issue #118)',
    () {
      final fewerRooms = fixture().copyWith(
        gridSize: 7,
        rooms: fixture().rooms.sublist(0, 4),
      );
      final restored = MurderCase.fromJson(fewerRooms.toJson());
      expect(fewerRooms.toJson()['gridSize'], 7);
      expect(restored.gridSize, 7);
    },
  );

  test('fromJson falls back to rooms.length (legacy saves, issue #118)', () {
    final legacyJson = fixture().toJson()..remove('gridSize');
    final restored = MurderCase.fromJson(legacyJson);
    expect(restored.gridSize, fixture().rooms.length);
    expect(restored.legacyRoomRule, isTrue);
  });

  test('room count caps per grid size (issue #118)', () {
    expect(roomCountRange(5), (4, 4));
    expect(roomCountRange(7), (4, 5));
    expect(roomCountRange(9), (4, 6));
    expect(() => roomCountRange(6), throwsA(isA<ArgumentError>()));
  });

  test('unknown clue type throws FormatException (issue 35)', () {
    final json = fixture().toJson();
    (json['clues'] as List<Object?>).add({
      'type': 'unknown',
      'suspectId': 's0',
      'negated': false,
    });
    expect(
      () => MurderCase.fromJson(json),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('unknown clue type'),
        ),
      ),
    );
  });

  test('BoardSnapshot equality compares every field (issue 35)', () {
    BoardSnapshot snap({
      Map<String, Pos>? placed,
      Set<Pos>? xMarks,
      Duration elapsed = const Duration(seconds: 10),
      int hintsUsed = 1,
      int wrongAccusations = 2,
      Set<String> eliminated = const {'s1'},
      Map<String, Set<Pos>>? notes,
    }) => BoardSnapshot(
      placed: placed ?? {'s0': p(0, 0)},
      xMarks: xMarks ?? {p(3, 3)},
      elapsed: elapsed,
      hintsUsed: hintsUsed,
      wrongAccusations: wrongAccusations,
      eliminatedSuspects: eliminated,
      notes: notes ?? const {},
    );

    final base = snap();
    expect(base, snap());
    expect(base.hashCode, snap().hashCode);
    expect(base, isNot(equals(Object())));

    // Placed map: same content, different order is equal; extra entry is not.
    expect(base, snap(placed: {'s0': p(0, 0)}));
    expect(base, isNot(snap(placed: {'s0': p(0, 0), 's1': p(1, 1)})));
    expect(base, isNot(snap(placed: {'s1': p(0, 0)})));

    // X marks set: same content equal; different content or size is not.
    expect(base, isNot(snap(xMarks: {p(4, 4)})));
    expect(base, isNot(snap(xMarks: {p(3, 3), p(4, 4)})));

    expect(base, isNot(snap(elapsed: const Duration(seconds: 11))));
    expect(base, isNot(snap(hintsUsed: 2)));
    expect(base, isNot(snap(wrongAccusations: 3)));
    expect(base, isNot(snap(eliminated: {'s2'})));
    expect(base, isNot(snap(eliminated: {})));

    // Notes map (issue 131): deep per-guest set equality — same content
    // equal regardless of set identity, different cells or guests are not.
    expect(base, snap(notes: const {}));
    final marked = snap(
      notes: {
        's2': {p(1, 1)},
      },
    );
    expect(
      marked,
      snap(
        notes: {
          's2': {p(1, 1)},
        },
      ),
    );
    expect(
      marked.hashCode,
      snap(
        notes: {
          's2': {p(1, 1)},
        },
      ).hashCode,
    );
    expect(base, isNot(marked));
    expect(
      marked,
      isNot(
        snap(
          notes: {
            's2': {p(1, 2)},
          },
        ),
      ),
    );
    expect(
      marked,
      isNot(
        snap(
          notes: {
            's2': {p(1, 1)},
            's3': {p(0, 0)},
          },
        ),
      ),
    );

    // Empty-set entries compare as absent (hand-crafted save JSON only —
    // the controller compacts emptied entries), so equal maps hash equal
    // under different guest ids (review, issue 131).
    final emptyA = snap(notes: {'s2': <Pos>{}});
    final emptyB = snap(notes: {'s3': <Pos>{}});
    expect(emptyA, emptyB);
    expect(emptyA.hashCode, emptyB.hashCode);
  });

  test('BoardSnapshot notes JSON round trip (issue 131)', () {
    final notes = <String, Set<Pos>>{
      's2': {p(1, 1), p(2, 3)},
      's4': {p(0, 2)},
    };
    final restored = BoardSnapshot(
      placed: {'s0': p(0, 0)},
      xMarks: {},
      elapsed: Duration.zero,
      hintsUsed: 0,
      wrongAccusations: 0,
      notes: notes,
    ).toJson();
    expect(restored['notes'], {
      's2': [
        [1, 1],
        [2, 3],
      ],
      's4': [
        [0, 2],
      ],
    });
    final back = BoardSnapshot.fromJson(restored);
    expect(back.notes, notes);
  });

  test(
    'a snapshot JSON without a notes key loads with no marks (issue 131)',
    () {
      final legacy = BoardSnapshot(
        placed: {'s0': p(0, 0)},
        xMarks: {p(3, 3)},
        elapsed: const Duration(seconds: 1),
        hintsUsed: 0,
        wrongAccusations: 0,
      ).toJson()..remove('notes');
      expect(BoardSnapshot.fromJson(legacy).notes, isEmpty);
    },
  );
}
