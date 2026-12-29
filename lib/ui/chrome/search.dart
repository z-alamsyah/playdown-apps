// Search field with the Filter button (.search, .search .fb), filter chips
// (.chips, .chip, .chip.on, .chip .x) and section headers (.sec, .set h5,
// .lbl).
//
// Owner: chrome components agent.

import 'package:material_ui/material_ui.dart';

import '../../app/icons.dart';
import '../../app/theme/tokens.dart';
import '../../data/models.dart';
import 'common.dart';

/// `.search`: 48px pill with a search icon and placeholder. When
/// [controller] is given it becomes an editable field; otherwise it is a
/// tappable placeholder ([onTap]).
class PdSearchField extends StatelessWidget {
  const PdSearchField({
    super.key,
    required this.placeholder,
    this.filter,
    this.controller,
    this.onChanged,
    this.onTap,
    this.margin = const EdgeInsets.fromLTRB(PdSpace.s16, PdSpace.s2, PdSpace.s16, PdSpace.s10),
    this.width,
  });

  final String placeholder;

  /// Trailing filter button (usually a [PdFilterButton]).
  final Widget? filter;
  final TextEditingController? controller;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onTap;

  /// Default `margin: 2px 16px 10px`. T1 uses zero margin and width 340.
  final EdgeInsetsGeometry margin;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final Widget field = controller == null
        ? Text(placeholder, style: PdText.search, maxLines: 1, overflow: TextOverflow.clip)
        : TextField(
            controller: controller,
            onChanged: onChanged,
            style: PdText.search.copyWith(color: PdColors.text),
            cursorColor: PdColors.primary,
            decoration: InputDecoration.collapsed(hintText: placeholder, hintStyle: PdText.search),
          );
    return Container(
      margin: margin,
      width: width,
      height: PdSize.search,
      padding: const EdgeInsets.only(left: PdSpace.s16, right: PdSpace.s6),
      decoration: BoxDecoration(
        color: PdColors.high,
        borderRadius: BorderRadius.circular(PdSize.search / 2),
      ),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: controller == null ? onTap : null,
        child: Row(
          children: [
            const Icon(PdIcons.search, size: 20, color: PdColors.muted),
            const SizedBox(width: PdSpace.s12),
            Expanded(child: field),
            if (filter != null) ...[const SizedBox(width: PdSpace.s12), filter!],
          ],
        ),
      ),
    );
  }
}

/// `.search .fb`: tonal 36px "Filter · 2" button. Pass [count] to append
/// " · N" to [label].
class PdFilterButton extends StatelessWidget {
  const PdFilterButton({super.key, this.label = 'Filter', this.count, this.onPressed});

  final String label;
  final int? count;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final text = count == null ? label : '$label · $count';
    return PdTap(
      onTap: onPressed,
      radius: PdSize.filterButton / 2,
      child: Container(
        height: PdSize.filterButton,
        padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12),
        decoration: BoxDecoration(
          color: PdColors.sc,
          borderRadius: BorderRadius.circular(PdSize.filterButton / 2),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(PdIcons.filter, size: 18, color: PdColors.onPc),
            const SizedBox(width: PdSpace.s6),
            Text(text, style: PdText.filterButton),
          ],
        ),
      ),
    );
  }
}

/// `.chip`: 32px chip, radius 8. [selected] = `.chip.on` (tonal, no border).
/// Leading [icon] (16px) or status [dot]; [onRemove] adds the ✕.
class PdChip extends StatelessWidget {
  const PdChip(
    this.label, {
    super.key,
    this.selected = false,
    this.icon,
    this.dot,
    this.onTap,
    this.onRemove,
    this.dimmed = false,
  });

  final String label;
  final bool selected;
  final IconData? icon;
  final Dot? dot;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;

  /// Offline computer chip (P3b: opacity .5).
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? PdColors.onPc : PdColors.text;
    final chip = PdTap(
      onTap: onTap,
      radius: PdRadius.r8,
      child: Container(
        height: PdSize.chip,
        padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12),
        decoration: BoxDecoration(
          color: selected ? PdColors.sc : null,
          borderRadius: BorderRadius.circular(PdRadius.r8),
          border: Border.all(color: selected ? const Color(0x00000000) : PdColors.outline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: PdSize.chipIcon, color: fg),
              const SizedBox(width: PdSpace.s6),
            ],
            if (dot != null) ...[PdDot(dot!), const SizedBox(width: PdSpace.s6)],
            Text(label, style: PdText.chip.copyWith(color: fg), maxLines: 1, softWrap: false),
            if (onRemove != null) ...[
              const SizedBox(width: PdSpace.s6 + PdSpace.s2),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onRemove,
                child: Opacity(opacity: .8, child: PdCloseGlyph(size: PdFontSize.s13_5, color: fg)),
              ),
            ],
          ],
        ),
      ),
    );
    return dimmed ? Opacity(opacity: .5, child: chip) : chip;
  }
}

/// `.chips`: a row of chips, gap 8, default padding `0 16px 10px`.
/// [wrap] = `.chips.wrap` (wraps to new lines, 8px row gap); otherwise one
/// line clipped at the edge.
class PdChipRow extends StatelessWidget {
  const PdChipRow({
    super.key,
    required this.children,
    this.wrap = false,
    this.padding = const EdgeInsets.fromLTRB(PdSpace.s16, 0, PdSpace.s16, PdSpace.s10),
  });

  final List<Widget> children;
  final bool wrap;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    if (wrap) {
      return Padding(
        padding: padding,
        child: Wrap(spacing: PdSpace.s8, runSpacing: PdSpace.s8, children: children),
      );
    }
    // CSS `overflow-x: auto` clips at the padding edge, so a chip that does
    // not fit runs into the right padding: the padding belongs to the
    // scrolling content, not around the viewport.
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: padding,
      child: Row(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(width: PdSpace.s8),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// `.sec`: list section header ("Needs you 1", "Working 2", "Idle 1  Show").
class PdSectionHeader extends StatelessWidget {
  const PdSectionHeader(
    this.label, {
    super.key,
    this.count,
    this.warn = false,
    this.trailing,
    this.onTrailingTap,
    this.padding = const EdgeInsets.fromLTRB(PdSpace.s6, PdSpace.s14, PdSpace.s6, PdSpace.s8),
  });

  final String label;
  final int? count;

  /// `.sec.warn`: --warn instead of --primary.
  final bool warn;

  /// Right-aligned muted toggle (`.sec .tg`, e.g. "Show").
  final String? trailing;
  final VoidCallback? onTrailingTap;

  /// Default `14px 6px 8px` (inside a 12px-padded list). Tablet uses
  /// left 20; P3c uses left 18.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final style = PdText.section.copyWith(color: warn ? PdColors.warn : PdColors.primary);
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Text(label, style: style),
          if (count != null) ...[
            const SizedBox(width: PdSpace.s8),
            Text('$count', style: PdText.sectionCount),
          ],
          if (trailing != null) ...[
            const Spacer(),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTrailingTap,
              child: Text(trailing!, style: PdText.sectionToggle),
            ),
          ],
        ],
      ),
    );
  }
}

/// `.set h5`: settings group header ("Notifications").
class PdSettingsHeader extends StatelessWidget {
  const PdSettingsHeader(
    this.label, {
    super.key,
    this.padding = const EdgeInsets.fromLTRB(PdSpace.s16, PdSpace.s16, PdSpace.s16, PdSpace.s6),
  });

  final String label;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: padding, child: Text(label, style: PdText.settingsHeader));
}

/// `.lbl`: uppercase muted label inside sheets and dialogs ("STATUS"). An
/// optional right-aligned [action] in --primary (not uppercased, "All").
class PdSheetLabel extends StatelessWidget {
  const PdSheetLabel(
    this.label, {
    super.key,
    this.action,
    this.onAction,
    this.padding = const EdgeInsets.fromLTRB(PdSpace.s24, PdSpace.s12, PdSpace.s24, PdSpace.s8),
  });

  final String label;
  final String? action;
  final VoidCallback? onAction;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: Text(label.toUpperCase(),
                style: PdText.label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          if (action != null)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onAction,
              child: Text(action!, style: PdText.label.copyWith(color: PdColors.primary)),
            ),
        ],
      ),
    );
  }
}
