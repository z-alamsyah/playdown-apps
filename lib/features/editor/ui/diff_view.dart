// Changes (T3b toolbar "Changes", the git diff of this file: HEAD → now) and
// "Compare first" after a save conflict (the computer's text → yours), as
// unified rows: removed lines red, added lines green, unchanged context
// folded beyond 3 lines (desktop: DiffPane / openGitDiff /
// openChangesDiff).
//
// Owner: W4-C (editor).

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../data/line_diff.dart';

class EditorDiffView extends StatelessWidget {
  const EditorDiffView({
    super.key,
    required this.oldText,
    required this.newText,
    required this.emptyText,
    this.header,
    this.fontSize = PdFontSize.s12_5,
    this.bottomPadding = 0,
  });

  final String oldText;
  final String newText;

  /// Shown when nothing differs.
  final String emptyText;

  /// A strip above the rows (Compare first: what is compared, and Close).
  final Widget? header;
  final double fontSize;
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    final rows = diffRows(oldText, newText);
    final style = PdText.code.copyWith(fontSize: fontSize, height: PdLineHeight.code, color: PdColors.text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?header,
        Expanded(
          child: rows.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(PdSpace.s16),
                  child: Text(emptyText, style: PdText.small),
                )
              : ListView.builder(
                  padding: EdgeInsets.only(top: 8, bottom: 8 + bottomPadding),
                  itemCount: rows.length,
                  itemBuilder: (context, i) => _DiffRowView(row: rows[i], style: style),
                ),
        ),
      ],
    );
  }
}

class _DiffRowView extends StatelessWidget {
  const _DiffRowView({required this.row, required this.style});

  final DiffRow row;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    if (row.kind == DiffRowKind.gap) {
      return Container(
        height: style.fontSize! * PdLineHeight.code,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12),
        color: PdColors.low,
        child: Text('⋯ ${row.skipped} unchanged ${row.skipped == 1 ? 'line' : 'lines'}', style: style.copyWith(color: PdColors.faint)),
      );
    }
    final (Color? bg, Color? edge, String sign) = switch (row.kind) {
      DiffRowKind.added => (PdColors.ok.withValues(alpha: .13), PdColors.ok, '+'),
      DiffRowKind.removed => (PdColors.danger.withValues(alpha: .13), PdColors.danger, '−'),
      _ => (null, null, ' '),
    };
    final number = row.newLine ?? row.oldLine;
    return Container(
      constraints: BoxConstraints(minHeight: style.fontSize! * PdLineHeight.code),
      decoration: BoxDecoration(color: bg),
      foregroundDecoration: edge == null ? null : BoxDecoration(border: Border(left: BorderSide(color: edge, width: 3))),
      padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 34,
            child: Text(number?.toString() ?? '', textAlign: TextAlign.right, style: style.copyWith(color: PdColors.faint)),
          ),
          SizedBox(width: 18, child: Text(sign, textAlign: TextAlign.center, style: style.copyWith(color: edge ?? PdColors.faint))),
          Expanded(child: Text(row.text, style: style, softWrap: true)),
        ],
      ),
    );
  }
}
