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

  // Issue #118: ADR 0012 rule 3 (entailedByOtherRoomCard) is removed —
  // with rooms holding several guests, another guest's positive InRoom no
  // longer forces a negated room card, so cross-guest room-exclusion cards
  // become informative and may ship.

  // Issue #117 / ADR 0013 fixtures: three rooms so a kind can span two of
  // them (piano in r0 and r2, lamp in r0 and r1) while others sit in one
  // (table in r1, portrait in r0). The closure narrows item kinds by their
  // rooms, so both topologies need coverage.
  const closureRooms = [
    RoomDef(
      id: 'r0',
      name: 'Library',
      cells: [(row: 0, col: 0), (row: 0, col: 1), (row: 1, col: 1)],
    ),
    RoomDef(
      id: 'r1',
      name: 'Kitchen',
      cells: [(row: 2, col: 1), (row: 3, col: 1)],
    ),
    RoomDef(
      id: 'r2',
      name: 'Study',
      cells: [(row: 4, col: 1), (row: 5, col: 1)],
    ),
  ];
  const closureObjects = [
    ObjectDef(id: 'o0', kind: ObjectKind.piano, pos: (row: 0, col: 0)),
    ObjectDef(id: 'o1', kind: ObjectKind.piano, pos: (row: 4, col: 1)),
    ObjectDef(id: 'o2', kind: ObjectKind.lamp, pos: (row: 2, col: 1)),
    ObjectDef(id: 'o3', kind: ObjectKind.table, pos: (row: 3, col: 1)),
    ObjectDef(id: 'o4', kind: ObjectKind.portrait, pos: (row: 1, col: 1)),
    ObjectDef(id: 'o5', kind: ObjectKind.lamp, pos: (row: 0, col: 1)),
  ];

  test('ADR 0013: the possible set starts at every room and narrows per '
      'card shape', () {
    expect(possibleRoomsFor('s1', [], closureObjects, closureRooms), {
      'r0',
      'r1',
      'r2',
    });
    final pinned = [
      const InRoom(suspectId: 's1', roomId: 'r1', negated: false),
    ];
    expect(possibleRoomsFor('s1', pinned, closureObjects, closureRooms), {
      'r1',
    });
    final excluded = [
      const InRoom(suspectId: 's1', roomId: 'r1', negated: true),
    ];
    expect(possibleRoomsFor('s1', excluded, closureObjects, closureRooms), {
      'r0',
      'r2',
    });
    final multiRoomKind = [
      const BesideObject(suspectId: 's1', objectId: 'o0', negated: false),
    ];
    expect(
      possibleRoomsFor('s1', multiRoomKind, closureObjects, closureRooms),
      {'r0', 'r2'},
      reason: 'a positive item card narrows to the kind\'s rooms',
    );
    final singleRoomKind = [
      const NearObject(suspectId: 's1', objectId: 'o3', negated: false),
    ];
    expect(
      possibleRoomsFor('s1', singleRoomKind, closureObjects, closureRooms),
      {'r1'},
    );
    final negBesideKind = [
      const BesideObject(suspectId: 's1', objectId: 'o2', negated: true),
    ];
    expect(
      possibleRoomsFor('s1', negBesideKind, closureObjects, closureRooms),
      {'r2'},
      reason: 'a negated beside card removes the kind\'s rooms',
    );
    final otherGuest = [
      const InRoom(suspectId: 's2', roomId: 'r0', negated: false),
    ];
    expect(possibleRoomsFor('s1', otherGuest, closureObjects, closureRooms), {
      'r0',
      'r1',
      'r2',
    }, reason: 'no cross-guest room claims under issue #118');
    final noRoomStatement = [
      SameRow(suspectId: 's1', targetId: victimId, negated: true),
      DirectionClue(
        suspectId: 's1',
        targetId: 's2',
        direction: Direction.north,
        negated: false,
      ),
    ];
    expect(
      possibleRoomsFor('s1', noRoomStatement, closureObjects, closureRooms),
      {'r0', 'r1', 'r2'},
      reason: 'row and direction cards carry no room statement',
    );
    final conflictingPin = [
      const InRoom(suspectId: 's1', roomId: 'r1', negated: true),
      const InRoom(suspectId: 's1', roomId: 'r1', negated: false),
    ];
    expect(
      possibleRoomsFor('s1', conflictingPin, closureObjects, closureRooms),
      isEmpty,
      reason: 'a pin onto an already-excluded room (synthetic fixture only)',
    );
  });

  test('ADR 0013 forced skip: negated InRoom by the possible set', () {
    final pinnedToR1 = [
      const InRoom(suspectId: 's1', roomId: 'r1', negated: false),
    ];
    expect(
      forcedByPossibleRooms(
        const InRoom(suspectId: 's1', roomId: 'r0', negated: true),
        pinnedToR1,
        closureObjects,
        closureRooms,
      ),
      isTrue,
      reason: 'r0 lies outside the only possible room',
    );
    expect(
      forcedByPossibleRooms(
        const InRoom(suspectId: 's1', roomId: 'r1', negated: true),
        pinnedToR1,
        closureObjects,
        closureRooms,
      ),
      isFalse,
      reason: 'the guest\'s own possible room is never forced away',
    );
    final multiRoomAnchor = [
      const NearObject(suspectId: 's1', objectId: 'o0', negated: false),
    ];
    expect(
      forcedByPossibleRooms(
        const InRoom(suspectId: 's1', roomId: 'r1', negated: true),
        multiRoomAnchor,
        closureObjects,
        closureRooms,
      ),
      isTrue,
      reason: 'the piano anchor already keeps s1 out of r1',
    );
    expect(
      forcedByPossibleRooms(
        const InRoom(suspectId: 's1', roomId: 'r2', negated: true),
        multiRoomAnchor,
        closureObjects,
        closureRooms,
      ),
      isFalse,
      reason: 'r2 still holds a piano: both cards informative',
    );
  });

  test('ADR 0013 forced skip: positive InRoom by the possible set', () {
    final singleRoomAnchor = [
      const NearObject(suspectId: 's1', objectId: 'o3', negated: false),
    ];
    expect(
      forcedByPossibleRooms(
        const InRoom(suspectId: 's1', roomId: 'r1', negated: false),
        singleRoomAnchor,
        closureObjects,
        closureRooms,
      ),
      isTrue,
      reason: 'the lamp-only room already pins s1 (the 25/23/5 class)',
    );
    final multiRoomAnchor = [
      const NearObject(suspectId: 's1', objectId: 'o0', negated: false),
    ];
    expect(
      forcedByPossibleRooms(
        const InRoom(suspectId: 's1', roomId: 'r0', negated: false),
        multiRoomAnchor,
        closureObjects,
        closureRooms,
      ),
      isFalse,
      reason: 'two piano rooms left: the room card adds the pin',
    );
    expect(
      forcedByPossibleRooms(
        const InRoom(suspectId: 's1', roomId: 'r0', negated: false),
        const [],
        closureObjects,
        closureRooms,
      ),
      isFalse,
      reason: 'nothing picked, nothing forced',
    );
  });

  test('ADR 0013 forced skip: BesideObject of either polarity by the '
      'possible set', () {
    final multiRoomAnchor = [
      const NearObject(suspectId: 's1', objectId: 'o0', negated: false),
    ];
    expect(
      forcedByPossibleRooms(
        const BesideObject(suspectId: 's1', objectId: 'o1', negated: false),
        multiRoomAnchor,
        closureObjects,
        closureRooms,
      ),
      isTrue,
      reason: 'every piano room is already the whole possible set',
    );
    expect(
      forcedByPossibleRooms(
        const BesideObject(suspectId: 's1', objectId: 'o2', negated: false),
        multiRoomAnchor,
        closureObjects,
        closureRooms,
      ),
      isFalse,
      reason: 'the possible set holds a room without a lamp',
    );
    final pinnedToR0 = [
      const InRoom(suspectId: 's1', roomId: 'r0', negated: false),
    ];
    expect(
      forcedByPossibleRooms(
        const BesideObject(suspectId: 's1', objectId: 'o3', negated: true),
        pinnedToR0,
        closureObjects,
        closureRooms,
      ),
      isTrue,
      reason: 'r0 holds no table: the exclusion is already settled',
    );
    expect(
      forcedByPossibleRooms(
        const BesideObject(suspectId: 's1', objectId: 'o3', negated: true),
        [const InRoom(suspectId: 's1', roomId: 'r1', negated: false)],
        closureObjects,
        closureRooms,
      ),
      isFalse,
      reason: 'r1 holds a table: both cards informative (the #113-kept class)',
    );
    expect(
      forcedByPossibleRooms(
        const BesideObject(suspectId: 's1', objectId: 'o2', negated: true),
        const [],
        closureObjects,
        closureRooms,
      ),
      isFalse,
      reason: 'nothing picked, nothing forced',
    );
  });

  test('ADR 0013: cell-level and row candidates are never forced', () {
    final multiRoomAnchor = [
      const NearObject(suspectId: 's1', objectId: 'o0', negated: false),
    ];
    expect(
      forcedByPossibleRooms(
        const NearObject(suspectId: 's1', objectId: 'o2', negated: false),
        multiRoomAnchor,
        closureObjects,
        closureRooms,
      ),
      isFalse,
      reason: 'on/near/sole carry cell-level facts (the protected pairs)',
    );
    expect(
      forcedByPossibleRooms(
        SameRow(suspectId: 's1', targetId: victimId, negated: true),
        multiRoomAnchor,
        closureObjects,
        closureRooms,
      ),
      isFalse,
      reason: 'rows and directions carry no room statement',
    );
    // The possible-nonempty guard of the positive beside check: an empty
    // leave-one-out set (synthetic conflicting fixture) never marks the
    // card forced.
    final conflictingPin = [
      const InRoom(suspectId: 's1', roomId: 'r1', negated: true),
      const InRoom(suspectId: 's1', roomId: 'r1', negated: false),
    ];
    expect(
      forcedByPossibleRooms(
        const BesideObject(suspectId: 's1', objectId: 'o2', negated: false),
        conflictingPin,
        closureObjects,
        closureRooms,
      ),
      isFalse,
    );
  });

  test('ADR 0013: the item card displaces the room card it settles '
      '(count-neutral swap)', () {
    final picked = <Clue>[
      const InRoom(suspectId: 's1', roomId: 'r1', negated: false),
    ];
    expect(
      addWithClosure(
        const NearObject(suspectId: 's1', objectId: 'o3', negated: false),
        picked,
        closureObjects,
        closureRooms,
      ),
      isTrue,
    );
    expect(picked, hasLength(1), reason: 'the swap kept the count');
    expect(picked.single, isA<NearObject>());
  });

  test('ADR 0013: a negated BesideObject arrival displaces the negated '
      'room card it settles', () {
    // The portrait's single room lies inside the piano's two: once the
    // piano exclusion is held, the portrait exclusion is implied.
    final picked = <Clue>[
      const BesideObject(suspectId: 's1', objectId: 'o4', negated: true),
    ];
    expect(
      addWithClosure(
        const BesideObject(suspectId: 's1', objectId: 'o0', negated: true),
        picked,
        closureObjects,
        closureRooms,
      ),
      isTrue,
    );
    expect(picked, hasLength(1));
    expect((picked.single as BesideObject).objectId, 'o0');
  });

  test('ADR 0013: no displacement when the arriving item card settles '
      'nothing (the informative pair ships)', () {
    final picked = <Clue>[
      const InRoom(suspectId: 's1', roomId: 'r0', negated: false),
      const NearObject(suspectId: 's1', objectId: 'o0', negated: false),
    ];
    expect(
      addWithClosure(
        const NearObject(suspectId: 's1', objectId: 'o1', negated: false),
        picked,
        closureObjects,
        closureRooms,
      ),
      isTrue,
    );
    expect(picked, hasLength(3));
    expect(
      picked.whereType<InRoom>(),
      hasLength(1),
      reason: 'the near card adds a new cell fact, not a room statement',
    );
  });

  test(
    'ADR 0013: the displacement only touches the arriving card\'s guest',
    () {
      final picked = <Clue>[
        const InRoom(suspectId: 's2', roomId: 'r1', negated: false),
      ];
      expect(
        addWithClosure(
          const NearObject(suspectId: 's1', objectId: 'o3', negated: false),
          picked,
          closureObjects,
          closureRooms,
        ),
        isTrue,
      );
      expect(picked, hasLength(2), reason: 's2\'s room card is not s1\'s');
    },
  );

  test('ADR 0013: addWithClosure skips room-level cards the picked set '
      'settles and keeps settled candidates out', () {
    final pinnedToR1 = <Clue>[
      const InRoom(suspectId: 's1', roomId: 'r1', negated: false),
    ];
    expect(
      addWithClosure(
        const InRoom(suspectId: 's1', roomId: 'r0', negated: true),
        pinnedToR1,
        closureObjects,
        closureRooms,
      ),
      isFalse,
      reason: 'a room-card arrival is no displacer; the skip applies',
    );
    final pianoAnchor = <Clue>[
      const NearObject(suspectId: 's1', objectId: 'o0', negated: false),
    ];
    expect(
      addWithClosure(
        const InRoom(suspectId: 's1', roomId: 'r1', negated: true),
        pianoAnchor,
        closureObjects,
        closureRooms,
      ),
      isFalse,
      reason: 'r1 is already excluded by the piano anchor',
    );
    expect(
      addWithClosure(
        const NearObject(suspectId: 's1', objectId: 'o3', negated: false),
        <Clue>[],
        closureObjects,
        closureRooms,
      ),
      isTrue,
      reason: 'cell-level arrivals with nothing settled are added',
    );
  });
}
