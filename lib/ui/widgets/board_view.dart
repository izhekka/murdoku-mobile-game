import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:murdoku/core/skins.dart';
import 'package:murdoku/core/theme.dart';
import 'package:murdoku/domain/localized_names.dart';
import 'package:murdoku/domain/models.dart';
import 'package:murdoku/l10n/generated/app_localizations.dart';
import 'package:murdoku/ui/widgets/avatar.dart';
import 'package:murdoku/ui/widgets/board_geometry.dart';
import 'package:murdoku/ui/widgets/board_painters.dart';
import 'package:murdoku/ui/widgets/item_sprite.dart';

// Pure-move split (issue 105): board_geometry.dart (grid-space outline
// tracing and tile insets) and board_painters.dart (skin painters) keep the
// public API on this library unchanged for callers that import board_view.
export 'board_geometry.dart';
export 'board_painters.dart';

/// The mansion map: G×G rooms with suspects, the victim, objects and X marks.
/// Square by construction; scales to any width. All cells are tappable with
/// semantics labels; drags are tracked at board level so sweeping across
/// cells works for the X and erase tools.
class BoardView extends StatefulWidget {
  const BoardView({
    super.key,
    required this.murderCase,
    required this.placed,
    required this.xMarks,
    required this.selectedSuspectId,
    required this.onCellTap,
    required this.onCellDrag,
    this.notes = const <String, Set<Pos>>{},
  });

  final MurderCase murderCase;
  final Map<String, Pos> placed;
  final Set<Pos> xMarks;
  final String? selectedSuspectId;
  final void Function(Pos) onCellTap;
  final void Function(Pos) onCellDrag;

  /// Notes mode: guest id -> cells marked as possible (issue 131).
  final Map<String, Set<Pos>> notes;

  @override
  State<BoardView> createState() => _BoardViewState();
}

class _BoardViewState extends State<BoardView> {
  Pos? _lastDragCell;

  void _fireDrag(Offset local, double cell, int g) {
    final col = (local.dx / cell).floor().clamp(0, g - 1);
    final row = (local.dy / cell).floor().clamp(0, g - 1);
    final p = (row: row, col: col);
    if (p == _lastDragCell) return;
    _lastDragCell = p;
    widget.onCellDrag(p);
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.murderCase.gridSize;
    // Cartoon skins repaint the board as solid room blocks (issue 23); the
    // classic skin keeps its per-cell borders (maybeOf null → classic).
    final tokens = SkinScope.maybeOf(context);
    return AspectRatio(
      aspectRatio: 1,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Square by construction: fit the smaller constraint so a
          // landscape window (wider than tall) shrinks the grid instead of
          // height-clamping the box, which would clip the bottom row and
          // leave its cells untappable.
          final side = math.min(constraints.maxWidth, constraints.maxHeight);
          final cell = side / g;
          final anchors = _roomAnchors(widget.murderCase);
          final scheme = Theme.of(context).colorScheme;

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (details) {
              _lastDragCell = null;
              _fireDrag(details.localPosition, cell, g);
            },
            onPanUpdate: (details) => _fireDrag(details.localPosition, cell, g),
            child: SizedBox(
              key: const Key('board_view'),
              width: side,
              height: side,
              child: Stack(
                children: [
                  // The wall bed (plate + room tiles) under the cells
                  // (issue 23/82/83).
                  ?_fillLayer(tokens, g, side, cell),
                  for (var row = 0; row < g; row++)
                    for (var col = 0; col < g; col++)
                      Positioned(
                        left: col * cell,
                        top: row * cell,
                        width: cell,
                        height: cell,
                        child: _Cell(
                          key: Key('cell_${row}_$col'),
                          murderCase: widget.murderCase,
                          cellSize: cell,
                          pos: (row: row, col: col),
                          placed: widget.placed,
                          xMarks: widget.xMarks,
                          notes: widget.notes,
                          selectedSuspectId: widget.selectedSuspectId,
                          onCellTap: widget.onCellTap,
                        ),
                      ),
                  // The wall pass strokes over the cell content (issue 82).
                  ?_wallLayer(tokens: tokens, g: g, side: side, cell: cell),
                  // Tiny dashed per-cell outlines on the cartoon skins
                  // (issue 138), over the wall pass like the approved
                  // stage-1 mock; classic paints none.
                  ?_dashLayer(tokens: tokens, g: g, side: side, cell: cell),
                  // The room number badges top the stack (issue 90): moving
                  // them out of the guest content keeps every badge above
                  // furniture sprites and wall strokes on every skin; they
                  // are static per case, so there is no repaint churn.
                  for (final anchor in anchors)
                    Positioned(
                      key: Key('room_badge_${anchor.row}_${anchor.col}'),
                      left: anchor.col * cell,
                      top: anchor.row * cell,
                      width: cell,
                      height: cell,
                      child: IgnorePointer(
                        child: _RoomBadge(
                          roomNumber: _roomBadgeNumber(
                            anchors,
                            widget.murderCase,
                            anchor,
                          ),
                          tokens: tokens,
                          scheme: scheme,
                          cartoon: tokens != null && tokens.solidRooms,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// The wall bed under the cells (issue 23/83): `SkinRoomPainter`'s mortar
  /// plate + room-tint tiles; null for the classic skin, which keeps its
  /// per-cell borders.
  Widget? _fillLayer(SkinTokens? tokens, int g, double side, double cell) {
    if (tokens == null || !tokens.solidRooms) return null;
    return Positioned(
      left: 0,
      top: 0,
      width: side,
      height: side,
      child: CustomPaint(
        size: Size(side, side),
        painter: SkinRoomPainter(
          rooms: widget.murderCase.rooms,
          gridSize: g,
          cellSize: cell,
          tints: tokens.roomTints,
          mortarColor: tokens.mortarColor,
          lineWidth: tokens.roomLineWidth,
          radius: tokens.roomRadius,
        ),
      ),
    );
  }

  /// The wall pass strokes over the cell content (issue 82): one continuous
  /// rounded outline per room, clipped to the board so hull walls cut at
  /// the board edge like the mock; null for the classic skin.
  Widget? _wallLayer({
    required SkinTokens? tokens,
    required int g,
    required double side,
    required double cell,
  }) {
    if (tokens == null || !tokens.solidRooms) return null;
    return Positioned(
      left: 0,
      top: 0,
      width: side,
      height: side,
      child: ClipRect(
        // Taps pass through to the cells below the stroke.
        child: IgnorePointer(
          child: CustomPaint(
            size: Size(side, side),
            painter: SkinRoomWallPainter(
              rooms: widget.murderCase.rooms,
              gridSize: g,
              cellSize: cell,
              mortarColor: tokens.mortarColor,
              lineWidth: tokens.roomLineWidth,
              radius: tokens.roomRadius,
            ),
          ),
        ),
      ),
    );
  }

  /// Tiny dashed per-cell outlines on the cartoon skins (issue 138): one
  /// continuous board-level painter, above the wall pass like the approved
  /// stage-1 mock; classic keeps its plain borders and paints none.
  Widget? _dashLayer({
    required SkinTokens? tokens,
    required int g,
    required double side,
    required double cell,
  }) {
    if (tokens == null || !tokens.solidRooms) return null;
    return Positioned(
      left: 0,
      top: 0,
      width: side,
      height: side,
      child: ClipRect(
        // Taps pass through to the cells below the dashes.
        child: IgnorePointer(
          child: CustomPaint(
            size: Size(side, side),
            painter: SkinCellDashPainter(
              gridSize: g,
              cellSize: cell,
              color: tokens.mortarColor,
            ),
          ),
        ),
      ),
    );
  }
}

/// Anchor cell of each room (top-left-most, victim cell excluded): carries
/// the number badge shown in the legend.
Set<Pos> _roomAnchors(MurderCase murderCase) => {
  for (final room in murderCase.rooms)
    ([...room.cells]
          ..sort((a, b) => a.row != b.row ? a.row - b.row : a.col - b.col))
        .firstWhere((cell) => cell != murderCase.victimPos),
};

/// The 1-based room number for a badge anchor cell, null elsewhere.
int? _roomBadgeNumber(Set<Pos> anchors, MurderCase murderCase, Pos pos) =>
    anchors.contains(pos)
    ? murderCase.rooms.indexWhere((r) => r.contains(pos)) + 1
    : null;

/// The suspect sitting at [p], or null when the cell is guest-free.
String? _suspectAt(Map<String, Pos> placed, Pos p) {
  for (final entry in placed.entries) {
    if (entry.value == p) return entry.key;
  }
  return null;
}

/// True when [objectHere] holds furniture a guest may not share.
bool _isBlocking(List<ObjectDef> objectHere) =>
    objectHere.isNotEmpty && !objectHere.first.occupiable;

/// The cell's marked guests in guest-panel order (issue 131): slot n holds
/// the n-th id, so marks never move when others change.
List<String> _markedIds(
  MurderCase murderCase,
  Map<String, Set<Pos>> notes,
  Pos p,
) => [
  for (final s in murderCase.suspects)
    if (notes[s.id]?.contains(p) ?? false) s.id,
];

/// Row-axis occupancy dimming (issue 138: always on — the issue-131
/// Notes-mode suppression is gone).
bool _rowDimmed(Iterable<Pos> occupants, Pos pos) =>
    occupants.any((p) => p.row == pos.row);

/// Column-axis occupancy dimming (issue 138: always on).
bool _colDimmed(Iterable<Pos> occupants, Pos pos) =>
    occupants.any((p) => p.col == pos.col);

/// The cell dim, composed once (issue 138): the occupancy dim or the
/// notes dim — either condition applies the overlay a single time, never
/// double-darkening.
bool _cellDimmed(bool rowBlocked, bool colBlocked, bool hasNotes) =>
    rowBlocked || colBlocked || hasNotes;

/// The cell's Container decoration; null when neither fill nor border apply.
BoxDecoration? _cellDecoration(Color? fill, Border? border) =>
    fill == null && border == null
    ? null
    : BoxDecoration(color: fill, border: border);

/// The notes marks carry a rim picked against THIS cell's effective
/// dimmed fill (issue 138, stage-1 AA evidence): white and the skin ink
/// each miss 3:1 on some tints, but the better-reading one always holds
/// it. Cartoon's Container fill is the semi-transparent overlay, so the
/// effective color blends it over the room tile first. Classic's dimmed
/// fill still carries its 0.55 tint alpha after the overlay blend, so it
/// must composite over the scaffold surface the classic cell actually
/// paints on — picking against the un-composited fill biases the choice
/// toward white on four room tints ([P1], review round #138). A null fill
/// (cartoon victim) never renders marks; ink is the harmless fallback.
Color? _markRimFor({
  required bool hasNotes,
  required bool isVictim,
  required int g,
  required int roomIndex,
  required SkinTokens? tokens,
  required ColorScheme scheme,
  required bool cartoon,
}) {
  if (!hasNotes || isVictim) return null;
  final effectiveDimFill = cartoon
      ? Color.alphaBlend(
          cartoonBlockedOverlay,
          tokens!.roomTints[roomIndex % tokens.roomTints.length],
        )
      : _classicDimmedFill(scheme, g, roomIndex);
  return _markRimColor(effectiveDimFill, tokens, scheme, cartoon);
}

/// The classic dimmed fill composited from first principles — the tint
/// wash over the scaffold surface, then the blocked overlay — mirroring
/// exactly what the cell paints so the rim pick sees the true rendered
/// color ([P1], review round #138). Blending the cell's semi-transparent
/// fill value directly would double-apply its alpha and darken the pick
/// input.
Color _classicDimmedFill(ColorScheme scheme, int g, int roomIndex) {
  final tinted = Color.alphaBlend(
    AppTheme.roomColors(g)[roomIndex].withValues(alpha: 0.55),
    scheme.surface,
  );
  return Color.alphaBlend(classicBlockedOverlay(scheme), tinted);
}

/// The notes-mark rim color (issue 138): white or the skin ink — whichever
/// reads better against this cell's effective dimmed fill. Stage-1 AA
/// evidence: either color alone misses the 3:1 non-text bar on some room
/// tints; the better-reading one always holds it.
Color _markRimColor(
  Color? dimmedFill,
  SkinTokens? tokens,
  ColorScheme scheme,
  bool cartoon,
) {
  const white = Color(0xFFFFFFFF);
  final ink = cartoon ? tokens!.ink : scheme.onSurface;
  if (dimmedFill == null) return ink;
  return _contrastRatio(white, dimmedFill) >= _contrastRatio(ink, dimmedFill)
      ? white
      : ink;
}

/// WCAG relative luminance of an opaque sRGB [color].
double _relativeLuminance(Color color) {
  double linear(double v) =>
      v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * linear(color.r) +
      0.7152 * linear(color.g) +
      0.0722 * linear(color.b);
}

/// The WCAG contrast ratio between two opaque sRGB colors.
double _contrastRatio(Color a, Color b) {
  final la = _relativeLuminance(a);
  final lb = _relativeLuminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

class _Cell extends StatelessWidget {
  const _Cell({
    super.key,
    required this.murderCase,
    required this.cellSize,
    required this.pos,
    required this.placed,
    required this.xMarks,
    required this.notes,
    required this.selectedSuspectId,
    required this.onCellTap,
  });

  final MurderCase murderCase;
  final double cellSize;
  final Pos pos;
  final Map<String, Pos> placed;
  final Set<Pos> xMarks;
  final Map<String, Set<Pos>> notes;
  final String? selectedSuspectId;
  final void Function(Pos) onCellTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final pos = this.pos;
    final g = murderCase.gridSize;

    final roomIndex = murderCase.rooms.indexWhere((r) => r.contains(pos));
    final room = murderCase.rooms[roomIndex];
    final isVictim = pos == murderCase.victimPos;
    final suspectIdHere = _suspectAt(placed, pos);
    final hasX = xMarks.contains(pos);
    final objectHere = murderCase.objects.where((o) => o.pos == pos).toList();
    final markedIds = _markedIds(murderCase, notes, pos);

    final rowBlocked = _rowDimmed(placed.values, pos);
    final colBlocked = _colDimmed(placed.values, pos);

    final tokens = SkinScope.maybeOf(context);
    final cartoon = tokens != null && tokens.solidRooms;

    final scheme = Theme.of(context).colorScheme;
    final hasNotes = markedIds.isNotEmpty;
    final (cellFill, cellBorder) = _cellVisual(
      murderCase: murderCase,
      pos: pos,
      g: g,
      room: room,
      roomIndex: roomIndex,
      isVictim: isVictim,
      rowBlocked: rowBlocked,
      colBlocked: colBlocked,
      hasNotes: hasNotes,
      scheme: scheme,
      tokens: tokens,
      cartoon: cartoon,
    );
    final markRim = _markRimFor(
      hasNotes: hasNotes,
      isVictim: isVictim,
      g: g,
      roomIndex: roomIndex,
      tokens: tokens,
      scheme: scheme,
      cartoon: cartoon,
    );

    var state = isVictim
        ? l10n.stateVictim
        : _cellState(
            l10n,
            murderCase,
            suspectIdHere: suspectIdHere,
            hasX: hasX,
            markedIds: markedIds,
            objectHere: objectHere,
          );
    if (state.isEmpty) state = l10n.stateEmpty;
    final label = l10n.cellSemantics(pos.row, pos.col, room.name, state);

    final spritePad = _spritePad(cartoon, tokens);
    final content = isVictim
        ? _victimContent(
            l10n,
            label,
            scheme,
            tokens,
            cartoon,
            murderCase,
            pos,
            spritePad: spritePad,
            cellSize: cellSize,
          )
        : _guestContent(
            murderCase,
            suspectIdHere: suspectIdHere,
            hasX: hasX,
            markedIds: markedIds,
            objectHere: objectHere,
            selectedSuspectId: selectedSuspectId,
            scheme: scheme,
            tokens: tokens,
            cartoon: cartoon,
            spritePad: spritePad,
            cellSize: cellSize,
            markRim: markRim,
          );

    return Semantics(
      label: label,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onCellTap(pos),
        child: Container(
          key: _cellKey(isVictim),
          decoration: _cellDecoration(cellFill, cellBorder),
          child: content,
        ),
      ),
    );
  }

  /// The victim cell's test key; other cells are keyed by their board
  /// coordinates.
  Key? _cellKey(bool isVictim) => isVictim ? const Key('victim_cell') : null;

  /// The cell's fill (both skins) and border (classic only): cartoon cells
  /// keep only state overlays over the painter's room blocks (issue 23).
  /// Issue 138: notes dim the cell too, composed with the occupancy dim —
  /// either condition applies the overlay once, never double-darkening.
  (Color?, Border?) _cellVisual({
    required MurderCase murderCase,
    required Pos pos,
    required int g,
    required RoomDef room,
    required int roomIndex,
    required bool isVictim,
    required bool rowBlocked,
    required bool colBlocked,
    required bool hasNotes,
    required ColorScheme scheme,
    required SkinTokens? tokens,
    required bool cartoon,
  }) {
    if (cartoon) {
      return (
        _cartoonFill(tokens!, isVictim, rowBlocked, colBlocked, hasNotes),
        null,
      );
    }
    return (
      _classicFill(
        murderCase,
        pos,
        g,
        roomIndex,
        isVictim,
        rowBlocked,
        colBlocked,
        hasNotes,
        scheme,
      ),
      _cellBorder(murderCase, pos, g, room, scheme),
    );
  }

  /// Solid-room overlay fill: the row/column occupancy overlay or the
  /// notes dim (issue 138), applied once; null keeps the cell undecorated
  /// (the painter carries the tint). The victim's fill paints inside the
  /// cell content, inset by the tile insets (issue 90) — never
  /// edge-to-edge over the wall band.
  Color? _cartoonFill(
    SkinTokens tokens,
    bool isVictim,
    bool rowBlocked,
    bool colBlocked,
    bool hasNotes,
  ) {
    if (isVictim) return null;
    if (_cellDimmed(rowBlocked, colBlocked, hasNotes)) {
      return cartoonBlockedOverlay;
    }
    return null;
  }

  /// Classic per-cell fill: room tint, victim fill, occupancy blend. The
  /// victim fill is the issue-102 pair (light: the scheme error — the
  /// chalk sprite reads 5.5:1 vs it vs 1.11:1 against the old container;
  /// dark: the container, unchanged at 8.0:1) — the same mapping
  /// skinTokensFor(classic) carries in [SkinTokens.victimFill].
  Color _classicFill(
    MurderCase murderCase,
    Pos pos,
    int g,
    int roomIndex,
    bool isVictim,
    bool rowBlocked,
    bool colBlocked,
    bool hasNotes,
    ColorScheme scheme,
  ) {
    var fill = AppTheme.roomColors(g)[roomIndex].withValues(alpha: 0.55);
    if (isVictim) {
      fill = scheme.brightness == Brightness.dark
          ? scheme.errorContainer
          : scheme.error;
    }
    if (_cellDimmed(rowBlocked, colBlocked, hasNotes)) {
      fill = Color.alphaBlend(classicBlockedOverlay(scheme), fill);
    }
    return fill;
  }

  /// Room boundary: thicker edge where the neighbor belongs to another room.
  Border _cellBorder(
    MurderCase murderCase,
    Pos pos,
    int g,
    RoomDef room,
    ColorScheme scheme,
  ) {
    const thin = 0.5;
    const thick = 2.5;
    final northRoom = _adjacentRoom(murderCase, pos, g, -1, 0);
    final westRoom = _adjacentRoom(murderCase, pos, g, 0, -1);
    final southRoom = _adjacentRoom(murderCase, pos, g, 1, 0);
    final eastRoom = _adjacentRoom(murderCase, pos, g, 0, 1);
    return Border(
      top: BorderSide(
        width: _edgeWidth(northRoom != room.id, thick, thin),
        color: scheme.outline,
      ),
      left: BorderSide(
        width: _edgeWidth(westRoom != room.id, thick, thin),
        color: scheme.outline,
      ),
      right: BorderSide(
        width: _edgeWidth(eastRoom != room.id, thick, thin),
        color: scheme.outline,
      ),
      bottom: BorderSide(
        width: _edgeWidth(southRoom != room.id, thick, thin),
        color: scheme.outline,
      ),
    );
  }

  /// The room across (dRow, dCol), or null off the board edge.
  String? _adjacentRoom(
    MurderCase murderCase,
    Pos pos,
    int g,
    int dRow,
    int dCol,
  ) {
    final row = pos.row + dRow;
    final col = pos.col + dCol;
    final inside = row >= 0 && row < g && col >= 0 && col < g;
    return inside ? roomOf(murderCase.rooms, (row: row, col: col)) : null;
  }

  double _edgeWidth(bool boundary, double thick, double thin) =>
      boundary ? thick : thin;

  /// The cell's semantics state text for a non-victim cell: guest name, or
  /// the notes/furniture/blocked descriptors.
  String _cellState(
    AppLocalizations l10n,
    MurderCase murderCase, {
    required String? suspectIdHere,
    required bool hasX,
    required List<String> markedIds,
    required List<ObjectDef> objectHere,
  }) {
    if (suspectIdHere != null) {
      return murderCase.suspects.firstWhere((s) => s.id == suspectIdHere).name;
    }
    return [
      if (hasX) l10n.stateExcluded,
      ?_marksState(l10n, murderCase, markedIds),
      ?_furnitureState(l10n, murderCase, objectHere),
      if (_isBlocking(objectHere)) l10n.stateBlocked,
    ].join(' · ');
  }

  /// "maybe {names}" for the cell's marked guests; null without marks.
  String? _marksState(
    AppLocalizations l10n,
    MurderCase murderCase,
    List<String> markedIds,
  ) {
    if (markedIds.isEmpty) return null;
    final names = [
      for (final id in markedIds)
        murderCase.suspects.firstWhere((s) => s.id == id).name,
    ];
    return l10n.stateNotes(names.join(', '));
  }

  /// The localized furniture noun when the cell holds an item; null.
  String? _furnitureState(
    AppLocalizations l10n,
    MurderCase murderCase,
    List<ObjectDef> objectHere,
  ) => objectHere.isEmpty
      ? null
      : NameForms.forLocale(
          l10n.localeName,
          murderCase,
        ).objectNom(objectHere.first.kind);

  /// The sprite inset per side: the wall pass plus the mock's 2px gap
  /// (issue 82); classic cells keep today's zero inset.
  double _spritePad(bool cartoon, SkinTokens? tokens) =>
      cartoon ? tokens!.roomLineWidth + 2 : 0;

  /// The victim sprite side: capped at 40, shrunk inside the cell's inner
  /// area (wall pass + 2px per side) on narrow boards (issue 82).
  double _victimSide(bool cartoon, double cellSize, double spritePad) =>
      cartoon ? math.min(40, math.max(0, cellSize - spritePad * 2)) : 40;

  /// The centered furniture sprite's [ItemSprite] size param capped at 28
  /// and shrunk inside the cell's inner area on narrow boards; the rendered
  /// image is 1.35× this (issue 82).
  double _furnitureSize(bool cartoon, double cellSize, double spritePad) =>
      cartoon
      ? math.min(28, math.max(0, (cellSize - spritePad * 2) / 1.35))
      : 28;

  /// The victim cell: striped cartoon backdrop under the chalk-outline
  /// image. The backdrop's flat fill + stripes stop at the tile insets
  /// (issue 90): no victim color paints over the wall band, at any edge.
  Widget _victimContent(
    AppLocalizations l10n,
    String label,
    ColorScheme scheme,
    SkinTokens? tokens,
    bool cartoon,
    MurderCase murderCase,
    Pos pos, {
    required double spritePad,
    required double cellSize,
  }) {
    final (l, t, r, b) = cartoon && tokens != null
        ? roomTileInsets(
            murderCase.rooms,
            murderCase.gridSize,
            pos.row,
            pos.col,
            tokens.roomLineWidth,
          )
        : (0.0, 0.0, 0.0, 0.0);
    return Semantics(
      label: '${l10n.victimLabel}: $label',
      child: Stack(
        children: [
          if (cartoon)
            // Striped victim cell per the cartoon mockups (issue 23),
            // inset by the room tile's wall band (issue 90).
            Positioned(
              left: l,
              top: t,
              right: r,
              bottom: b,
              child: ClipRect(
                child: ColoredBox(
                  color: tokens!.victimFill,
                  child: CustomPaint(
                    painter: SkinVictimStripePainter(
                      color: tokens.victimStripeColor,
                    ),
                  ),
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.all(spritePad),
            child: ClipRect(
              child: Center(
                child: Image.asset(
                  'assets/items/victim.png',
                  width: _victimSide(cartoon, cellSize, spritePad),
                  height: _victimSide(cartoon, cellSize, spritePad),
                  // Chalk outline always beats a letter — the letter is a
                  // last-resort fallback if the asset is missing.
                  errorBuilder: (_, _, _) => Text(
                    'V',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: scheme.onErrorContainer,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// A non-victim cell: furniture underlay and the occupant. The room
  /// number badge is a board-level layer above the walls (issue 90).
  Widget _guestContent(
    MurderCase murderCase, {
    required String? suspectIdHere,
    required bool hasX,
    required List<String> markedIds,
    required List<ObjectDef> objectHere,
    required String? selectedSuspectId,
    required ColorScheme scheme,
    required SkinTokens? tokens,
    required bool cartoon,
    required double spritePad,
    required double cellSize,
    required Color? markRim,
  }) {
    final itemIcon = objectHere.isNotEmpty
        ? objectIcon(objectHere.first.kind)
        : null;
    final suspectIndexHere = suspectIdHere == null
        ? null
        : murderCase.suspects.indexWhere((s) => s.id == suspectIdHere);
    final furnitureSize = _furnitureSize(cartoon, cellSize, spritePad);
    return Stack(
      children: [
        // The item renders centered at full size as the bottom layer
        // (issue 138): the placed avatar or the marks grid draws right on
        // top, and the dimmed cell lets it recede. X-mark cells keep
        // hiding the item (today's behavior, out of the issue's scope).
        if (itemIcon != null && !hasX)
          Padding(
            padding: EdgeInsets.all(spritePad),
            child: ClipRect(
              child: Center(
                child: _furnitureSprite(objectHere.first.kind, furnitureSize),
              ),
            ),
          ),
        // The occupant layer is inset and clipped so sprites never cross
        // the border band (issue 82).
        Padding(
          padding: EdgeInsets.all(spritePad),
          child: ClipRect(
            child: _occupant(
              murderCase,
              suspectIdHere,
              suspectIndexHere,
              hasX,
              markedIds,
              selectedSuspectId,
              scheme,
              tokens,
              cartoon,
              markRim: markRim,
            ),
          ),
        ),
      ],
    );
  }

  /// The cell's main occupant: guest avatar, notes marks, then the static
  /// X/nothing tail. The furniture lives in the bottom layer (issue 138).
  Widget _occupant(
    MurderCase murderCase,
    String? suspectIdHere,
    int? suspectIndexHere,
    bool hasX,
    List<String> markedIds,
    String? selectedSuspectId,
    ColorScheme scheme,
    SkinTokens? tokens,
    bool cartoon, {
    required Color? markRim,
  }) {
    if (suspectIndexHere != null) {
      return Center(
        child: Avatar(
          color: suspectColor(suspectIndexHere),
          selected: suspectIdHere == selectedSuspectId,
          size: 30,
        ),
      );
    }
    if (markedIds.isNotEmpty) {
      return _marksGrid(murderCase, markedIds, rimColor: markRim);
    }
    return _xMark(hasX, scheme, tokens, cartoon);
  }

  /// The X mark, or nothing.
  Widget _xMark(
    bool hasX,
    ColorScheme scheme,
    SkinTokens? tokens,
    bool cartoon,
  ) {
    if (!hasX) return const SizedBox.shrink();
    return Center(
      child: Icon(
        Icons.close,
        color: cartoon ? tokens!.ink : scheme.error,
        size: 22,
      ),
    );
  }

  /// The fixed 3×3 marks grid (issue 131): the slots fill from the
  /// bottom-left (bottom row left to right, then upward) in guest-panel
  /// order so a mark never moves when others change; each slot centers its
  /// avatar at about 80% of the slot side. The parent Padding+ClipRect
  /// already provide the cell's inner inset and clip; the slot side thirds
  /// the LAID-OUT inner box (LayoutBuilder), not the raw cell size —
  /// classic cells inset content by their border, and slot thirds of the
  /// full cell would clip the last column/row.
  Widget _marksGrid(
    MurderCase murderCase,
    List<String> ids, {
    required Color? rimColor,
  }) {
    return LayoutBuilder(
      builder: (context, inner) {
        final slot = inner.maxWidth / 3;
        return SizedBox.expand(
          child: Stack(
            children: [
              for (var n = 0; n < ids.length && n < 9; n++)
                Positioned(
                  left: (n % 3) * slot,
                  bottom: (n ~/ 3) * slot,
                  width: slot,
                  height: slot,
                  child: Center(
                    child: Avatar(
                      color: suspectColor(
                        murderCase.suspects.indexWhere((s) => s.id == ids[n]),
                      ),
                      selected: false,
                      size: slot * 0.8,
                      rimColor: rimColor,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  /// The furniture sprite at full opacity: the ink recolor (issue 100)
  /// gives it its designed contrast, and the blocked row/col overlay
  /// (issue 82/83 fill) carries the blocked-cell signal — the old 0.85
  /// dimming broke the 3:1 bar for the light ink on classic dark
  /// (combined overlay×dimmed pair measured 2.85:1, review round #100).
  Widget _furnitureSprite(ObjectKind kind, double size) =>
      ItemSprite(kind: kind, size: size);
}

/// The room number badge on a board cell's top-right corner; hidden without
/// a number.
class _RoomBadge extends StatelessWidget {
  const _RoomBadge({
    required this.roomNumber,
    required this.tokens,
    required this.scheme,
    required this.cartoon,
  });

  final int? roomNumber;
  final SkinTokens? tokens;
  final ColorScheme scheme;
  final bool cartoon;

  @override
  Widget build(BuildContext context) {
    if (roomNumber == null) return const SizedBox.shrink();
    final size = cartoon ? 20.0 : 16.0;
    return Align(
      alignment: Alignment.topRight,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Container(
          width: size,
          height: size,
          decoration: _badgeDecoration(),
          child: Center(child: Text('$roomNumber', style: _badgeStyle())),
        ),
      ),
    );
  }

  BoxDecoration _badgeDecoration() => BoxDecoration(
    shape: BoxShape.circle,
    color: cartoon ? tokens!.badge.background : scheme.primaryContainer,
    border: Border.all(
      width: 1,
      color: cartoon ? tokens!.badge.ink : scheme.onPrimaryContainer,
    ),
  );

  TextStyle _badgeStyle() => TextStyle(
    fontSize: cartoon ? 11 : 10,
    fontWeight: FontWeight.bold,
    color: cartoon ? tokens!.badge.ink : scheme.onPrimaryContainer,
  );
}
