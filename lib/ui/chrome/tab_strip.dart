// Tablet mixed tab strip: session tabs (rounded-square icon: chat on blue
// for agents, terminal on grey for terminals, + status dot) and file tabs
// (coloured extension label + mono name). Every tab has ✕; unsaved files
// show ● instead. Active tab = underline. Long-press and drag to reorder
// (blue drop line shows where it lands), or into another strip / pane
// ([PdTabDrag]).
//
// Mockup CSS: .stabs, .stab, .stab.on, .stab .x, .x.dirty, .stab.fil, .sic,
// .sic.term, .sic i, .ext.*, .dropline, .stab.drag, .vsep, .stabs .more,
// .stabs .ib.
// Owner: chrome components agent.

import 'package:material_ui/material_ui.dart';

import '../../app/icons.dart';
import '../../app/theme/tokens.dart';
import '../../data/models.dart';
import 'common.dart';

/// `.sic`: 24px rounded-square session icon (agent: chat on --pc;
/// terminal: term on --highest) with a 10px status dot at the corner.
class PdSessionIcon extends StatelessWidget {
  const PdSessionIcon({super.key, required this.kind, this.dot, this.ringColor = PdColors.bg, this.color});

  /// The computer's colour (Desk) instead of the kind's.
  final Color? color;
  final SessionKind kind;
  final Dot? dot;

  /// Border of the dot: the surface behind the strip.
  final Color ringColor;

  @override
  Widget build(BuildContext context) {
    final term = kind == SessionKind.terminal;
    return SizedBox(
      width: PdSize.sessionIcon,
      height: PdSize.sessionIcon,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: PdSize.sessionIcon,
            height: PdSize.sessionIcon,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color != null
                  ? Color.alphaBlend(color!.withValues(alpha: .38), PdColors.bg)
                  : (term ? PdColors.highest : PdColors.pc),
              borderRadius: BorderRadius.circular(PdRadius.r8),
            ),
            child: Icon(term ? PdIcons.term : PdIcons.chat,
                size: 14, color: term || color != null ? PdColors.text : PdColors.onPc),
          ),
          if (dot != null)
            Positioned(
              right: -3,
              bottom: -3,
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: pdDotColor(dot!),
                  shape: BoxShape.circle,
                  border: Border.all(color: ringColor, width: 2),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// `.ext`: coloured file-type label ("TS", "MD", "JSON").
class PdExtLabel extends StatelessWidget {
  const PdExtLabel(this.ext, {super.key});

  final String ext;

  static (Color, Color) colors(String ext) => switch (ext.toUpperCase()) {
        'TS' || 'TSX' || 'JS' || 'JSX' => (PdColors.extTs, PdColors.extTsBg),
        'JSON' || 'YAML' || 'YML' || 'TOML' => (PdColors.extJson, PdColors.extJsonBg),
        _ => (PdColors.extMd, PdColors.extMdBg),
      };

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = colors(ext);
    return Container(
      padding: const EdgeInsets.all(PdSpace.s4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(PdRadius.r4)),
      child: Text(ext.toUpperCase(), style: PdText.extLabel.copyWith(color: fg)),
    );
  }
}

/// `.dropline`: 3x28 --primary bar where a dragged tab will land.
class PdTabDropLine extends StatelessWidget {
  const PdTabDropLine({super.key});

  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          width: 3,
          height: 28,
          margin: const EdgeInsets.symmetric(horizontal: PdSpace.s2),
          decoration: BoxDecoration(
            color: PdColors.primary,
            borderRadius: BorderRadius.circular(PdRadius.r2),
          ),
        ),
      );
}

/// The tab body: icon / ext label, label, badge and ✕ (or ●). Shared by the
/// strip and the drag ghost.
class _TabContent extends StatelessWidget {
  const _TabContent({required this.tab, required this.active, this.onClose, this.ghost = false});

  final WorkspaceTab tab;
  final bool active;
  final VoidCallback? onClose;
  final bool ghost;

  /// Widest name on a tab; a longer one ends in "…" so the ✕ stays near.
  static const double maxLabel = 160;

  @override
  Widget build(BuildContext context) {
    final color = (active || ghost) ? PdColors.text : PdColors.muted;
    final weight = active ? FontWeight.w500 : FontWeight.w400;
    final isFile = tab.kind == WorkspaceTabKind.file;
    final textStyle = isFile
        ? PdText.fileTabMono.copyWith(color: color, fontWeight: weight)
        : PdText.tabStrip.copyWith(color: color, fontWeight: weight);
    final parts = <Widget>[];
    switch (tab.kind) {
      case WorkspaceTabKind.agent:
      case WorkspaceTabKind.terminal:
        parts.add(PdSessionIcon(
          kind: tab.kind == WorkspaceTabKind.agent ? SessionKind.agent : SessionKind.terminal,
          dot: tab.dot,
          color: tab.color,
        ));
      case WorkspaceTabKind.file:
        parts.add(PdExtLabel(tab.ext ?? ''));
      case WorkspaceTabKind.add:
        return const Icon(PdIcons.plus, size: 15, color: PdColors.muted);
      case WorkspaceTabKind.folderLabel:
        return Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(PdIcons.folder, size: 15, color: PdColors.folderIcon),
          const SizedBox(width: PdSpace.s6),
          Text(tab.label,
              style: PdText.tabStrip.copyWith(color: PdColors.text, fontWeight: FontWeight.w600)),
        ]);
    }
    parts.add(ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: maxLabel),
      child: tab.sub == null
          ? Text(tab.label, style: textStyle, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis)
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tab.label,
                    style: textStyle.copyWith(height: 1.2), maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis),
                Text(tab.sub!,
                    style: PdText.folderTabSub.copyWith(height: 1.2, color: tab.color),
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis),
              ],
            ),
    ));
    if (tab.badge != null) parts.add(PdBadge(tab.badge!));
    parts.add(_CloseButton(active: active && !ghost, dirty: tab.dirty, onTap: onClose));
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < parts.length; i++) ...[
          if (i > 0) const SizedBox(width: PdSpace.s6),
          parts[i],
        ],
      ],
    );
  }
}

/// `.stab .x`: 22px ✕ (active tab: muted on --high); `.x.dirty`: ●.
class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.active, required this.dirty, this.onTap});

  final bool active;
  final bool dirty;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: PdSize.tabClose,
        height: PdSize.tabClose,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: (active && !dirty) ? PdColors.high : null,
          shape: BoxShape.circle,
        ),
        child: dirty
            ? Container(
                width: 9,
                height: 9,
                decoration: const BoxDecoration(color: PdColors.primary, shape: BoxShape.circle),
              )
            : PdCloseGlyph(size: 12, color: active ? PdColors.muted : PdColors.faint),
      ),
    );
  }
}

/// `.stab.drag`: the tab being dragged (--highest, radius 10, 36px, shadow,
/// rotated -2°). Used as drag feedback; screens can also place it
/// statically (T3).
class PdTabDragGhost extends StatelessWidget {
  const PdTabDragGhost({super.key, required this.tab});

  final WorkspaceTab tab;

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: -2 * 3.141592653589793 / 180,
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: PdSpace.s8),
        decoration: BoxDecoration(
          color: PdColors.highest,
          borderRadius: BorderRadius.circular(PdRadius.r10),
          boxShadow: const [BoxShadow(color: PdColors.shadow60, blurRadius: PdShadowBlur.css24, offset: Offset(0, 10))],
        ),
        child: _TabContent(tab: tab, active: false, ghost: true),
      ),
    );
  }
}

/// One `.stab` (44px tall strip cell, padding `0 8px`, underline when
/// active).
class PdWorkspaceTabView extends StatelessWidget {
  const PdWorkspaceTabView({super.key, required this.tab, this.onTap, this.onClose});

  final WorkspaceTab tab;
  final VoidCallback? onTap;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final active = tab.active && tab.kind != WorkspaceTabKind.add;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        height: PdSize.tabStrip,
        child: Stack(
          children: [
            Padding(
              // Content is centred in the 43px above the strip's border.
              padding: const EdgeInsets.only(left: PdSpace.s8, right: PdSpace.s8, bottom: 1),
              child: Center(widthFactor: 1, child: _TabContent(tab: tab, active: active, onClose: onClose)),
            ),
            if (active)
              Positioned(
                left: PdSpace.s8,
                right: PdSpace.s8,
                bottom: 0,
                height: 3,
                child: Container(
                  decoration: BoxDecoration(
                    color: tab.quiet ? PdColors.faint : PdColors.primary,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A tab being dragged: tab [index] of the strip with [stripId].
@immutable
class PdTabDrag {
  const PdTabDrag(this.stripId, this.index);

  final Object stripId;
  final int index;
}

/// `.stabs`: one row of mixed session / file tabs (44px, bottom border,
/// padding `0 6px 0 8px`, gap 2).
///
/// - [onReorder] enables long-press drag; `newIndex` is the slot in the
///   original list (0..length), as in `ReorderableListView`.
/// - [onMoveIn] takes a tab dragged here from another strip (its [stripId]
///   says which), at a slot of this list; [onDragging] tells which tab of
///   this strip is being dragged, null when it was let go.
/// - [dropLineBefore] draws the drop line statically (golden of T3).
/// - [leading] goes before the tabs (T3d: folder label + `.vsep`).
/// - [trailing] goes after a spacer (e.g. `.stabs .ib` buttons, `.more`).
class PdTabStrip extends StatefulWidget {
  const PdTabStrip({
    super.key,
    required this.tabs,
    this.onSelect,
    this.onClose,
    this.onAdd,
    this.onReorder,
    this.stripId,
    this.onMoveIn,
    this.onDragging,
    this.dropLineBefore,
    this.leading = const [],
    this.trailing = const [],
    this.background,
    this.dotRing = PdColors.bg,
  });

  final List<WorkspaceTab> tabs;
  final ValueChanged<int>? onSelect;
  final ValueChanged<int>? onClose;

  /// Tap on a tab of kind [WorkspaceTabKind.add].
  final VoidCallback? onAdd;
  final void Function(int oldIndex, int newIndex)? onReorder;

  /// Names this strip in a [PdTabDrag]; null = tabs only move inside it.
  final Object? stripId;
  final void Function(PdTabDrag tab, int newIndex)? onMoveIn;
  final ValueChanged<int?>? onDragging;
  final int? dropLineBefore;
  final List<Widget> leading;
  final List<Widget> trailing;
  final Color? background;

  /// Colour of the ring around session status dots.
  final Color dotRing;

  @override
  State<PdTabStrip> createState() => _PdTabStripState();
}

class _PdTabStripState extends State<PdTabStrip> {
  final Object _self = Object();
  int? _hoverSlot;

  Object get _id => widget.stripId ?? _self;

  bool _takes(PdTabDrag d) => d.stripId == _id || widget.onMoveIn != null;

  /// Where a tab dropped on tab [i] lands: past it when it comes from its
  /// left, else before it.
  int _slot(PdTabDrag d, int i) => d.stripId == _id && d.index < i ? i + 1 : i;

  void _hover(int? slot) {
    if (slot != _hoverSlot) setState(() => _hoverSlot = slot);
  }

  void _drop(PdTabDrag d, int slot) {
    _hover(null);
    d.stripId == _id ? widget.onReorder?.call(d.index, slot) : widget.onMoveIn!(d, slot);
  }

  void _dragEnded() {
    if (mounted) _hover(null);
    widget.onDragging?.call(null);
  }

  /// The slot after the last real tab (the "+" stays last).
  int get _end => widget.tabs.lastIndexWhere((t) => t.kind != WorkspaceTabKind.add) + 1;

  bool _draggable(WorkspaceTab t) =>
      t.kind != WorkspaceTabKind.add && t.kind != WorkspaceTabKind.folderLabel;

  Widget _tab(int i) {
    final t = widget.tabs[i];
    final view = PdWorkspaceTabView(
      tab: t,
      onTap: t.kind == WorkspaceTabKind.add
          ? widget.onAdd
          : (widget.onSelect == null ? null : () => widget.onSelect!(i)),
      onClose: widget.onClose == null ? null : () => widget.onClose!(i),
    );
    if (widget.onReorder == null || !_draggable(t)) return view;
    final draggable = LongPressDraggable<PdTabDrag>(
      data: PdTabDrag(_id, i),
      feedback: Material(type: MaterialType.transparency, child: PdTabDragGhost(tab: t)),
      childWhenDragging: Opacity(opacity: .35, child: view),
      onDragStarted: () => widget.onDragging?.call(i),
      // Not onDragEnd: it is not called when the tab went away meanwhile.
      onDragCompleted: _dragEnded,
      onDraggableCanceled: (_, _) => _dragEnded(),
      child: view,
    );
    return DragTarget<PdTabDrag>(
      onWillAcceptWithDetails: (d) => _takes(d.data) && !(d.data.stripId == _id && d.data.index == i),
      onMove: (d) => _hover(_slot(d.data, i)),
      onLeave: (_) => _hover(null),
      onAcceptWithDetails: (d) => _drop(d.data, _slot(d.data, i)),
      builder: (context, _, _) => draggable,
    );
  }

  @override
  Widget build(BuildContext context) {
    final drop = _hoverSlot ?? widget.dropLineBefore;
    final cells = <Widget>[];
    for (var i = 0; i <= widget.tabs.length; i++) {
      if (drop == i) cells.add(const PdTabDropLine());
      if (i < widget.tabs.length) {
        cells.add(_tab(i));
        // T3d: the folder label is followed by a `.vsep`.
        if (widget.tabs[i].kind == WorkspaceTabKind.folderLabel) cells.add(const PdVerticalSeparator());
      }
    }
    final row = <Widget>[...widget.leading, ...cells];
    final strip = Container(
      height: PdSize.tabStrip,
      decoration: BoxDecoration(
        color: widget.background,
        border: const Border(bottom: BorderSide(color: PdColors.border)),
      ),
      child: OverflowBox(
        // Let the tab cells keep 44px and paint the underline over the border.
        alignment: Alignment.topLeft,
        maxHeight: PdSize.tabStrip,
        minHeight: PdSize.tabStrip,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(left: PdSpace.s8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < row.length; i++) ...[
                      if (i > 0) const SizedBox(width: PdSpace.s2),
                      row[i],
                    ],
                  ],
                ),
              ),
            ),
            ...widget.trailing,
            const SizedBox(width: PdSpace.s6),
          ],
        ),
      ),
    );
    if (widget.onReorder == null) return strip;
    // The empty part of the strip: after the last tab.
    return DragTarget<PdTabDrag>(
      onWillAcceptWithDetails: (d) => _takes(d.data),
      onMove: (_) => _hover(_end),
      onLeave: (_) => _hover(null),
      onAcceptWithDetails: (d) => _drop(d.data, _end),
      builder: (context, _, _) => strip,
    );
  }
}

/// `.vsep`: 1x28 vertical separator (T3d, between folder label and tabs).
class PdVerticalSeparator extends StatelessWidget {
  const PdVerticalSeparator({super.key});

  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          width: 1,
          height: 28,
          margin: const EdgeInsets.symmetric(horizontal: PdSpace.s6),
          color: PdColors.border,
        ),
      );
}

/// `.stabs .more`: 30px pill with a count of hidden tabs ("+3").
class PdTabsMorePill extends StatelessWidget {
  const PdTabsMorePill(this.label, {super.key, this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: Container(
            height: 30,
            margin: const EdgeInsets.only(left: PdSpace.s4),
            padding: const EdgeInsets.symmetric(horizontal: PdSpace.s8),
            decoration: BoxDecoration(
              color: PdColors.high,
              borderRadius: BorderRadius.circular(15),
            ),
            child: Center(widthFactor: 1, child: Text(label, style: PdText.small)),
          ),
        ),
      );
}
