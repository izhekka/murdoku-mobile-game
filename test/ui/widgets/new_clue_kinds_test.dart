import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/localized_names.dart';
import 'package:murdoku/domain/models.dart';
import 'package:murdoku/l10n/generated/app_localizations.dart';
import 'package:murdoku/ui/widgets/suspect_panel.dart';

/// Issue 119: the three new card kinds render in English and Russian, and
/// the shipped-form guards reject the forms that never ship.
void main() {
  Pos p(int row, int col) => (row: row, col: col);
  final c = MurderCase(
    seed: 1,
    difficulty: Difficulty.easy,
    rooms: [
      RoomDef(
        id: 'r0',
        name: 'Library',
        cells: [p(0, 0), p(0, 1)],
        poolIndex: 1,
      ),
    ],
    objects: const [],
    suspects: const [
      Suspect(id: 's0', name: 'Jack', poolIndex: 9),
      Suspect(id: 's1', name: 'Kai', poolIndex: 10),
    ],
    victimPos: p(1, 0),
    murdererId: 's0',
    clues: const [],
    solution: {'s0': p(0, 0), 's1': p(0, 1)},
  );

  String say(Clue clue, String locale) => describeClue(
    clue,
    c,
    lookupAppLocalizations(Locale(locale)),
    NameForms.forLocale(locale, c),
  );

  test('English templates', () {
    expect(
      say(
        const SameRoomAs(suspectId: 's0', targetId: 's1', negated: false),
        'en',
      ),
      '— in the same room as Kai',
    );
    expect(
      say(
        const SameRoomAs(suspectId: 's0', targetId: 's1', negated: true),
        'en',
      ),
      '— not in the same room as Kai',
    );
    expect(
      say(const Seated(suspectId: 's0', negated: true), 'en'),
      '— not sitting on a chair or sofa',
    );
    expect(
      say(
        const InLine(suspectId: 's0', index: 2, isCol: false, negated: false),
        'en',
      ),
      '— in row 3',
    );
    expect(
      say(
        const InLine(suspectId: 's0', index: 0, isCol: true, negated: false),
        'en',
      ),
      '— in column 1',
    );
  });

  test('Russian templates', () {
    expect(
      say(
        const SameRoomAs(suspectId: 's0', targetId: 's1', negated: false),
        'ru',
      ),
      '— в той же комнате, что и Кай',
    );
    expect(
      say(
        const SameRoomAs(suspectId: 's0', targetId: 's1', negated: true),
        'ru',
      ),
      '— не в той же комнате, что и Кай',
    );
    expect(
      say(const Seated(suspectId: 's0', negated: true), 'ru'),
      '— не сидит на стуле или диване',
    );
    expect(
      say(
        const InLine(suspectId: 's0', index: 2, isCol: false, negated: false),
        'ru',
      ),
      '— в строке 3',
    );
    expect(
      say(
        const InLine(suspectId: 's0', index: 0, isCol: true, negated: false),
        'ru',
      ),
      '— в колонке 1',
    );
  });

  test('corner and alone cards render in en and ru (issue 129)', () {
    const corner = InCorner(suspectId: 's0', negated: false);
    const cornerNot = InCorner(suspectId: 's0', negated: true);
    const alone = AloneInRoom(suspectId: 's0', negated: false);
    const aloneNot = AloneInRoom(suspectId: 's0', negated: true);
    expect(say(corner, 'en'), '— in a corner of the room');
    expect(say(cornerNot, 'en'), '— not in a corner of the room');
    expect(say(alone, 'en'), '— alone in the room');
    expect(say(aloneNot, 'en'), '— not alone in the room');
    expect(say(corner, 'ru'), '— в углу комнаты');
    expect(say(cornerNot, 'ru'), '— не в углу комнаты');
    expect(say(alone, 'ru'), '— один в комнате');
    expect(say(aloneNot, 'ru'), '— не один в комнате');
  });

  test('forms that never ship are rejected', () {
    expect(
      () => say(const Seated(suspectId: 's0', negated: false), 'en'),
      throwsArgumentError,
    );
    expect(
      () => say(
        const InLine(suspectId: 's0', index: 0, isCol: false, negated: true),
        'en',
      ),
      throwsArgumentError,
    );
  });
}
