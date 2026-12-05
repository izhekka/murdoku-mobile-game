import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:murdoku/l10n/generated/app_localizations.dart';
import 'package:murdoku/state/history_controller.dart';
import 'package:murdoku/storage/prefs_repository.dart'
    show GameHistory, HistoryEntry;
import 'package:murdoku/ui/widgets/board_view.dart';
import 'package:murdoku/ui/widgets/item_sprite.dart' show ItemSetScope;
import 'package:murdoku/ui/widgets/suspect_panel.dart';

/// Read-only view of one archived game (issue 135): the map and suspects
/// exactly as they were when the game ended or was left. Nothing here
/// writes to the game controller. The game screen's layout split is
/// duplicated locally — GameScreen is not refactored to share it.
class HistoryGameScreen extends ConsumerWidget {
  const HistoryGameScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entry = _entryOf(context, ref);
    return Scaffold(
      appBar: AppBar(title: Text(_title(context, entry))),
      body: entry == null
          ? Center(child: Text(AppLocalizations.of(context)!.historyEmpty))
          : SafeArea(child: _body(entry)),
    );
  }

  /// The entry the route's `:id` names; null for an unparsable or unknown
  /// id (the screen shows the empty text instead of crashing).
  HistoryEntry? _entryOf(BuildContext context, WidgetRef ref) {
    final id = int.tryParse(
      GoRouterState.of(context).pathParameters['id'] ?? '',
    );
    if (id == null) return null;
    return _findById(ref.read(historyControllerProvider), id);
  }

  /// "date · status"; empty with no entry.
  String _title(BuildContext context, HistoryEntry? entry) {
    if (entry == null) return '';
    final l10n = AppLocalizations.of(context)!;
    final status = entry.finished
        ? l10n.historyFinished
        : l10n.historyNotFinished;
    final date = MaterialLocalizations.of(context)
        .formatMediumDate(DateTime.parse(entry.endedAtUtc).toLocal());
    return '$date · $status';
  }
}

/// The entry with [id], or null when no stored game carries it.
HistoryEntry? _findById(GameHistory history, int id) {
  for (final entries in history.byDifficulty.values) {
    for (final entry in entries) {
      if (entry.id == id) return entry;
    }
  }
  return null;
}

/// The map square with the suspects panel below it in portrait, beside it
/// in landscape (body width 600 or more) — the game screen's split, minus
/// the toolbar.
Widget _body(HistoryEntry entry) {
  final game = entry.game;
  final board = Padding(
    padding: const EdgeInsets.all(8),
    child: BoardView(
      murderCase: game.murderCase,
      placed: game.board.placed,
      xMarks: game.board.xMarks,
      notes: game.board.notes,
      selectedSuspectId: null,
      onCellTap: (_) {},
      onCellDrag: (_) {},
    ),
  );
  // SuspectPanel keeps its default showHeader: true — the header is shown
  // per the issue 135 screen spec.
  final panel = SuspectPanel(
    murderCase: game.murderCase,
    placed: game.board.placed,
    selectedSuspectId: null,
    onSuspectTap: (_) {},
  );
  // The stored case's own item set (issue 137): the archived board renders
  // the art it was played with, whatever the setting says now.
  return ItemSetScope(
    itemSet: game.murderCase.itemSet,
    child: LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 600) {
          return LayoutBuilder(
            builder: (context, slot) {
              final boardSide = math.max(
                0.0,
                math.min(slot.maxHeight, slot.maxWidth - _panelMinWidth),
              );
              return Row(
                children: [
                  SizedBox(
                    width: boardSide,
                    child: Align(alignment: Alignment.topLeft, child: board),
                  ),
                  Expanded(
                    child: SizedBox(height: double.infinity, child: panel),
                  ),
                ],
              );
            },
          );
        }
        return LayoutBuilder(
          builder: (context, slot) {
            final slotHeight = math.max(
              0.0,
              math.min(slot.maxWidth, slot.maxHeight - _panelMinHeight),
            );
            return Column(
              children: [
                SizedBox(
                  height: slotHeight,
                  child: Align(alignment: Alignment.topCenter, child: board),
                ),
                Expanded(child: panel),
              ],
            );
          },
        );
      },
    ),
  );
}

/// The suspect panel's minimum width in the wide branch: the board's
/// square slot is capped to `width − _panelMinWidth` (the game screen's
/// landscape split).
const double _panelMinWidth = 300;

/// The suspect panel's minimum content height in portrait: the board
/// shrinks to fit when the leftover is tighter (the game screen's rule —
/// overflow is never allowed).
const double _panelMinHeight = 72;
