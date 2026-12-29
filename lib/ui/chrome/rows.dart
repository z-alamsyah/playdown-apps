// List rows: sheet rows (.row with icon / radio / check, .row.sel,
// .row.danger), filter checkbox rows (P2), settings rows (.srow) and the
// tablet settings navigation item (.navitem).
//
// Owner: chrome components agent.

import 'package:material_ui/material_ui.dart';

import '../../app/icons.dart';
import '../../app/theme/tokens.dart';
import '../../data/models.dart';
import 'common.dart';
import 'controls.dart';

/// `.row .ic`: 40px round icon holder (--highest, muted icon). Selected
/// rows use --pc / --on-pc; danger rows #3a1416 / --danger.
class PdRowIcon extends StatelessWidget {
  const PdRowIcon(this.icon, {super.key, this.selected = false, this.danger = false, this.color});

  final IconData icon;
  final bool selected;
  final bool danger;

  /// Overrides the icon colour.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final bg = danger ? PdColors.dangerC : (selected ? PdColors.pc : PdColors.highest);
    final fg = color ?? (danger ? PdColors.danger : (selected ? PdColors.onPc : PdColors.muted));
    return Container(
      width: PdSize.rowIcon,
      height: PdSize.rowIcon,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
      child: Icon(icon, size: 20, color: fg),
    );
  }
}

/// `.row .chk`: the "✓" text glyph (18px, --primary) at the end of the
/// selected row. Drawn as a thin stroke because Material's check icon is
/// heavier and wider than the mockup's glyph.
class PdRowCheckMark extends StatelessWidget {
  const PdRowCheckMark({super.key});

  @override
  Widget build(BuildContext context) =>
      const SizedBox(width: 15, height: 20, child: CustomPaint(painter: _CheckPainter()));
}

class _CheckPainter extends CustomPainter {
  const _CheckPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Path()
      ..moveTo(1.9, 10.5)
      ..lineTo(6.1, 15.8)
      ..lineTo(13.7, 4.4);
    canvas.drawPath(
      p,
      Paint()
        ..color = PdColors.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.7
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_CheckPainter old) => false;
}

/// `.row`: sheet / dialog row. Padding `9px 24px`, gap 14, 15px title and
/// 12.5px muted subtitle lines (`.rs`).
///
/// Leading: [icon] (builds a [PdRowIcon] that follows [selected] / [danger])
/// or any [leading] widget ([PdRadio], [PdCheckbox]).
class PdRow extends StatelessWidget {
  const PdRow({
    super.key,
    required this.title,
    this.subtitles = const [],
    this.icon,
    this.leading,
    this.trailing,
    this.selected = false,
    this.danger = false,
    this.monoSubtitle = false,
    this.wrapSubtitle = false,
    this.titleColor,
    this.subtitleColor,
    this.titleWeight = FontWeight.w400,
    this.titleSuffix,
    this.padding = const EdgeInsets.symmetric(horizontal: PdSpace.s24, vertical: PdSpace.s9),
    this.opacity = 1,
    this.onTap,
  });

  final String title;

  /// `.rs` lines under the title.
  final List<String> subtitles;
  final IconData? icon;
  final Widget? leading;
  final Widget? trailing;

  /// `.row.sel`: --sc background.
  final bool selected;

  /// `.row.danger`: --danger text and a red icon holder.
  final bool danger;

  /// `.rs.mono` (paths).
  final bool monoSubtitle;

  /// `white-space: normal` subtitles (P4c).
  final bool wrapSubtitle;
  final Color? titleColor;
  final Color? subtitleColor;

  /// 500 for computer rows in P2.
  final FontWeight titleWeight;

  /// Small widget right after the title (P2 "offline").
  final Widget? titleSuffix;
  final EdgeInsetsGeometry padding;
  final double opacity;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tColor = titleColor ?? (danger ? PdColors.danger : PdColors.text);
    var sub = PdText.rowSub;
    if (monoSubtitle) {
      sub = sub.copyWith(
          fontFamily: PdFonts.mono, fontFamilyFallback: PdFonts.monoFallback, height: pdMonoLineHeight);
    }
    if (subtitleColor != null) sub = sub.copyWith(color: subtitleColor);
    final titleText = Text(title,
        style: PdText.row.copyWith(color: tColor, fontWeight: titleWeight),
        maxLines: 1,
        overflow: TextOverflow.ellipsis);
    Widget row = Container(
      color: selected ? PdColors.sc : null,
      padding: padding,
      child: Row(
        children: [
          if (icon != null) ...[
            PdRowIcon(icon!, selected: selected, danger: danger),
            const SizedBox(width: PdSpace.s14),
          ],
          if (leading != null) ...[leading!, const SizedBox(width: PdSpace.s14)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (titleSuffix == null)
                  titleText
                else
                  Row(children: [
                    Flexible(child: titleText),
                    const SizedBox(width: 4),
                    titleSuffix!,
                  ]),
                for (final s in subtitles)
                  Padding(
                    padding: const EdgeInsets.only(top: PdSpace.s2),
                    child: Text(s,
                        style: sub,
                        maxLines: wrapSubtitle ? null : 1,
                        softWrap: wrapSubtitle,
                        overflow: wrapSubtitle ? null : TextOverflow.ellipsis),
                  ),
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: PdSpace.s14), trailing!],
        ],
      ),
    );
    if (onTap != null) {
      row = GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: row);
    }
    return opacity < 1 ? Opacity(opacity: opacity, child: row) : row;
  }
}

/// Expand state of a [PdCheckRow] chevron.
enum PdExpand { none, expanded, collapsed }

/// P2 filter tree row: checkbox + name (+ mono path · count), with a status
/// dot and an expand chevron on computer rows.
///
///   PdCheckRow(checked: true, title: 'MacBook Kerja', computer: true,
///              dot: Dot.ok, expand: PdExpand.expanded)
///   PdCheckRow(checked: true, title: 'web-app', subtitle: '~/work/web-app',
///              count: 4, indent: true)
class PdCheckRow extends StatelessWidget {
  const PdCheckRow({
    super.key,
    required this.checked,
    required this.title,
    this.subtitle,
    this.count,
    this.computer = false,
    this.dot,
    this.expand = PdExpand.none,
    this.note,
    this.dimmed = false,
    this.indent = false,
    this.padding,
    this.onChanged,
    this.onExpand,
    this.onTap,
  });

  final bool checked;
  final String title;

  /// Mono path under a folder name.
  final String? subtitle;

  /// Session count appended to the subtitle (" · 4").
  final int? count;

  /// Computer rows use a 500-weight title.
  final bool computer;
  final Dot? dot;
  final PdExpand expand;

  /// Small muted word after the title ("offline").
  final String? note;

  /// Offline computer (opacity .6).
  final bool dimmed;

  /// Folder rows sit under their computer: left padding 58.
  final bool indent;

  /// Defaults: computer `4px 24px`, folder `4px 24px 4px 58px`.
  final EdgeInsetsGeometry? padding;
  final ValueChanged<bool>? onChanged;
  final VoidCallback? onExpand;

  /// Tap on the whole row (usually the same toggle as [onChanged]).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final sub = subtitle == null ? null : (count == null ? subtitle! : '$subtitle · $count');
    return PdRow(
      title: title,
      titleWeight: computer ? FontWeight.w500 : FontWeight.w400,
      titleSuffix: note == null
          ? null
          : Text(note!, style: PdText.small),
      subtitles: [?sub],
      monoSubtitle: true,
      leading: PdCheckbox(checked: checked, onChanged: onChanged),
      onTap: onTap,
      opacity: dimmed ? .6 : 1,
      padding: padding ??
          EdgeInsets.fromLTRB(indent ? 58 : PdSpace.s24, PdSpace.s4, PdSpace.s24, PdSpace.s4),
      trailing: (dot == null && expand == PdExpand.none)
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (dot != null) PdDot(dot!),
                if (dot != null && expand != PdExpand.none) const SizedBox(width: PdSpace.s14),
                if (expand != PdExpand.none)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onExpand,
                    child: Icon(expand == PdExpand.expanded ? PdIcons.down : PdIcons.right,
                        size: 20, color: PdColors.muted),
                  ),
              ],
            ),
    );
  }
}

/// Muted 20px chevron at the end of a settings row.
class PdChevron extends StatelessWidget {
  const PdChevron({super.key, this.down = false});

  final bool down;

  @override
  Widget build(BuildContext context) =>
      Icon(down ? PdIcons.down : PdIcons.right, size: 20, color: PdColors.muted);
}

/// `.srow`: settings row. Padding `10px 16px`, min height 56, gap 14,
/// 22px muted leading icon, 15px title, 12.5px muted subtitle (line height
/// 1.35), trailing [PdSwitch] / [PdChevron] / any widget. [dimmed] = `.dim`.
class PdSettingsRow extends StatelessWidget {
  const PdSettingsRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.trailing,
    this.dimmed = false,
    this.padding = const EdgeInsets.symmetric(horizontal: PdSpace.s16, vertical: PdSpace.s10),
    this.minHeight = PdSize.settingsRowMin,
    this.titleSize = PdFontSize.s15,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? trailing;
  final bool dimmed;
  final EdgeInsetsGeometry padding;
  final double minHeight;

  /// T5 uses 14px.
  final double titleSize;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    Widget row = Container(
      constraints: BoxConstraints(minHeight: minHeight),
      padding: padding,
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 22, color: PdColors.muted),
            const SizedBox(width: PdSpace.s14),
          ],
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: PdText.settingsRow.copyWith(fontSize: titleSize)),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: PdSpace.s2),
                    child: Text(subtitle!, style: PdText.settingsRowSub),
                  ),
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: PdSpace.s14), trailing!],
        ],
      ),
    );
    if (onTap != null) {
      row = GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: row);
    }
    return dimmed ? Opacity(opacity: .45, child: row) : row;
  }
}

/// `.navitem`: tablet settings category (52px pill, margin `2px 12px`).
class PdNavRow extends StatelessWidget {
  const PdNavRow({
    super.key,
    required this.icon,
    required this.label,
    this.trailing,
    this.selected = false,
    this.onTap,
  });

  final IconData icon;
  final String label;

  /// Muted value on the right ("on", "2 of 3").
  final String? trailing;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12, vertical: PdSpace.s2),
      child: PdTap(
        onTap: onTap,
        radius: PdRadius.r26,
        child: Container(
          height: PdSize.navItem,
          padding: const EdgeInsets.symmetric(horizontal: PdSpace.s16),
          decoration: BoxDecoration(
            color: selected ? PdColors.sc : null,
            borderRadius: BorderRadius.circular(PdRadius.r26),
          ),
          child: Row(
            children: [
              Icon(icon, size: 22, color: selected ? PdColors.onPc : PdColors.muted),
              const SizedBox(width: PdSpace.s12),
              Expanded(
                child: Text(label,
                    style: PdText.navItem.copyWith(color: selected ? PdColors.onPc : PdColors.text)),
              ),
              if (trailing != null) Text(trailing!, style: PdText.where),
            ],
          ),
        ),
      ),
    );
  }
}
