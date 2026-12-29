// Local editor code view for T3b. Same look as the chrome PdCodeView, with
// three fixes needed to line up with the reference (see the report for the
// shared change request):
//  - every row is exactly 12.5 × 1.65 = 20.625px (Flutter rounds the text
//    line to 21, so ten lines drift 4px);
//  - find marks (`.fm` background, `.fm2` outline) take no layout space, like
//    a CSS background / outline, so the row does not grow;
//  - the note (`.note` inside `.code`) gets `.code div { padding: 0 12px }`,
//    which wins over `.note`'s own padding in the mockup CSS.
// Owner: tablet_b screen builder.

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../data/models.dart';
import '../../../ui/chrome/chrome.dart' show PdTerminalView, pdTokenColor;

const double _codeLine = 12.5 * 1.65;

class CodeLines extends StatelessWidget {
  const CodeLines({super.key, required this.lines, this.onLineTap});

  final List<CodeLine> lines;
  final ValueChanged<int>? onLineTap;

  @override
  Widget build(BuildContext context) {
    final style = PdText.code.copyWith(color: PdColors.text, fontSize: PdFontSize.s12_5);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: PdSpace.s8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < lines.length; i++) ...[
            _Row(line: lines[i], style: style, onTap: onLineTap == null ? null : () => onLineTap!(i)),
            if (lines[i].note != null) _Note(label: lines[i].note!.$1, text: lines[i].note!.$2),
          ],
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.line, required this.style, this.onTap});

  final CodeLine line;
  final TextStyle style;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final (Color? bg, Color? edge) = switch (line.mark) {
      LineMark.gitModified => (null, PdColors.primary),
      LineMark.gitAdded => (null, PdColors.ok),
      LineMark.annotated => (PdColors.annotationBg, PdColors.warn),
      LineMark.highlighted => (PdColors.codeLineHighlight, null),
      LineMark.none => (null, null),
    };
    final natural = style.copyWith(height: null);
    final spans = <InlineSpan>[
      for (final t in line.tokens)
        if (t.find == FindMark.none)
          TextSpan(text: t.text, style: TextStyle(color: pdTokenColor(t.kind, style.color!)))
        else
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: Container(
              decoration: t.find == FindMark.match
                  ? BoxDecoration(color: PdColors.findMatchBg, borderRadius: BorderRadius.circular(PdRadius.r2))
                  : null,
              foregroundDecoration: t.find == FindMark.current
                  ? BoxDecoration(
                      border: Border.all(color: PdColors.warn),
                      borderRadius: BorderRadius.circular(PdRadius.r2),
                    )
                  : null,
              child: Text(t.text, style: natural.copyWith(color: pdTokenColor(t.kind, style.color!))),
            ),
          ),
    ];
    Widget row = Container(
      height: _codeLine,
      decoration: BoxDecoration(color: bg),
      foregroundDecoration:
          edge == null ? null : BoxDecoration(border: Border(left: BorderSide(color: edge, width: 3))),
      padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12),
      child: Row(
        children: [
          SizedBox(
            width: 28,
            child: Text(line.number?.toString() ?? '',
                textAlign: TextAlign.right, style: style.copyWith(color: PdColors.faint)),
          ),
          const SizedBox(width: PdSpace.s12),
          Expanded(
            child: Text.rich(
              TextSpan(style: style, children: spans),
              style: style,
              softWrap: false,
              overflow: TextOverflow.clip,
              maxLines: 1,
            ),
          ),
        ],
      ),
    );
    if (onTap != null) row = GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: row);
    return row;
  }
}

/// `.note`: --warn-c, radius 10, 13px / 1.4 UI font, bold --warn label,
/// margin `2px 14px 6px 52px`, padding `0 12px`.
class _Note extends StatelessWidget {
  const _Note({required this.label, required this.text});

  final String label;
  final String text;

  @override
  Widget build(BuildContext context) {
    final base = PdText.body.copyWith(fontSize: PdFontSize.s13, height: PdLineHeight.preview);
    return Container(
      margin: const EdgeInsets.fromLTRB(52, 2, 14, 6),
      padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12),
      height: 13 * PdLineHeight.preview,
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(color: PdColors.warnC, borderRadius: BorderRadius.circular(PdRadius.r10)),
      child: Text.rich(
        TextSpan(style: base, children: [
          TextSpan(text: label, style: const TextStyle(color: PdColors.warn, fontWeight: FontWeight.w600)),
          const WidgetSpan(child: SizedBox(width: PdSpace.s6)),
          TextSpan(text: text),
        ]),
        style: base,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.clip,
      ),
    );
  }
}

/// Terminal output (T4) with exact 20.625px rows (PdTerminalView rounds each
/// line to 21px).
class TerminalLines extends StatelessWidget {
  const TerminalLines({super.key, required this.lines});

  final List<TermLine> lines;

  @override
  Widget build(BuildContext context) {
    final style = PdText.code.copyWith(color: PdColors.terminalText);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: PdSpace.s8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final l in lines)
            Container(
              height: _codeLine,
              padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12),
              alignment: Alignment.centerLeft,
              child: Text.rich(
                TextSpan(style: style, children: [
                  for (final s in l.spans) TextSpan(text: s.$1, style: TextStyle(color: PdTerminalView.roleColor(s.$2))),
                ]),
                style: style,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.clip,
              ),
            ),
        ],
      ),
    );
  }
}
