// Files chrome: breadcrumb, file list rows with git markers (P7c), tree
// rows (file tree, outline, inline new-file input), phone file tabs
// (.ftabs), underline page tabs (.ptabs) and tablet panel headers.
//
// Mockup CSS: .crumbs, .flist .fr, .fr .gs, .gs.u, .tree, .tree div,
// .tree .fo, .tree .gs, .tree .inp, .ftabs .ftab, .ptabs, panel h6.
// Owner: chrome components agent.

import 'package:material_ui/material_ui.dart';

import '../../app/icons.dart';
import '../../app/theme/tokens.dart';
import '../../data/models.dart';
import 'common.dart';

/// `.crumbs`: "web-app › src › chats" (13px muted, last part --text 500,
/// 14px chevrons, gap 4, padding `0 16px 8px`).
class PdBreadcrumb extends StatelessWidget {
  const PdBreadcrumb({
    super.key,
    required this.parts,
    this.onTap,
    this.padding = const EdgeInsets.fromLTRB(PdSpace.s16, 0, PdSpace.s16, PdSpace.s8),
  });

  final List<String> parts;

  /// Tap on part i (go up to that folder).
  final ValueChanged<int>? onTap;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    for (var i = 0; i < parts.length; i++) {
      final last = i == parts.length - 1;
      if (i > 0) {
        children.add(const SizedBox(width: PdSpace.s4));
        children.add(const Icon(PdIcons.right, size: 14, color: PdColors.muted));
        children.add(const SizedBox(width: PdSpace.s4));
      }
      children.add(GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap == null ? null : () => onTap!(i),
        child: Text(parts[i],
            style: last
                ? PdText.crumbs.copyWith(color: PdColors.text, fontWeight: FontWeight.w500)
                : PdText.crumbs),
      ));
    }
    return Padding(padding: padding, child: Row(children: children));
  }
}

/// Git status letter: M (modified, --warn) or U (untracked, --ok).
String? pdGitLetter(GitMark g) => switch (g) {
      GitMark.modified => 'M',
      GitMark.untracked => 'U',
      GitMark.none => null,
    };

Color pdGitColor(GitMark g) => g == GitMark.untracked ? PdColors.ok : PdColors.warn;

/// `.flist .fr`: 52px file row (22px icon, 15px name, 12px muted meta,
/// git letter at the end). Folders use the blue folder icon.
class PdFileRow extends StatelessWidget {
  const PdFileRow({
    super.key,
    required this.name,
    this.isDir = false,
    this.meta,
    this.git = GitMark.none,
    this.onTap,
    this.onLongPress,
  });

  factory PdFileRow.entry(FileEntry e, {Key? key, VoidCallback? onTap, VoidCallback? onLongPress}) =>
      PdFileRow(
        key: key,
        name: e.name,
        isDir: e.isDir,
        meta: e.meta,
        git: e.git,
        onTap: onTap,
        onLongPress: onLongPress,
      );

  final String name;
  final bool isDir;
  final String? meta;
  final GitMark git;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final letter = pdGitLetter(git);
    return PdTap(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        height: PdSize.fileRow,
        padding: const EdgeInsets.symmetric(horizontal: PdSpace.s16),
        child: Row(
          children: [
            Icon(isDir ? PdIcons.folder : PdIcons.file,
                size: 22, color: isDir ? PdColors.folderIcon : PdColors.muted),
            const SizedBox(width: PdSpace.s14),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: PdText.row, maxLines: 1, overflow: TextOverflow.ellipsis),
                  if (meta != null)
                    Padding(
                      padding: const EdgeInsets.only(top: PdSpace.s1),
                      child: Text(meta!, style: PdText.small),
                    ),
                ],
              ),
            ),
            if (letter != null) ...[
              const SizedBox(width: PdSpace.s14),
              Text(letter,
                  style: PdText.small.copyWith(fontWeight: FontWeight.w700, color: pdGitColor(git))),
            ],
          ],
        ),
      ),
    );
  }
}

/// `.tree div`: 38px tree row (radius 19), indented 18px per [depth], 18px
/// icon, 14px label. Trailing: git letter (11.5px bold) or a muted
/// [trailingText] (outline line numbers). [selected] = tonal pill.
/// [editing] = `.tree .inp` (inline name input with a caret).
///
/// Place rows inside a [PdTree] (horizontal padding 8).
class PdTreeRow extends StatelessWidget {
  const PdTreeRow({
    super.key,
    required this.label,
    this.depth = 0,
    this.isDir = false,
    this.icon,
    this.git = GitMark.none,
    this.trailingText,
    this.selected = false,
    this.editing = false,
    this.onTap,
    this.onLongPress,
  });

  final String label;
  final int depth;
  final bool isDir;

  /// Overrides the folder / file icon (outline rows use [PdIcons.list]).
  final IconData? icon;
  final GitMark git;
  final String? trailingText;
  final bool selected;
  final bool editing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final glyph = Icon(icon ?? (isDir ? PdIcons.folder : PdIcons.file),
        size: 18, color: (isDir && icon == null) ? PdColors.folderIcon : PdColors.muted);
    if (editing) {
      return Container(
        height: 34,
        margin: EdgeInsets.fromLTRB(4 + depth * 18.0, 2, 8, 2),
        padding: const EdgeInsets.only(left: PdSpace.s8),
        decoration: BoxDecoration(
          color: PdColors.bg,
          border: Border.all(color: PdColors.primary, width: 2),
          borderRadius: BorderRadius.circular(PdRadius.r8),
        ),
        child: Row(
          children: [
            glyph,
            const SizedBox(width: PdSpace.s8),
            Text(label, style: PdText.tree),
            const SizedBox(width: PdSpace.s8),
            Container(width: 1.5, height: 16, color: PdColors.primary),
          ],
        ),
      );
    }
    final letter = pdGitLetter(git);
    final trailing = letter != null
        ? Text(letter, style: PdText.gitStatus.copyWith(color: pdGitColor(git)))
        : (trailingText != null
            ? Text(trailingText!,
                style: PdText.gitStatus.copyWith(color: PdColors.muted, fontWeight: FontWeight.w400))
            : null);
    return PdTap(
      onTap: onTap,
      onLongPress: onLongPress,
      radius: PdSize.treeRow / 2,
      child: Container(
        height: PdSize.treeRow,
        padding: EdgeInsets.only(left: 10 + depth * 18.0),
        decoration: BoxDecoration(
          color: selected ? PdColors.sc : null,
          borderRadius: BorderRadius.circular(PdSize.treeRow / 2),
        ),
        child: Row(
          children: [
            glyph,
            const SizedBox(width: PdSpace.s8),
            Expanded(
              child: Text(label,
                  style: PdText.tree.copyWith(color: selected ? PdColors.onPc : PdColors.text),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  softWrap: false),
            ),
            if (trailing != null) ...[
              const SizedBox(width: PdSpace.s8),
              trailing,
              const SizedBox(width: PdSpace.s12),
            ],
          ],
        ),
      ),
    );
  }
}

/// `.tree`: column of [PdTreeRow]s with `padding: 0 8px`.
class PdTree extends StatelessWidget {
  const PdTree({super.key, required this.children, this.padding});

  final List<Widget> children;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) => Padding(
        padding: padding ?? const EdgeInsets.symmetric(horizontal: PdSpace.s8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: children,
        ),
      );
}

/// `.ftabs`: phone editor file tabs (38px, right borders, active tab on
/// --elev with a 2px --primary top line). With [onClose] every tab has a ✕
/// and a long name is cut with "…".
class PdFileTabs extends StatelessWidget {
  const PdFileTabs({super.key, required this.labels, required this.selected, this.onSelect, this.onClose});

  final List<String> labels;
  final int selected;
  final ValueChanged<int>? onSelect;
  final ValueChanged<int>? onClose;

  /// Widest name on a tab with a ✕.
  static const double maxLabel = 180;

  Widget _label(int i) {
    final on = i == selected;
    final text = Text(labels[i],
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        style: PdText.fileTab.copyWith(color: on ? PdColors.text : PdColors.muted));
    if (onClose == null) return text;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(constraints: const BoxConstraints(maxWidth: maxLabel), child: text),
        Semantics(
          button: true,
          label: 'Close ${labels[i]}',
          child: GestureDetector(
            key: ValueKey('file-tab-close-$i'),
            behavior: HitTestBehavior.opaque,
            onTap: () => onClose!(i),
            // As tall as the tab and wide enough for a finger.
            child: SizedBox(
              width: 40,
              height: PdSize.fileTab,
              child: Center(child: PdCloseGlyph(size: 13, color: on ? PdColors.text : PdColors.muted)),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: PdColors.border))),
      child: ClipRect(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < labels.length; i++)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onSelect == null ? null : () => onSelect!(i),
                  child: Container(
                    height: PdSize.fileTab,
                    padding: EdgeInsets.only(left: PdSpace.s12, right: onClose == null ? PdSpace.s12 : 0),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: i == selected ? PdColors.elev : null,
                      border: const Border(right: BorderSide(color: PdColors.border)),
                    ),
                    // inset 0 2px --primary: drawn over the box, no layout shift.
                    foregroundDecoration: i == selected
                        ? const BoxDecoration(
                            border: Border(top: BorderSide(color: PdColors.primary, width: 2)))
                        : null,
                    child: _label(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// `.ptabs`: underline page tabs ("Projects / Meters / Sessions"): 46px,
/// 14px medium, active in --primary with a 3px rounded underline inset 22%.
/// Equal widths by default; T5 uses a fixed [tabWidth] of 130.
class PdPageTabs extends StatelessWidget {
  const PdPageTabs({
    super.key,
    required this.labels,
    required this.selected,
    this.onSelect,
    this.tabWidth,
    this.margin = const EdgeInsets.only(bottom: PdSpace.s4),
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int>? onSelect;
  final double? tabWidth;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    Widget tab(int i) {
      final on = i == selected;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onSelect == null ? null : () => onSelect!(i),
        child: SizedBox(
          height: 47,
          child: LayoutBuilder(builder: (context, c) {
            final inset = c.maxWidth * .22;
            return Stack(
              children: [
                Positioned.fill(
                  bottom: 1,
                  child: Center(
                    child: Text(labels[i],
                        style: PdText.button.copyWith(color: on ? PdColors.primary : PdColors.muted)),
                  ),
                ),
                if (on)
                  Positioned(
                    left: inset,
                    right: inset,
                    bottom: 0,
                    height: 3,
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        color: PdColors.primary,
                        borderRadius: BorderRadius.vertical(top: Radius.circular(3)),
                      ),
                    ),
                  ),
              ],
            );
          }),
        ),
      );
    }

    return Padding(
      padding: margin,
      child: Stack(
        children: [
          const Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 1,
            child: ColoredBox(color: PdColors.border),
          ),
          Row(
            children: [
              for (var i = 0; i < labels.length; i++)
                tabWidth == null
                    ? Expanded(child: tab(i))
                    : SizedBox(width: tabWidth, child: tab(i)),
            ],
          ),
        ],
      ),
    );
  }
}

/// Tablet left-panel header (`.side h6`): uppercase 12px bold muted title,
/// letter spacing .6, with 17px action icons on the right (gap 12).
class PdPanelHeader extends StatelessWidget {
  const PdPanelHeader(
    this.title, {
    super.key,
    this.actions = const [],
    this.padding = const EdgeInsets.fromLTRB(PdSpace.s14, PdSpace.s12, PdSpace.s14, PdSpace.s8),
  });

  final String title;

  /// (icon, onTap) pairs.
  final List<(IconData, VoidCallback?)> actions;

  /// T3 file tree uses `12px 10px 8px 14px`.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: Text(title.toUpperCase(),
                style: PdText.panelHeader, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          for (var i = 0; i < actions.length; i++) ...[
            const SizedBox(width: PdSpace.s12),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: actions[i].$2,
              child: Icon(actions[i].$1, size: 17, color: PdColors.muted),
            ),
          ],
        ],
      ),
    );
  }
}
