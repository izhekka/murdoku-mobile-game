import 'package:murdoku/domain/clue_eval.dart';
import 'package:murdoku/domain/models.dart';

/// Issue 122 / ADR 0017: true when the positive [clue] confines its guest to
/// the victim's room. That room holds exactly one guest, the murderer (ADR
/// 0014), so such a card names the killer by location.
///
/// Tests every grid cell with only the clue's guest placed; the victim cell
/// is ignored. Flags when the true cells are non-empty and all lie in the
/// victim's room. Cards that need another guest's position (a suspect
/// target) cannot pin alone and are never flagged; negated cards are out of
/// scope.
bool pinsToVictimRoom(
  Clue clue,
  List<RoomDef> rooms,
  Pos victimPos,
  List<ObjectDef> objects,
  int gridSize,
) {
  if (clue.negated || _needsOtherGuest(clue)) return false;
  final victimRoom = roomOf(rooms, victimPos);
  final cells = _trueCells(clue, rooms, victimPos, objects, gridSize);
  return cells.isNotEmpty && cells.every((c) => roomOf(rooms, c) == victimRoom);
}

/// The non-victim cells where [clue] holds with only its guest placed.
List<Pos> _trueCells(
  Clue clue,
  List<RoomDef> rooms,
  Pos victimPos,
  List<ObjectDef> objects,
  int gridSize,
) => [
  for (final cell in _cells(gridSize))
    if (cell != victimPos && _holdsAlone(clue, cell, rooms, victimPos, objects))
      cell,
];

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
