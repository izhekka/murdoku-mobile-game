import 'package:murdoku/domain/models.dart';

int _manhattan(Pos a, Pos b) => (a.row - b.row).abs() + (a.col - b.col).abs();

/// Computes the set of rooms where a guest could be placed given their current
/// cards (issue 119). Used to detect forcing clues (clues that pin to one room).
/// Returns an empty set if the cards are mutually contradictory.
Set<String> possibleRooms(
  String suspectId,
  List<Clue> pickedCards,
  List<RoomDef> rooms,
  Map<String, Pos> placement,
  Pos victimPos,
  List<ObjectDef> objects,
) => <String>{
  for (final room in rooms)
    if (room.cells.isNotEmpty &&
        _roomSatisfiesAllCards(
          suspectId,
          room,
          pickedCards,
          placement,
          victimPos,
          rooms,
          objects,
        ))
      room.id,
};

bool _roomSatisfiesAllCards(
  String suspectId,
  RoomDef room,
  List<Clue> pickedCards,
  Map<String, Pos> placement,
  Pos victimPos,
  List<RoomDef> rooms,
  List<ObjectDef> objects,
) {
  final testPos = room.cells.first;
  final testPlacement = {...placement, suspectId: testPos};
  return pickedCards
      .where((c) => c.suspectId == suspectId)
      .every(
        (card) =>
            _cardHolds(card, testPos, testPlacement, victimPos, rooms, objects),
      );
}

bool _cardHolds(
  Clue card,
  Pos testPos,
  Map<String, Pos> testPlacement,
  Pos victimPos,
  List<RoomDef> rooms,
  List<ObjectDef> objects,
) {
  final holds = _holds(
    card,
    testPos,
    placement: testPlacement,
    victimPos: victimPos,
    rooms: rooms,
    objects: objects,
  );
  return card.negated ? !holds : holds;
}

/// Detects if a clue is anchored to the victim's position (issue 119).
/// Position-anchored clues directly expose the victim's coordinates and should
/// be excluded from generated cases. Currently detects SameRow/SameCol/
/// DirectionClue targeting the victim ('V').
bool clueReferencesVictimPosition(
  Clue clue,
  Pos victimPos,
  List<RoomDef> rooms,
) => _targetIsVictim(clue);

bool _targetIsVictim(Clue clue) => switch (clue) {
  SameRow(:final targetId) => targetId == victimId,
  SameCol(:final targetId) => targetId == victimId,
  DirectionClue(:final targetId) => targetId == victimId,
  _ => false,
};

/// Detects if a clue is tautological (redundant) given the picked cards (issue 119).
/// A clue is tautological if it doesn't narrow the solution space — the candidate
/// set is identical with and without it.
bool isTautology(
  Clue testClue,
  List<Clue> pickedCards,
  Map<String, Pos> placement,
  Pos victimPos,
  List<RoomDef> rooms,
  List<ObjectDef> objects,
) {
  // For now, we'll use a simple check: if the clue is redundant with existing
  // cards, it's tautological. We check if adding it changes possible rooms.
  final suspectId = testClue.suspectId;

  // Filter picked cards to only this suspect's cards; cards for other suspects
  // might reference unknown targets in the partial placement, causing _holds to throw.
  final suspectCards = pickedCards
      .where((c) => c.suspectId == suspectId)
      .toList();

  // Get possible rooms WITHOUT the test clue
  final withoutClue = possibleRooms(
    suspectId,
    suspectCards,
    rooms,
    placement,
    victimPos,
    objects,
  );

  // Get possible rooms WITH the test clue
  final withClue = possibleRooms(
    suspectId,
    [...suspectCards, testClue],
    rooms,
    placement,
    victimPos,
    objects,
  );

  // If the sets are identical, the clue doesn't add information
  return withoutClue == withClue;
}

/// Evaluates a clue against a candidate placement. [placement] maps suspectId
/// -> Pos for ALL suspects. The target id `V` resolves to [victimPos].
/// Throws ArgumentError if the clue references an unknown id or has
/// suspectId == targetId.
bool evaluateClue(
  Clue clue, {
  required Map<String, Pos> placement,
  required Pos victimPos,
  required List<RoomDef> rooms,
  required List<ObjectDef> objects,
}) {
  final suspectPos =
      placement[clue.suspectId] ??
      (throw ArgumentError('unknown suspect id: ${clue.suspectId}'));
  final raw = _holds(
    clue,
    suspectPos,
    placement: placement,
    victimPos: victimPos,
    rooms: rooms,
    objects: objects,
  );
  return clue.negated ? !raw : raw;
}

/// Dispatches the raw (pre-negation) predicate per clue family: the room-
/// and object-anchored kinds resolve their anchor by id, the target-bearing
/// kinds resolve the target's position (issue 35 decomposition).
bool _holds(
  Clue clue,
  Pos suspectPos, {
  required Map<String, Pos> placement,
  required Pos victimPos,
  required List<RoomDef> rooms,
  required List<ObjectDef> objects,
}) {
  if (clue is InRoom) return _roomHolds(clue.roomId, suspectPos, rooms);
  if (clue is BesideObject) {
    // UX-8 / ADR 0004, type-anchored per issue 113: the item clue means the
    // guest's room holds some instance of the item's kind — never
    // Manhattan-adjacency through a wall, never one concrete instance.
    final guestRoom = roomOf(rooms, suspectPos);
    return _kindInstances(
      clue.objectId,
      objects,
    ).any((item) => roomOf(rooms, item.pos) == guestRoom);
  }
  if (clue is Beside) {
    return _manhattan(
          suspectPos,
          _targetPos(clue.targetId, clue.suspectId, placement, victimPos),
        ) ==
        1;
  }
  // Issue 111 object-cell kinds anchor on the item's KIND (issue 113), not
  // on a target.
  final objectCell = _objectCellHolds(
    clue,
    suspectPos,
    placement: placement,
    rooms: rooms,
    objects: objects,
  );
  if (objectCell != null) return objectCell;
  return _targetHolds(
    clue,
    suspectPos,
    placement: placement,
    victimPos: victimPos,
    rooms: rooms,
  );
}

/// The issue-111 object-cell kinds' raw predicate (type-anchored per issue
/// 113: every check runs over ALL instances of the witness object's kind);
/// null when [clue] is none of them, so the caller falls through to the
/// target-bearing kinds.
bool? _objectCellHolds(
  Clue clue,
  Pos suspectPos, {
  required Map<String, Pos> placement,
  required List<RoomDef> rooms,
  required List<ObjectDef> objects,
}) {
  if (clue is OnObject) {
    return _kindInstances(
      clue.objectId,
      objects,
    ).any((item) => item.pos == suspectPos);
  }
  if (clue is NearObject) {
    return _isNear(suspectPos, _kindInstances(clue.objectId, objects), rooms);
  }
  if (clue is SoleNearObject) {
    return _soleNearHolds(clue, suspectPos, placement, rooms, objects);
  }
  return null;
}

/// Near (issue 113): [pos] is a same-room orthogonal neighbour of some
/// instance — Manhattan exactly 1 AND in that instance's room. Behind a
/// wall is not near; the instance's own cell is not near (that is OnObject).
bool _isNear(Pos pos, List<ObjectDef> instances, List<RoomDef> rooms) =>
    instances.any(
      (item) =>
          _manhattan(pos, item.pos) == 1 &&
          roomOf(rooms, pos) == roomOf(rooms, item.pos),
    );

/// True when [pos] sits ON some instance or is same-room adjacent to one —
/// the map-wide exclusion the other guests of a SoleNearObject card live
/// under (issue 113).
bool _onOrSameRoomNear(
  Pos pos,
  List<ObjectDef> instances,
  List<RoomDef> rooms,
) => instances.any(
  (item) =>
      item.pos == pos ||
      (_manhattan(pos, item.pos) == 1 &&
          roomOf(rooms, pos) == roomOf(rooms, item.pos)),
);

/// SoleNearObject (issue 113): the card's guest is near some instance of
/// the kind AND every OTHER guest map-wide is neither same-room adjacent
/// to any instance nor sitting on one. Distance 0 counts against the
/// others even though it is not "near" for the card's guest.
bool _soleNearHolds(
  SoleNearObject clue,
  Pos suspectPos,
  Map<String, Pos> placement,
  List<RoomDef> rooms,
  List<ObjectDef> objects,
) {
  final instances = _kindInstances(clue.objectId, objects);
  if (!_isNear(suspectPos, instances, rooms)) return false;
  for (final entry in placement.entries) {
    if (entry.key == clue.suspectId) continue;
    if (_onOrSameRoomNear(entry.value, instances, rooms)) return false;
  }
  return true;
}

/// All instances on the map of the witness object's KIND (issue 113: object
/// cards mean the item type; the id's object is only the rendered witness).
List<ObjectDef> _kindInstances(String objectId, List<ObjectDef> objects) {
  final kind = _objectById(objectId, objects).kind;
  return [
    for (final o in objects)
      if (o.kind == kind) o,
  ];
}

/// The raw predicate for the positional target-bearing clue kinds (row,
/// column and direction; [Beside] is handled in [_holds]).
bool _targetHolds(
  Clue clue,
  Pos suspectPos, {
  required Map<String, Pos> placement,
  required Pos victimPos,
  required List<RoomDef> rooms,
}) => switch (clue) {
  SameRow(:final targetId) =>
    suspectPos.row ==
        _targetPos(targetId, clue.suspectId, placement, victimPos).row,
  SameCol(:final targetId) =>
    suspectPos.col ==
        _targetPos(targetId, clue.suspectId, placement, victimPos).col,
  DirectionClue(:final targetId, :final direction) => _directionHolds(
    direction,
    suspectPos,
    _targetPos(targetId, clue.suspectId, placement, victimPos),
  ),
  _ => throw ArgumentError('no target-bearing predicate for: $clue'),
};

/// True when [suspectPos] lies strictly in [direction] of [targetPos].
bool _directionHolds(Direction direction, Pos suspectPos, Pos targetPos) =>
    switch (direction) {
      Direction.north => suspectPos.row < targetPos.row,
      Direction.south => suspectPos.row > targetPos.row,
      Direction.west => suspectPos.col < targetPos.col,
      Direction.east => suspectPos.col > targetPos.col,
    };

/// Resolves a clue's target position: the victim cell for `V`, otherwise the
/// suspect's placement. Self-referencing and unknown ids throw.
Pos _targetPos(
  String targetId,
  String suspectId,
  Map<String, Pos> placement,
  Pos victimPos,
) {
  if (targetId == suspectId) {
    throw ArgumentError('clue references its own suspect: $targetId');
  }
  if (targetId == victimId) return victimPos;
  return placement[targetId] ??
      (throw ArgumentError('unknown target id: $targetId'));
}

/// True when [suspectPos] is inside the room with id [roomId].
bool _roomHolds(String roomId, Pos suspectPos, List<RoomDef> rooms) {
  final room = rooms.firstWhere(
    (r) => r.id == roomId,
    orElse: () => throw ArgumentError('unknown room id: $roomId'),
  );
  return room.contains(suspectPos);
}

/// The furniture item with id [objectId]; unknown ids throw.
ObjectDef _objectById(String objectId, List<ObjectDef> objects) =>
    objects.firstWhere(
      (o) => o.id == objectId,
      orElse: () => throw ArgumentError('unknown object id: $objectId'),
    );
