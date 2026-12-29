// Settings extras and one-off pieces: theme tiles (.themes, .th, .pv2),
// warn note (.note2), "notifications are off" card (.offcard), app logo
// (.logo).
//
// Owner: chrome components agent.

import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';

/// Colours of a `.th .pv2` theme preview.
class PdThemePreview {
  const PdThemePreview({
    required this.background,
    required this.accent,
    required this.line,
    this.backgroundRight,
    this.border,
  });

  /// Left half when [backgroundRight] is set (Auto = light | dark).
  final Color background;
  final Color? backgroundRight;

  /// First bar (60% wide) and second bar (80% wide).
  final Color accent;
  final Color line;

  /// Light preview has a 1px #d0d7de border.
  final Color? border;
}

/// `.th`: theme option tile (radius 14, 2px border, --primary when
/// selected) with a preview and a label.
class PdThemeTile extends StatelessWidget {
  const PdThemeTile({
    super.key,
    required this.label,
    required this.preview,
    this.selected = false,
    this.onTap,
  });

  final String label;
  final PdThemePreview preview;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = preview;
    // One choice of a group with its selected state for accessibility.
    return Semantics(
      container: true,
      button: true,
      inMutuallyExclusiveGroup: true,
      selected: selected,
      enabled: onTap != null,
      child: _tile(p),
    );
  }

  Widget _tile(PdThemePreview p) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(PdSpace.s8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(PdRadius.r14),
          border: Border.all(color: selected ? PdColors.primary : PdColors.border, width: 2),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          // `.pv2` is a block: the preview fills the tile.
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 46,
              padding: const EdgeInsets.all(PdSpace.s6),
              decoration: BoxDecoration(
                color: p.backgroundRight == null ? p.background : null,
                gradient: p.backgroundRight == null
                    ? null
                    : LinearGradient(
                        colors: [p.background, p.background, p.backgroundRight!, p.backgroundRight!],
                        stops: const [0, .5, .5, 1],
                      ),
                borderRadius: BorderRadius.circular(PdRadius.r8),
                border: p.border == null ? null : Border.all(color: p.border!),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _bar(p.accent, .6),
                  const SizedBox(height: PdSpace.s4),
                  _bar(p.line, .8),
                ],
              ),
            ),
            const SizedBox(height: PdSpace.s6),
            Text(label,
                textAlign: TextAlign.center,
                style: PdText.where.copyWith(color: selected ? PdColors.onPc : PdColors.text)),
          ],
        ),
      ),
    );
  }

  Widget _bar(Color c, double w) => FractionallySizedBox(
        widthFactor: w,
        child: Container(
          height: 6,
          decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(PdRadius.r3)),
        ),
      );
}

/// `.themes`: equal theme tiles, gap 10, padding `4px 16px 8px`.
class PdThemePicker extends StatelessWidget {
  const PdThemePicker({
    super.key,
    required this.tiles,
    this.padding = const EdgeInsets.fromLTRB(PdSpace.s16, PdSpace.s4, PdSpace.s16, PdSpace.s8),
  });

  final List<PdThemeTile> tiles;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Padding(
        padding: padding,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < tiles.length; i++) ...[
              if (i > 0) const SizedBox(width: PdSpace.s10),
              Expanded(child: tiles[i]),
            ],
          ],
        ),
      );
}

/// `.note2`: --warn-c note (radius 12, 13px, line height 1.45). Pass rich
/// [spans] for a coloured link inside.
class PdNoteCard extends StatelessWidget {
  const PdNoteCard({
    super.key,
    this.text,
    this.spans,
    this.margin = const EdgeInsets.fromLTRB(PdSpace.s16, PdSpace.s4, PdSpace.s16, PdSpace.s6),
  });

  final String? text;
  final List<InlineSpan>? spans;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final style = PdText.body.copyWith(fontSize: PdFontSize.s13, height: PdLineHeight.note2);
    return Container(
      width: double.infinity,
      margin: margin,
      padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12, vertical: PdSpace.s10),
      decoration: BoxDecoration(
        color: PdColors.warnC,
        borderRadius: BorderRadius.circular(PdRadius.r12),
      ),
      child: Text.rich(TextSpan(style: style, text: text, children: spans), style: style),
    );
  }
}

/// `.offcard`: --warn-c card with a leading icon, bold title + body and a
/// trailing action (P9 "Notifications are off" + Turn on).
class PdOffCard extends StatelessWidget {
  const PdOffCard({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.action,
    this.margin = const EdgeInsets.fromLTRB(PdSpace.s16, PdSpace.s4, PdSpace.s16, PdSpace.s6),
  });

  final IconData icon;
  final String title;
  final String body;

  /// Usually `PdButton.fill('Turn on', size: PdButtonSize.small)`.
  final Widget? action;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      padding: const EdgeInsets.symmetric(horizontal: PdSpace.s14, vertical: PdSpace.s12),
      decoration: BoxDecoration(
        color: PdColors.warnC,
        borderRadius: BorderRadius.circular(PdRadius.r16),
      ),
      child: Row(
        children: [
          Icon(icon, size: 24, color: PdColors.warn),
          const SizedBox(width: PdSpace.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: PdText.body.copyWith(
                        fontSize: PdFontSize.s14_5,
                        fontWeight: FontWeight.w500,
                        height: PdLineHeight.preview)),
                const SizedBox(height: PdSpace.s2),
                Text(body,
                    style: PdText.body
                        .copyWith(fontSize: PdFontSize.s13_5, height: PdLineHeight.preview)),
              ],
            ),
          ),
          if (action != null) ...[const SizedBox(width: PdSpace.s12), action!],
        ],
      ),
    );
  }
}

/// `.logo`: 84px rounded square with the blue gradient and a letter.
class PdLogo extends StatelessWidget {
  const PdLogo({super.key, required this.letter, this.size = PdSize.logo});

  final String letter;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(PdRadius.r26 * size / PdSize.logo),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [PdColors.logoStart, PdColors.logoEnd],
          ),
        ),
        child: Text(letter,
            style: PdText.body.copyWith(
                fontSize: PdFontSize.s40 * size / PdSize.logo,
                fontWeight: FontWeight.w700,
                color: PdColors.onBadge)),
      );
}
