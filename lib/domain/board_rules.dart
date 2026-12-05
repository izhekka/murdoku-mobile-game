import 'package:murdoku/domain/models.dart';

/// Which board interaction is active.
enum BoardTool { place, markX, notes }

/// True when [pos] can host [suspectId] right now: the cell must be free of
/// other guests and must not be the victim's cell.
bool canPlace(
  MurderCase murderCase,
  Map<String, Pos> placed,
  String suspectId,
  Pos pos,
) {
  if (pos == murderCase.victimPos) return false;
  if (_occupiedByOther(placed, suspectId, pos)) return false;
  if (_blockedByObject(murderCase.objects, pos)) return false;
  return true;
}

/// True when a guest other than [suspectId] already sits at [pos].
bool _occupiedByOther(Map<String, Pos> placed, String suspectId, Pos pos) {
  for (final entry in placed.entries) {
    if (entry.key != suspectId && entry.value == pos) return true;
  }
  return false;
}

/// True when [pos] holds furniture a guest may not share.
bool _blockedByObject(List<ObjectDef> objects, Pos pos) {
  for (final item in objects) {
    if (item.pos == pos && !item.occupiable) return true;
  }
  return false;
}

/// True when every guest is placed and every placement is exact.
bool boardSolved(MurderCase murderCase, Map<String, Pos> placed) {
  if (placed.length != murderCase.suspects.length) return false;
  for (final entry in placed.entries) {
    if (murderCase.solution[entry.key] != entry.value) return false;
  }
  return true;
}
