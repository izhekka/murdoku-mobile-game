import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/models.dart';

/// Issue #114 / ADR 0011 unit coverage for the two skip predicates the
/// fill (`_fillToMinClues`) and negated top-up (`_topUpNegated`) steps use
/// to drop candidates entailed by the guest's OWN cards:
///
/// - rule 1, room card wins: a guest holding a positive InRoom (his own
///   room) ships no negated InRoom and no BesideObject of either polarity;
///   near/on/sole, row, column and direction candidates stay.
/// - rule 2, sole wins over near: a (guest, kind) pair ships at most one
///   of NearObject / SoleNearObject — symmetric skip at add time.
void main() {
  const objects = [
    ObjectDef(id: 'o0', kind: ObjectKind.piano, pos: (row: 0, col: 1)),
    ObjectDef(id: 'o1', kind: ObjectKind.piano, pos: (row: 1, col: 1)),
    ObjectDef(id: 'o2', kind: ObjectKind.lamp, pos: (row: 2, col: 1)),
  ];

  InRoom roomCard(String suspectId) =>
      InRoom(suspectId: suspectId, roomId: 'r3', negated: false);

  test(
    'rule 1: a negated InRoom candidate is skipped beside the room card',
    () {
      final picked = [roomCard('s1')];
      expect(
        entailedByOwnRoomCard(
          InRoom(suspectId: 's1', roomId: 'r0', negated: true),
          picked,
        ),
        isTrue,
      );
    },
  );

  test('rule 1: a BesideObject candidate is skipped beside the room card '
      'in BOTH polarities', () {
    final picked = [roomCard('s1')];
    expect(
      entailedByOwnRoomCard(
        BesideObject(suspectId: 's1', objectId: 'o0', negated: false),
        picked,
      ),
      isTrue,
    );
    expect(
      entailedByOwnRoomCard(
        BesideObject(suspectId: 's1', objectId: 'o2', negated: true),
        picked,
      ),
      isTrue,
    );
  });

  test('rule 1: a positive InRoom candidate is not a rule-1 skip', () {
    final picked = [roomCard('s1')];
    expect(
      entailedByOwnRoomCard(
        InRoom(suspectId: 's1', roomId: 'r3', negated: false),
        picked,
      ),
      isFalse,
    );
  });

  test('rule 1 symmetric: the room card candidate is skipped beside a '
      'BesideObject the guest already holds', () {
    final picked = [
      const BesideObject(suspectId: 's1', objectId: 'o0', negated: false),
    ];
    expect(entailedByRoomLevelCard(roomCard('s1'), picked), isTrue);
    expect(
      entailedByOwnRoomCard(roomCard('s1'), picked),
      isFalse,
      reason: 'the symmetric side is the other predicate',
    );
  });

  test('rule 1 symmetric: the room card candidate is skipped beside a '
      'negated InRoom the guest already holds', () {
    final picked = [const InRoom(suspectId: 's1', roomId: 'r0', negated: true)];
    expect(entailedByRoomLevelCard(roomCard('s1'), picked), isTrue);
  });

  test('rule 1 symmetric: non-room-level picked cards keep the room card '
      'candidate', () {
    final picked = [
      NearObject(suspectId: 's1', objectId: 'o0', negated: false),
      SameRow(suspectId: 's1', targetId: victimId, negated: true),
      const BesideObject(suspectId: 's2', objectId: 'o0', negated: false),
    ];
    expect(entailedByRoomLevelCard(roomCard('s1'), picked), isFalse);
    expect(entailedByRoomLevelCard(roomCard('s1'), const []), isFalse);
  });

  test('rule 1 symmetric: a negated InRoom candidate is not a symmetric '
      'skip', () {
    final picked = [
      const BesideObject(suspectId: 's1', objectId: 'o0', negated: false),
    ];
    expect(
      entailedByRoomLevelCard(
        const InRoom(suspectId: 's1', roomId: 'r0', negated: true),
        picked,
      ),
      isFalse,
    );
  });

  test('rule 1 symmetric: a positive InRoom beside a picked positive InRoom '
      'is not a skip (unreachable in pools — one own-room candidate per '
      'guest — branch pinned)', () {
    expect(entailedByRoomLevelCard(roomCard('s1'), [roomCard('s1')]), isFalse);
  });

  test('rule 1: near, on, sole, row and direction candidates stay', () {
    final picked = [roomCard('s1')];
    expect(
      entailedByOwnRoomCard(
        NearObject(suspectId: 's1', objectId: 'o0', negated: false),
        picked,
      ),
      isFalse,
    );
    expect(
      entailedByOwnRoomCard(
        OnObject(suspectId: 's1', objectId: 'o1', negated: false),
        picked,
      ),
      isFalse,
    );
    expect(
      entailedByOwnRoomCard(
        SoleNearObject(suspectId: 's1', objectId: 'o0', negated: false),
        picked,
      ),
      isFalse,
    );
    expect(
      entailedByOwnRoomCard(
        SameRow(suspectId: 's1', targetId: victimId, negated: true),
        picked,
      ),
      isFalse,
    );
    expect(
      entailedByOwnRoomCard(
        DirectionClue(
          suspectId: 's1',
          targetId: 's2',
          direction: Direction.north,
          negated: false,
        ),
        picked,
      ),
      isFalse,
    );
  });

  test('rule 1: with no room card picked, room-level candidates stay — '
      'including two BesideObject kinds and several negated InRoom cards', () {
    const picked = <Clue>[];
    expect(
      entailedByOwnRoomCard(
        BesideObject(suspectId: 's1', objectId: 'o0', negated: false),
        picked,
      ),
      isFalse,
    );
    expect(
      entailedByOwnRoomCard(
        BesideObject(suspectId: 's1', objectId: 'o2', negated: false),
        picked,
      ),
      isFalse,
    );
    expect(
      entailedByOwnRoomCard(
        InRoom(suspectId: 's1', roomId: 'r0', negated: true),
        picked,
      ),
      isFalse,
    );
    final otherGuestCards = [
      roomCard('s1'),
      const BesideObject(suspectId: 's2', objectId: 'o0', negated: false),
    ];
    expect(
      entailedByOwnRoomCard(
        BesideObject(suspectId: 's2', objectId: 'o0', negated: false),
        otherGuestCards,
      ),
      isFalse,
      reason: 'another guest\'s room card does not skip this guest',
    );
  });

  test(
    'rule 2: the sole candidate is skipped when the near card is picked',
    () {
      final picked = [
        NearObject(suspectId: 's1', objectId: 'o0', negated: false),
      ];
      expect(
        entailedBySoleNearCard(
          SoleNearObject(suspectId: 's1', objectId: 'o1', negated: false),
          picked,
          objects,
        ),
        isTrue,
        reason: 'the kind, not the instance id, decides the pair',
      );
    },
  );

  test(
    'rule 2: the near candidate is skipped when the sole card is picked',
    () {
      final picked = [
        SoleNearObject(suspectId: 's1', objectId: 'o1', negated: false),
      ];
      expect(
        entailedBySoleNearCard(
          NearObject(suspectId: 's1', objectId: 'o0', negated: false),
          picked,
          objects,
        ),
        isTrue,
      );
    },
  );

  test('rule 2: a different guest, kind or candidate type is not skipped', () {
    final picked = [
      NearObject(suspectId: 's1', objectId: 'o0', negated: false),
    ];
    expect(
      entailedBySoleNearCard(
        SoleNearObject(suspectId: 's2', objectId: 'o0', negated: false),
        picked,
        objects,
      ),
      isFalse,
      reason: 'a different guest',
    );
    expect(
      entailedBySoleNearCard(
        SoleNearObject(suspectId: 's1', objectId: 'o2', negated: false),
        picked,
        objects,
      ),
      isFalse,
      reason: 'a different kind',
    );
    expect(
      entailedBySoleNearCard(
        OnObject(suspectId: 's1', objectId: 'o1', negated: false),
        picked,
        objects,
      ),
      isFalse,
      reason: 'on and near carry disjoint information (checked, not a defect)',
    );
    expect(
      entailedBySoleNearCard(
        BesideObject(suspectId: 's1', objectId: 'o0', negated: false),
        picked,
        objects,
      ),
      isFalse,
    );
    expect(
      entailedBySoleNearCard(
        SoleNearObject(suspectId: 's1', objectId: 'o1', negated: false),
        const [],
        objects,
      ),
      isFalse,
      reason: 'nothing picked, nothing entailed',
    );
  });

  // Issue #116 / ADR 0012 fixtures: rooms must CONTAIN the object cells
  // (roomOf resolves a kind's rooms from the cells); r0 holds the two
  // piano instances, r1 holds the lamp. ADR 0011 fixtures above are
  // room-free and keep their shapes.
  const mapRooms = [
    RoomDef(
      id: 'r0',
      name: 'Pantry',
      cells: [(row: 0, col: 0), (row: 0, col: 1), (row: 1, col: 1)],
    ),
    RoomDef(
      id: 'r1',
      name: 'Hall',
      cells: [(row: 2, col: 1), (row: 3, col: 1)],
    ),
  ];

  test('ADR 0012 rule 1: a negated InRoom beside an item card whose kind '
      'the room lacks is skipped', () {
    final picked = [
      NearObject(suspectId: 's1', objectId: 'o0', negated: false),
    ];
    expect(
      entailedByOwnItemCard(
        const InRoom(suspectId: 's1', roomId: 'r1', negated: true),
        picked,
        objects,
        mapRooms,
      ),
      isTrue,
      reason: 'near the same-room piano: s1 is in a piano room, r1 has none',
    );
  });

  test('ADR 0012 rule 1: all four positive anchored kinds skip; negated '
      'cards and other guests do not', () {
    InRoom forRoom() =>
        const InRoom(suspectId: 's1', roomId: 'r1', negated: true);
    expect(
      entailedByOwnItemCard(
        forRoom(),
        [OnObject(suspectId: 's1', objectId: 'o0', negated: false)],
        objects,
        mapRooms,
      ),
      isTrue,
    );
    expect(
      entailedByOwnItemCard(
        forRoom(),
        [SoleNearObject(suspectId: 's1', objectId: 'o0', negated: false)],
        objects,
        mapRooms,
      ),
      isTrue,
    );
    expect(
      entailedByOwnItemCard(
        forRoom(),
        [BesideObject(suspectId: 's1', objectId: 'o0', negated: false)],
        objects,
        mapRooms,
      ),
      isTrue,
    );
    expect(
      entailedByOwnItemCard(
        forRoom(),
        [const BesideObject(suspectId: 's1', objectId: 'o2', negated: true)],
        objects,
        mapRooms,
      ),
      isFalse,
      reason: 'a negated item card is not a rule-1 anchor',
    );
    expect(
      entailedByOwnItemCard(
        forRoom(),
        [NearObject(suspectId: 's2', objectId: 'o0', negated: false)],
        objects,
        mapRooms,
      ),
      isFalse,
      reason: 'another guest\'s item card does not pin s1',
    );
  });

  test('ADR 0012 rule 1: a room holding the kind is kept — both cards '
      'informative (the protected class)', () {
    final picked = [
      NearObject(suspectId: 's1', objectId: 'o0', negated: false),
    ];
    expect(
      entailedByOwnItemCard(
        const InRoom(suspectId: 's1', roomId: 'r0', negated: true),
        picked,
        objects,
        mapRooms,
      ),
      isFalse,
      reason: 'r0 holds the piano: no entailment',
    );
  });

  test('ADR 0012 rule 1: a guest without a room-pinning anchor keeps his '
      'negated room candidates', () {
    final picked = [
      SameRow(suspectId: 's1', targetId: victimId, negated: true),
      SameRow(suspectId: 's1', targetId: 's2', negated: false),
    ];
    expect(
      entailedByOwnItemCard(
        const InRoom(suspectId: 's1', roomId: 'r1', negated: true),
        picked,
        objects,
        mapRooms,
      ),
      isFalse,
    );
    expect(
      entailedByOwnItemCard(
        const InRoom(suspectId: 's1', roomId: 'r1', negated: true),
        const [],
        objects,
        mapRooms,
      ),
      isFalse,
      reason: 'nothing picked, nothing forced',
    );
  });

  test('ADR 0012 rule 1: a positive InRoom candidate is never this skip', () {
    final picked = [
      NearObject(suspectId: 's1', objectId: 'o0', negated: false),
    ];
    expect(
      entailedByOwnItemCard(
        const InRoom(suspectId: 's1', roomId: 'r1', negated: false),
        picked,
        objects,
        mapRooms,
      ),
      isFalse,
    );
  });

  test('ADR 0012 rule 2: beside card first — the negated InRoom candidate '
      'for a room holding the kind is skipped', () {
    final picked = [
      BesideObject(suspectId: 's1', objectId: 'o2', negated: true),
    ];
    expect(
      entailedByBesideRoomPair(
        const InRoom(suspectId: 's1', roomId: 'r1', negated: true),
        picked,
        objects,
        mapRooms,
      ),
      isTrue,
      reason: 's1\'s room holds no lamp; r1 holds one',
    );
  });

  test('ADR 0012 rule 2 (mirror): room card first — the negated BesideObject '
      'candidate whose kind the already-excluded room holds is skipped', () {
    final picked = [const InRoom(suspectId: 's1', roomId: 'r1', negated: true)];
    expect(
      entailedByBesideRoomPair(
        const BesideObject(suspectId: 's1', objectId: 'o2', negated: true),
        picked,
        objects,
        mapRooms,
      ),
      isTrue,
      reason: 'r1 (already excluded) holds the lamp',
    );
  });

  test('ADR 0012 rule 2: a room holding NONE of the beside kind is kept — '
      'the protected, informative pair', () {
    final besideFirst = [
      BesideObject(suspectId: 's1', objectId: 'o2', negated: true),
    ];
    expect(
      entailedByBesideRoomPair(
        const InRoom(suspectId: 's1', roomId: 'r0', negated: true),
        besideFirst,
        objects,
        mapRooms,
      ),
      isFalse,
      reason: 'r0 holds no lamp: no entailment, both stay',
    );
    final roomFirst = [
      const InRoom(suspectId: 's1', roomId: 'r0', negated: true),
    ];
    expect(
      entailedByBesideRoomPair(
        const BesideObject(suspectId: 's1', objectId: 'o2', negated: true),
        roomFirst,
        objects,
        mapRooms,
      ),
      isFalse,
      reason: 'r0 holds no lamp on the mirror side either',
    );
  });

  test('ADR 0012 rule 2: a positive InRoom candidate is never this pair '
      'skip (branch pinned: pools cannot hold the contradictory shape)', () {
    expect(
      entailedByBesideRoomPair(
        const InRoom(suspectId: 's1', roomId: 'r1', negated: false),
        [const BesideObject(suspectId: 's1', objectId: 'o2', negated: true)],
        objects,
        mapRooms,
      ),
      isFalse,
    );
  });

  test('ADR 0012 rule 2: different guests, positive candidates and picked '
      'positives are not a pair', () {
    expect(
      entailedByBesideRoomPair(
        const InRoom(suspectId: 's1', roomId: 'r1', negated: true),
        [const BesideObject(suspectId: 's2', objectId: 'o2', negated: true)],
        objects,
        mapRooms,
      ),
      isFalse,
      reason: 'another guest\'s beside card',
    );
    expect(
      entailedByBesideRoomPair(
        const BesideObject(suspectId: 's1', objectId: 'o2', negated: true),
        [const InRoom(suspectId: 's2', roomId: 'r1', negated: true)],
        objects,
        mapRooms,
      ),
      isFalse,
      reason: 'another guest\'s room card',
    );
    expect(
      entailedByBesideRoomPair(
        const BesideObject(suspectId: 's1', objectId: 'o2', negated: false),
        [const InRoom(suspectId: 's1', roomId: 'r1', negated: true)],
        objects,
        mapRooms,
      ),
      isFalse,
      reason:
          'a positive beside candidate beside his own negated room card '
          'carries new information',
    );
    expect(
      entailedByBesideRoomPair(
        NearObject(suspectId: 's1', objectId: 'o2', negated: false),
        const [],
        objects,
        mapRooms,
      ),
      isFalse,
      reason: 'only beside/room cards form the pair',
    );
  });

  test('ADR 0012 rule 3: a negated InRoom is skipped when another guest '
      'holds a positive InRoom for the same room', () {
    final picked = [
      const InRoom(suspectId: 's2', roomId: 'r1', negated: false),
    ];
    expect(
      entailedByOtherRoomCard(
        const InRoom(suspectId: 's1', roomId: 'r1', negated: true),
        picked,
      ),
      isTrue,
      reason: 'one guest per room: s2 holds r1, so s1 cannot',
    );
  });

  test('ADR 0012 rule 3: only the same room, only a positive holder', () {
    final holderNegated = [
      const InRoom(suspectId: 's2', roomId: 'r1', negated: true),
    ];
    expect(
      entailedByOtherRoomCard(
        const InRoom(suspectId: 's1', roomId: 'r1', negated: true),
        holderNegated,
      ),
      isFalse,
      reason: 'a negated holder excludes only himself',
    );
    final otherRoom = [
      const InRoom(suspectId: 's2', roomId: 'r0', negated: false),
    ];
    expect(
      entailedByOtherRoomCard(
        const InRoom(suspectId: 's1', roomId: 'r1', negated: true),
        otherRoom,
      ),
      isFalse,
    );
    expect(
      entailedByOtherRoomCard(
        const InRoom(suspectId: 's1', roomId: 'r1', negated: false),
        [const InRoom(suspectId: 's2', roomId: 'r1', negated: false)],
      ),
      isFalse,
      reason: 'a positive candidate is never this skip',
    );
    expect(
      entailedByOtherRoomCard(
        const InRoom(suspectId: 's1', roomId: 'r1', negated: true),
        const [],
      ),
      isFalse,
      reason: 'nothing picked, nothing forced',
    );
  });
}
