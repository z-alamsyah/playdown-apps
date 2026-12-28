// Tablet chrome: left rail (68px, labelled items, badge, toggled pill),
// folder bar (tonal container tabs + "+") and the resizable split.
//
// Mockup CSS (v5b): .rail, .rail .ri, .ri .pill, .ri .rl, .ri.on, .ri.tg,
// .ri .rb, .rsep, .rsp; .fbar, .fbar .ti, .ptab, .ptab .tx, .ptab .nb;
// .rz, .rz i.
// Owner: chrome components agent.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../../app/icons.dart';
import '../../app/theme/tokens.dart';
import '../../data/models.dart';
import 'common.dart';
import 'fab.dart' show PdCountBadge;

/// `.rail`: 68px column on --low with a right border, padding `8px 0 10px`,
/// 2px gap between children. Children: [PdRailItem], [PdRailSeparator],
/// [PdRailSpacer].
class PdRail extends StatelessWidget {
  const PdRail({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: PdSize.railWidth,
      padding: const EdgeInsets.only(top: PdSpace.s8, bottom: PdSpace.s10),
      decoration: const BoxDecoration(
        color: PdColors.low,
        border: Border(right: BorderSide(color: PdColors.border)),
      ),
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(height: PdSpace.s2),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// `.rsp`: pushes the following rail items to the bottom.
class PdRailSpacer extends StatelessWidget {
  const PdRailSpacer({super.key});

  @override
  Widget build(BuildContext context) => const Spacer();
}

/// Rail items that belong to the item above them, on a tonal ground, then
/// [after] right below. Takes the free height, so what follows stays at the
/// bottom; the group scrolls when it is short.
class PdRailGroup extends StatelessWidget {
  const PdRailGroup({super.key, required this.children, this.after});

  final List<Widget> children;
  final Widget? after;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(
          children: [
            if (children.isNotEmpty) ...[
              Flexible(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(PdRadius.r16),
                  child: ColoredBox(
                    color: PdColors.high,
                    child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: children)),
                  ),
                ),
              ),
              const SizedBox(height: PdSpace.s2),
            ],
            ?after,
          ],
        ),
      );
}

/// `.rsep`: 28x1 divider with 4px vertical margin.
class PdRailSeparator extends StatelessWidget {
  const PdRailSeparator({super.key});

  @override
  Widget build(BuildContext context) => Container(
        width: 28,
        height: 1,
        margin: const EdgeInsets.symmetric(vertical: PdSpace.s4),
        color: PdColors.border,
      );
}

/// `.rail .ri`: 64x52 item with a 44x30 pill (21px icon) and a 10.5px label.
/// [selected] = `.ri.on` (tonal pill), [toggled] = `.ri.tg` (filled
/// --primary pill, --primary label; Split / Hide bar when on).
class PdRailItem extends StatelessWidget {
  const PdRailItem({
    super.key,
    required this.icon,
    required this.label,
    this.selected = false,
    this.toggled = false,
    this.outlined = false,
    this.badge,
    this.quarterTurns = 0,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final bool toggled;

  /// The one of a pair that is chosen, while neither is on screen.
  final bool outlined;

  /// Red count on the pill (Home).
  final int? badge;

  /// Rotate the glyph (the Material split icon needs 1 turn).
  final int quarterTurns;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final pillColor = toggled ? PdColors.primary : (selected ? PdColors.sc : null);
    final iconColor = toggled ? PdColors.onPrimary : (selected ? PdColors.onPc : PdColors.muted);
    final labelColor = toggled ? PdColors.primary : (selected ? PdColors.text : PdColors.muted);
    Widget glyph = Icon(icon, size: PdSize.railIcon, color: iconColor);
    if (quarterTurns != 0) glyph = RotatedBox(quarterTurns: quarterTurns, child: glyph);
    return Semantics(
      button: true,
      selected: selected || toggled,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: PdSize.railItemWidth,
          height: PdSize.railItemHeight,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: PdSize.railPillWidth,
                    height: PdSize.railPillHeight,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: pillColor,
                      border: outlined && pillColor == null ? Border.all(color: PdColors.outline) : null,
                      borderRadius: BorderRadius.circular(PdSize.railPillHeight / 2),
                    ),
                    child: glyph,
                  ),
                  if (badge != null)
                    Positioned(
                      top: -4,
                      right: -2,
                      child: PdCountBadge(badge!, fontSize: PdFontSize.s10),
                    ),
                ],
              ),
              const SizedBox(height: PdSpace.s3),
              Text(label,
                  style: PdText.railLabel.copyWith(color: labelColor),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.visible),
            ],
          ),
        ),
      ),
    );
  }
}

/// One computer on a [PdFolderBar]: the next [count] tabs are its folders.
class PdFolderGroup {
  const PdFolderGroup({
    required this.id,
    required this.name,
    required this.color,
    required this.count,
    this.away = false,
  });

  final String id;
  final String name;
  final Color color;
  final int count;

  /// Not connected: grey.
  final bool away;
}

/// `.fbar`: 54px folder bar on --low with a bottom border. Tabs are
/// [PdFolderTabChip]s, then the "+" button (`.fbar .ti`). Scrolls
/// horizontally when the tabs do not fit.
///
/// With [groups] the tabs stand together per computer, on its colour, behind
/// its name; holding a folder or a name moves it.
class PdFolderBar extends StatelessWidget {
  const PdFolderBar({
    super.key,
    required this.tabs,
    this.onSelect,
    this.onAdd,
    this.onLongPress,
    this.trailing = const [],
    this.groups,
    this.onMoveGroup,
    this.onMoveTab,
  });

  final List<FolderTab> tabs;

  /// Their counts add up to [tabs].
  final List<PdFolderGroup>? groups;
  final void Function(int from, int to)? onMoveGroup;

  /// Within group [PdFolderGroup.id]; positions among its own tabs.
  final void Function(String group, int from, int to)? onMoveTab;
  final ValueChanged<int>? onSelect;
  final VoidCallback? onAdd;
  final ValueChanged<int>? onLongPress;

  /// Extra widgets at the right end (after a spacer).
  final List<Widget> trailing;

  Widget _chip(int i, {Color? color}) => PdFolderTabChip(
        name: tabs[i].folder,
        computer: color == null ? tabs[i].computer : tabs[i].sub ?? tabs[i].computer,
        count: tabs[i].count,
        selected: tabs[i].active,
        color: color,
        onTap: onSelect == null ? null : () => onSelect!(i),
        onLongPress: onLongPress == null ? null : () => onLongPress!(i),
      );

  Widget _add() => PdTap(
        onTap: onAdd,
        radius: PdSize.folderBarButton / 2,
        child: const SizedBox(
          width: PdSize.folderBarButton,
          height: PdSize.folderBarButton,
          child: Icon(PdIcons.plus, size: PdSize.railIcon, color: PdColors.muted),
        ),
      );

  static Widget _lifted(Widget child, int _, Animation<double> _) => Material(
        color: PdColors.highest,
        elevation: 6,
        borderRadius: BorderRadius.circular(PdRadius.r12),
        clipBehavior: Clip.antiAlias,
        child: child,
      );

  Widget _group(PdFolderGroup g, int index, int first) {
    final color = g.away ? PdColors.faint : g.color;
    return Padding(
      key: ValueKey('folder-group-${g.id}'),
      padding: const EdgeInsets.only(right: PdSpace.s6),
      child: Center(
        child: Container(
          height: 48,
          padding: const EdgeInsets.all(PdSpace.s3),
          decoration: BoxDecoration(
            color: Color.alphaBlend(color.withValues(alpha: .10), PdColors.low),
            borderRadius: BorderRadius.circular(PdRadius.r14),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ReorderableDelayedDragStartListener(
                index: index,
                child: Container(
                  height: PdSize.folderTab,
                  color: const Color(0x00000000),
                  padding: const EdgeInsets.symmetric(horizontal: PdSpace.s10),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(PdIcons.pc, size: 17, color: color),
                      Text(g.name,
                          style: PdText.folderTabSub.copyWith(height: 1.2, color: color, fontWeight: FontWeight.w600),
                          maxLines: 1,
                          softWrap: false),
                    ],
                  ),
                ),
              ),
              SizedBox(
                height: PdSize.folderTab,
                child: ReorderableListView.builder(
                  scrollDirection: Axis.horizontal,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  proxyDecorator: _lifted,
                  onReorderStart: (_) => HapticFeedback.selectionClick(),
                  onReorder: (from, to) => onMoveTab?.call(g.id, from, _place(from, to)),
                  itemCount: g.count,
                  itemBuilder: (context, i) => ReorderableDelayedDragStartListener(
                    key: ValueKey('folder-tab-${g.id}-${tabs[first + i].id ?? tabs[first + i].folder}'),
                    index: i,
                    child: _chip(first + i, color: color),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// `onReorder` counts the place with the moved one still in the list.
  static int _place(int from, int to) => to > from ? to - 1 : to;

  Widget _grouped(List<PdFolderGroup> groups) {
    final first = <int>[];
    var n = 0;
    for (final g in groups) {
      first.add(n);
      n += g.count;
    }
    return ReorderableListView.builder(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.only(left: PdSpace.s8, right: PdSpace.s8),
      buildDefaultDragHandles: false,
      proxyDecorator: _lifted,
      onReorderStart: (_) => HapticFeedback.selectionClick(),
      onReorder: (from, to) => onMoveGroup?.call(from, _place(from, to)),
      itemCount: groups.length,
      itemBuilder: (context, i) => _group(groups[i], i, first[i]),
      footer: Center(child: _add()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final groups = this.groups;
    final items = groups != null ? const <Widget>[] : [for (var i = 0; i < tabs.length; i++) _chip(i), _add()];
    return Container(
      height: PdSize.folderBar,
      decoration: const BoxDecoration(
        color: PdColors.low,
        border: Border(bottom: BorderSide(color: PdColors.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: groups != null ? _grouped(groups) : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              // Top 1: Chrome snaps the centred 42px tabs in the 53px row to
              // whole pixels (6px from the top); this does the same.
              padding: const EdgeInsets.fromLTRB(PdSpace.s8, 1, PdSpace.s8, 0),
              child: Row(
                children: [
                  for (var i = 0; i < items.length; i++) ...[
                    if (i > 0) const SizedBox(width: PdSpace.s4),
                    items[i],
                  ],
                ],
              ),
            ),
          ),
          ...trailing,
        ],
      ),
    );
  }
}

/// `.ptab`: folder tab = tonal container (42px, radius 12). Folder icon in
/// #6ca4f8, name (13.5px) over computer (11px faint), yellow needs-you
/// count (`.nb`).
class PdFolderTabChip extends StatelessWidget {
  const PdFolderTabChip({
    super.key,
    required this.name,
    required this.computer,
    this.count,
    this.selected = false,
    this.color,
    this.onTap,
    this.onLongPress,
  });

  final String name;

  /// The second line.
  final String computer;

  /// The computer's colour (grouped bar); null = the design's blue folder.
  final Color? color;
  final int? count;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return PdTap(
      onTap: onTap,
      onLongPress: onLongPress,
      radius: PdRadius.r12,
      child: Container(
        height: PdSize.folderTab,
        padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12),
        decoration: BoxDecoration(
          color: !selected
              ? null
              : color == null
              ? PdColors.highest
              : Color.alphaBlend(color!.withValues(alpha: .24), PdColors.low),
          borderRadius: BorderRadius.circular(PdRadius.r12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(PdIcons.folder, size: 17, color: color ?? PdColors.folderIcon),
            const SizedBox(width: 9),
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name,
                    style: PdText.folderTab
                        .copyWith(height: 1.2, color: selected ? PdColors.text : PdColors.muted),
                    maxLines: 1,
                    softWrap: false),
                Text(computer,
                    style: PdText.folderTabSub.copyWith(height: 1.2, color: color == null ? null : PdColors.muted),
                    maxLines: 1, softWrap: false),
              ],
            ),
            if (count != null) ...[
              const SizedBox(width: 9),
              Container(
                constraints: const BoxConstraints(minWidth: 18),
                height: 18,
                padding: const EdgeInsets.symmetric(horizontal: PdSpace.s5),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: PdColors.warn,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text('$count',
                    style: PdText.railBadge
                        .copyWith(fontSize: PdFontSize.s11, color: PdColors.onWarn, height: 1)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// `.rz`: 12px resize handle (1px --border line, 6x40 grip). Reports the
/// horizontal drag delta.
class PdResizeHandle extends StatelessWidget {
  const PdResizeHandle({super.key, this.onDrag, this.onDragEnd});

  final ValueChanged<double>? onDrag;
  final VoidCallback? onDragEnd;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: onDrag == null ? null : (d) => onDrag!(d.delta.dx),
        onHorizontalDragEnd: onDragEnd == null ? null : (_) => onDragEnd!(),
        child: SizedBox(
          width: PdSize.resizer,
          child: ColoredBox(
            color: PdColors.bg,
            child: Stack(
              alignment: Alignment.center,
              children: [
                const Positioned(
                  left: 5.5,
                  top: 0,
                  bottom: 0,
                  width: 1,
                  child: ColoredBox(color: PdColors.border),
                ),
                Container(
                  width: 6,
                  height: PdSize.resizerGrip,
                  decoration: BoxDecoration(
                    color: PdColors.outline,
                    borderRadius: BorderRadius.circular(PdRadius.r3),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Two panes side by side with a [PdResizeHandle] between them. The start
/// pane's share is [initialFraction] of the width (T3c: flex 1.1 : 1), or a
/// fixed [initialStartWidth] (T3 file tree: 230). Dragging keeps both panes
/// at least [minExtent] wide.
class PdSplitView extends StatefulWidget {
  const PdSplitView({
    super.key,
    required this.start,
    required this.end,
    this.initialFraction = .5,
    this.initialStartWidth,
    this.minExtent = 160,
    this.onChanged,
  });

  final Widget start;
  final Widget end;
  final double initialFraction;
  final double? initialStartWidth;
  final double minExtent;

  /// Called with the new start-pane width after a drag.
  final ValueChanged<double>? onChanged;

  @override
  State<PdSplitView> createState() => _PdSplitViewState();
}

class _PdSplitViewState extends State<PdSplitView> {
  double? _start;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final avail = c.maxWidth - PdSize.resizer;
      final initial = widget.initialStartWidth ?? avail * widget.initialFraction;
      final maxStart = (avail - widget.minExtent).clamp(0.0, avail);
      final minStart = widget.minExtent.clamp(0.0, maxStart);
      final start = (_start ?? initial).clamp(minStart, maxStart);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: start, child: widget.start),
          PdResizeHandle(
            onDrag: (dx) => setState(() => _start = (start + dx).clamp(minStart, maxStart)),
            onDragEnd: () => widget.onChanged?.call(start),
          ),
          Expanded(child: widget.end),
        ],
      );
    });
  }
}
