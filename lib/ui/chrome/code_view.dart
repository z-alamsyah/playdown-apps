// Code / editor view: line numbers, syntax colours, git gutter (blue =
// changed, green = added), annotated and highlighted lines, find matches,
// inline notes; plus the editor toolbar, find bar, annotate send bar and a
// terminal output view.
//
// Mockup CSS: .code, .code div, .code i, .code .hl, .kw .str .fn .cm,
// .ga .gm .an .fm .fm2, .note, .etb, .findbar, .finp, .finp.o, .sendbar.
// Owner: chrome components agent.

import 'package:material_ui/material_ui.dart';

import '../../app/icons.dart';
import '../../app/theme/tokens.dart';
import '../../data/models.dart';
import 'buttons.dart';

Color pdTokenColor(CodeTokenKind k, Color plain) => switch (k) {
      CodeTokenKind.keyword => PdColors.codeKeyword,
      CodeTokenKind.string => PdColors.codeString,
      CodeTokenKind.function => PdColors.codeFunction,
      CodeTokenKind.comment => PdColors.codeComment,
      CodeTokenKind.plain => plain,
    };

/// `.code`: monospace 12.5px / 1.65, padding `8px 0`, one row per
/// [CodeLine] (`padding: 0 12px`, 28px right-aligned faint line number +
/// 12px gap). Long lines are clipped unless [wrap].
class PdCodeView extends StatelessWidget {
  const PdCodeView({
    super.key,
    required this.lines,
    this.lineNumbers = true,
    this.wrap = false,
    this.textColor = PdColors.text,
    this.padding = const EdgeInsets.symmetric(vertical: PdSpace.s8),
    this.fontSize = PdFontSize.s12_5,
    this.onLineTap,
  });

  final List<CodeLine> lines;
  final bool lineNumbers;
  final bool wrap;
  final Color textColor;
  final EdgeInsetsGeometry padding;
  final double fontSize;

  /// Tap on a line (Annotate mode).
  final ValueChanged<int>? onLineTap;

  @override
  Widget build(BuildContext context) {
    final style = PdText.code.copyWith(color: textColor, fontSize: fontSize);
    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < lines.length; i++) ...[
            _CodeRow(
              line: lines[i],
              style: style,
              lineNumbers: lineNumbers,
              wrap: wrap,
              onTap: onLineTap == null ? null : () => onLineTap!(i),
            ),
            if (lines[i].note != null) PdCodeNote(label: lines[i].note!.$1, text: lines[i].note!.$2),
          ],
        ],
      ),
    );
  }
}

class _CodeRow extends StatelessWidget {
  const _CodeRow({
    required this.line,
    required this.style,
    required this.lineNumbers,
    required this.wrap,
    this.onTap,
  });

  final CodeLine line;
  final TextStyle style;
  final bool lineNumbers;
  final bool wrap;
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
    final plainStyle = style.copyWith(height: null);
    final spans = <InlineSpan>[
      for (final t in line.tokens)
        if (t.find == FindMark.none)
          TextSpan(text: t.text, style: TextStyle(color: pdTokenColor(t.kind, style.color!)))
        else
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: Container(
              decoration: BoxDecoration(
                color: t.find == FindMark.match ? PdColors.findMatchBg : null,
                border: t.find == FindMark.current ? Border.all(color: PdColors.warn) : null,
                borderRadius: BorderRadius.circular(PdRadius.r2),
              ),
              child: Text(t.text,
                  style: plainStyle.copyWith(color: pdTokenColor(t.kind, style.color!))),
            ),
          ),
    ];
    Widget row = Container(
      decoration: BoxDecoration(
        color: bg,
        border: edge == null ? null : Border(left: BorderSide(color: edge, width: 3)),
      ),
      padding: EdgeInsets.only(left: edge == null ? PdSpace.s12 : PdSpace.s12 - 3, right: PdSpace.s12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (lineNumbers) ...[
            SizedBox(
              width: 28,
              child: Text(line.number?.toString() ?? '',
                  textAlign: TextAlign.right, style: style.copyWith(color: PdColors.faint)),
            ),
            const SizedBox(width: PdSpace.s12),
          ],
          Expanded(
            child: Text.rich(
              TextSpan(style: style, children: spans),
              // Paragraph style too, so empty lines keep the code line height.
              style: style,
              softWrap: wrap,
              overflow: TextOverflow.clip,
              maxLines: wrap ? null : 1,
            ),
          ),
        ],
      ),
    );
    if (onTap != null) row = GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: row);
    return row;
  }
}

/// `.note`: annotation under a code line (--warn-c, radius 10, 13px UI
/// font, bold --warn label), margin `2px 14px 6px 52px`.
class PdCodeNote extends StatelessWidget {
  const PdCodeNote({super.key, required this.label, required this.text});

  final String label;
  final String text;

  @override
  Widget build(BuildContext context) {
    final base = PdText.body.copyWith(fontSize: PdFontSize.s13, height: PdLineHeight.preview);
    return Container(
      margin: const EdgeInsets.fromLTRB(52, 2, 14, 6),
      padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12, vertical: PdSpace.s8),
      decoration: BoxDecoration(
        color: PdColors.warnC,
        borderRadius: BorderRadius.circular(PdRadius.r10),
      ),
      child: Text.rich(style: base, TextSpan(style: base, children: [
        TextSpan(text: label, style: const TextStyle(color: PdColors.warn, fontWeight: FontWeight.w600)),
        const WidgetSpan(child: SizedBox(width: PdSpace.s6)),
        TextSpan(text: text),
      ])),
    );
  }
}

/// Terminal output (T4): mono lines without numbers, colour roles.
class PdTerminalView extends StatelessWidget {
  const PdTerminalView({
    super.key,
    required this.lines,
    this.padding = const EdgeInsets.symmetric(vertical: PdSpace.s8),
  });

  final List<TermLine> lines;
  final EdgeInsetsGeometry padding;

  static Color roleColor(TermRole r) => switch (r) {
        TermRole.ok => PdColors.ok,
        TermRole.danger => PdColors.danger,
        TermRole.faint => PdColors.faint,
        TermRole.plain => PdColors.terminalText,
      };

  @override
  Widget build(BuildContext context) {
    final style = PdText.code.copyWith(color: PdColors.terminalText);
    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final l in lines)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12),
              child: Text.rich(
                style: style,
                TextSpan(style: style, children: [
                  for (final s in l.spans)
                    TextSpan(text: s.$1, style: TextStyle(color: roleColor(s.$2))),
                ]),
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

/// `.etb`: 46px editor toolbar with a bottom border, padding `0 10px`, gap
/// 4. Use [Spacer] for `.sp`.
class PdEditorToolbar extends StatelessWidget {
  const PdEditorToolbar({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: PdSize.editorToolbar,
      padding: const EdgeInsets.symmetric(horizontal: PdSpace.s10),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: PdColors.border))),
      child: Row(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0 && children[i] is! Spacer && children[i - 1] is! Spacer)
              const SizedBox(width: PdSpace.s4),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// `.finp`: 220x32 find input (1.5px --primary border, mono 12.5) or, with
/// [placeholder] style, the outlined replace input (`.finp.o`).
class PdFindField extends StatelessWidget {
  const PdFindField({
    super.key,
    this.text,
    this.hint,
    this.controller,
    this.width = 220,
    this.active = true,
  });

  final String? text;
  final String? hint;
  final TextEditingController? controller;
  final double width;

  /// Active = blue border + mono text; inactive = `.finp.o`.
  final bool active;

  @override
  Widget build(BuildContext context) {
    final textStyle = active
        ? PdText.code.copyWith(height: null)
        : PdText.crumbs.copyWith(color: PdColors.faint);
    final Widget content = controller != null
        ? TextField(
            controller: controller,
            style: textStyle.copyWith(color: PdColors.text),
            cursorColor: PdColors.primary,
            decoration: InputDecoration.collapsed(
                hintText: hint, hintStyle: PdText.crumbs.copyWith(color: PdColors.faint)),
          )
        : Text(text ?? hint ?? '',
            style: text != null ? textStyle : PdText.crumbs.copyWith(color: PdColors.faint),
            maxLines: 1);
    return Container(
      width: width,
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: PdSpace.s10),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        border: Border.all(color: active ? PdColors.primary : PdColors.outline, width: active ? 1.5 : 1),
        borderRadius: BorderRadius.circular(PdRadius.r8),
      ),
      child: content,
    );
  }
}

/// `.findbar`: 46px find + replace bar on --low ("canRead | 2 of 4 | ↑ ↓ |
/// Replace with… | Replace | All").
class PdFindBar extends StatelessWidget {
  const PdFindBar({
    super.key,
    required this.query,
    required this.matchLabel,
    required this.replaceHint,
    required this.replaceLabel,
    required this.replaceAllLabel,
    this.onPrev,
    this.onNext,
    this.onReplace,
    this.onReplaceAll,
  });

  final String query;

  /// "2 of 4".
  final String matchLabel;
  final String replaceHint;
  final String replaceLabel;
  final String replaceAllLabel;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;
  final VoidCallback? onReplace;
  final VoidCallback? onReplaceAll;

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(width: PdSpace.s8);
    return Container(
      height: PdSize.findBar,
      padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12),
      decoration: const BoxDecoration(
        color: PdColors.low,
        border: Border(bottom: BorderSide(color: PdColors.border)),
      ),
      child: Row(
        children: [
          PdFindField(text: query),
          gap,
          Text(matchLabel, style: PdText.crumbs),
          gap,
          _ArrowButton(icon: PdIcons.up, onTap: onPrev),
          gap,
          _ArrowButton(icon: PdIcons.arrowDown, onTap: onNext),
          gap,
          PdFindField(hint: replaceHint, active: false),
          gap,
          PdToolbarButton(label: replaceLabel, onPressed: onReplace),
          gap,
          PdToolbarButton(label: replaceAllLabel, onPressed: onReplaceAll),
        ],
      ),
    );
  }
}

/// `.tb` with `padding: 0 6px` holding an ↑ / ↓ glyph.
class _ArrowButton extends StatelessWidget {
  const _ArrowButton({required this.icon, this.onTap});

  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          height: PdSize.toolbarButton,
          width: 6 + 9 + 6,
          child: Icon(icon, size: 13, color: PdColors.muted),
        ),
      );
}

/// `.sendbar`: floating 52px bar (radius 16, --high, shadow) at the bottom
/// of the editor in Annotate mode: icon, text, spacer, actions.
class PdSendBar extends StatelessWidget {
  const PdSendBar({
    super.key,
    required this.icon,
    required this.label,
    this.iconColor = PdColors.warn,
    this.actions = const [],
  });

  final IconData icon;
  final String label;
  final Color iconColor;

  /// e.g. `PdToolbarButton(label: 'Clear')`, `PdButton.fill('Send to …', size: small)`.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: PdSize.sendBar,
      padding: const EdgeInsets.only(left: PdSpace.s16, right: PdSpace.s8),
      decoration: BoxDecoration(
        color: PdColors.high,
        borderRadius: BorderRadius.circular(PdRadius.r16),
        boxShadow: const [BoxShadow(color: PdColors.shadow50, blurRadius: PdShadowBlur.css22, offset: Offset(0, 8))],
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: iconColor),
          const SizedBox(width: PdSpace.s10),
          Expanded(
            child: Text(label,
                style: PdText.body.copyWith(fontSize: PdFontSize.s13_5),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
          ),
          for (var i = 0; i < actions.length; i++) ...[
            if (i > 0) const SizedBox(width: PdSpace.s10),
            actions[i],
          ],
        ],
      ),
    );
  }
}
