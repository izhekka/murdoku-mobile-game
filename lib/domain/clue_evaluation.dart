import 'package:murdoku/domain/models.dart';

int _manhattanDistance(Pos from, Pos to) =>
    (from.row - to.row).abs() + (from.col - to.col).abs();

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
  final unary = _unaryHolds(clue, suspectPos, placement, rooms, objects);
  if (unary != null) return unary;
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
    return _manhattanDistance(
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

/// The room- and position-anchored kinds' raw predicate ([InRoom] plus the
/// issue-119 [Seated], [InLine] and [SameRoomAs]); null when [clue] is none
/// of them.
bool? _unaryHolds(
  Clue clue,
  Pos suspectPos,
  Map<String, Pos> placement,
  List<RoomDef> rooms,
  List<ObjectDef> objects,
) => switch (clue) {
  InRoom(:final roomId) => _roomHolds(roomId, suspectPos, rooms),
  SameRoomAs() => _sameRoomHolds(clue, suspectPos, placement, rooms),
  InCorner() => isRoomCorner(rooms, suspectPos),
  AloneInRoom() => _aloneHolds(clue, suspectPos, placement, rooms),
  _ => _lineOrSeatHolds(clue, suspectPos, objects),
};

/// [InLine] and [Seated]; null for every other kind.
bool? _lineOrSeatHolds(Clue clue, Pos suspectPos, List<ObjectDef> objects) =>
    switch (clue) {
      Seated() => objects.any((o) => o.occupiable && o.pos == suspectPos),
      InLine() => _lineHolds(clue, suspectPos),
      _ => null,
    };

/// [InLine]: the guest stands in the named row or column.
bool _lineHolds(InLine clue, Pos suspectPos) =>
    (clue.isCol ? suspectPos.col : suspectPos.row) == clue.index;

/// [AloneInRoom]: no other guest shares the guest's room (the victim is not
/// in [placement], so it never counts).
bool _aloneHolds(
  AloneInRoom clue,
  Pos suspectPos,
  Map<String, Pos> placement,
  List<RoomDef> rooms,
) {
  final room = roomOf(rooms, suspectPos);
  return !placement.entries.any(
    (e) => e.key != clue.suspectId && roomOf(rooms, e.value) == room,
  );
}

/// [SameRoomAs]: the guest and the target guest share a room.
bool _sameRoomHolds(
  SameRoomAs clue,
  Pos suspectPos,
  Map<String, Pos> placement,
  List<RoomDef> rooms,
) {
  final target =
      placement[clue.targetId] ??
      (throw ArgumentError('unknown target id: ${clue.targetId}'));
  return roomOf(rooms, suspectPos) == roomOf(rooms, target);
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
          _manhattanDistance(pos, item.pos) == 1 &&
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
      (_manhattanDistance(pos, item.pos) == 1 &&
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
