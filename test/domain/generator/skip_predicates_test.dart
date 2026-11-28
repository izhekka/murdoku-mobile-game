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
}
