import 'package:murdoku/domain/clue_evaluation.dart';
import 'package:murdoku/domain/models.dart';

/// Issue 122 / ADR 0017: true when the positive [clue] confines its guest to
/// the victim's room. That room holds exactly one guest, the murderer (ADR
/// 0014), so such a card names the killer by location.
///
/// Tests every grid cell with only the clue's guest placed; the victim cell
/// is ignored. Flags when the true cells are non-empty and all lie in the
/// victim's room — so the first true cell outside it ends the scan (issue
/// #98: the filter runs on every positive candidate of every attempt).
/// Cards that need another guest's position (a suspect target) cannot pin
/// alone and are never flagged; negated cards are out of scope.
bool pinsToVictimRoom(
  Clue clue,
  List<RoomDef> rooms,
  Pos victimPos,
  List<ObjectDef> objects,
  int gridSize,
) {
  if (clue.negated || _needsOtherGuest(clue)) return false;
  final victimRoom = roomOf(rooms, victimPos);
  var inside = false;
  for (final cell in _trueCells(clue, rooms, victimPos, objects, gridSize)) {
    if (roomOf(rooms, cell) != victimRoom) return false;
    inside = true;
  }
  return inside;
}

/// The non-victim cells where [clue] holds with only its guest placed, in
/// row-major order, produced one at a time.
Iterable<Pos> _trueCells(
  Clue clue,
  List<RoomDef> rooms,
  Pos victimPos,
  List<ObjectDef> objects,
  int gridSize,
) sync* {
  for (final cell in _cells(gridSize)) {
    if (cell != victimPos &&
        _holdsAlone(clue, cell, rooms, victimPos, objects)) {
      yield cell;
    }
  }
}

/// Every cell of the [gridSize] x [gridSize] board.
Iterable<Pos> _cells(int gridSize) sync* {
  for (var row = 0; row < gridSize; row++) {
    for (var col = 0; col < gridSize; col++) {
      yield (row: row, col: col);
    }
  }
}

/// [clue] evaluated with only its own guest placed at [cell].
bool _holdsAlone(
  Clue clue,
  Pos cell,
  List<RoomDef> rooms,
  Pos victimPos,
  List<ObjectDef> objects,
) => evaluateClue(
  clue,
  placement: {clue.suspectId: cell},
  victimPos: victimPos,
  rooms: rooms,
  objects: objects,
);

/// True when [clue] reads another guest's position (a victim target needs
/// only the victim cell, so it can pin alone).
bool _needsOtherGuest(Clue clue) =>
    clue is SameRoomAs ||
    clue is AloneInRoom ||
    (_targetOf(clue) ?? victimId) != victimId;

/// The target id of the target-bearing kinds; null for the rest.
String? _targetOf(Clue clue) => switch (clue) {
  SameRow(:final targetId) => targetId,
  SameCol(:final targetId) => targetId,
  Beside(:final targetId) => targetId,
  DirectionClue(:final targetId) => targetId,
  _ => null,
};
