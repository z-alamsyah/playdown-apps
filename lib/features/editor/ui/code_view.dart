// The editor's code view: line numbers, git gutter edge, find marks, the
// highlighted line, notes under their line (T3b `.note`), word wrap and
// text size from the editor prefs. Lazy (one row built per visible line).
//
// The look is the two mockup code views it replaces, kept pixel for pixel
// at the mockup's 12.5 px without wrap:
//  - phone (P8, `lib/screens/phone_c/widgets/code_lines.dart` PcCodeView):
//    each row snapped to the whole pixel Chrome draws it at ([snapRows]);
//  - tablet (T3b, `lib/screens/tablet_b/widgets/code_lines.dart`
//    CodeLines): rows of exactly 12.5 × 1.65 px, find marks that take no
//    layout space, the note with `.code div` padding.
//
// Owner: W4-C (editor).

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../data/models.dart' show CodeToken, CodeTokenKind, FindMark;
import '../../../ui/chrome/chrome.dart' show pdTokenColor;
import '../data/find.dart';
import '../data/line_diff.dart' show GutterMark;
import '../data/notes.dart';

/// Left edge / background of a line.
enum EdMark { none, modified, added, deleted, annotated, highlighted }

/// One line as drawn.
@immutable
class EdLine {
  const EdLine(this.number, this.tokens, {this.mark = EdMark.none, this.note, this.notes = const []});

  /// From 1 (null = no number, e.g. a blank filler row).
  final int? number;
  final List<CodeToken> tokens;
  final EdMark mark;

  /// The note shown under the line: (label, text). [notes] keeps the real
  /// notes (several may sit on one line; the first is shown, "+N" after it).
  final (String, String)? note;
  final List<EditorNote> notes;
}

/// Builds the drawn lines of a file: tokens from the highlighter, find
/// marks, gutter, notes and the highlighted line.
List<EdLine> buildEdLines({
  required List<List<CodeToken>> tokens,
  Map<int, GutterMark> gutter = const {},
  List<FindMatch> matches = const [],
  int currentMatch = -1,
  List<EditorNote> notes = const [],
  int? highlightLine,
  bool showGutter = true,
}) {
  final byLine = <int, List<(int, int, bool)>>{};
  for (var i = 0; i < matches.length; i++) {
    final m = matches[i];
    (byLine[m.line] ??= []).add((m.start, m.end, i == currentMatch));
  }
  final notesByLine = <int, List<EditorNote>>{};
  for (final n in notes) {
    (notesByLine[n.line] ??= []).add(n);
  }
  return [
    for (var i = 0; i < tokens.length; i++)
      _line(i, tokens[i], byLine[i], gutter[i + 1], notesByLine[i], highlightLine == i + 1, showGutter),
  ];
}

EdLine _line(int i, List<CodeToken> toks, List<(int, int, bool)>? ranges, GutterMark? g, List<EditorNote>? notes,
    bool highlighted, bool showGutter) {
  final marked = ranges == null ? toks : applyFindMarks(toks, ranges);
  EdMark mark = EdMark.none;
  if (showGutter && g != null) {
    mark = switch (g) {
      GutterMark.added => EdMark.added,
      GutterMark.modified => EdMark.modified,
      GutterMark.deleted => EdMark.deleted,
    };
  }
  if (highlighted) mark = EdMark.highlighted;
  (String, String)? note;
  if (notes != null && notes.isNotEmpty) {
    mark = EdMark.annotated;
    final first = notes.first;
    note = (first.label, notes.length == 1 ? first.text : '${first.text}  +${notes.length - 1}');
  }
  return EdLine(i + 1, marked, mark: mark, note: note, notes: notes ?? const []);
}

/// [tokens] split at the [ranges] (start, end, current) of find matches;
/// the pieces inside a range carry [FindMark.match] / [FindMark.current].
List<CodeToken> applyFindMarks(List<CodeToken> tokens, List<(int, int, bool)> ranges) {
  final out = <CodeToken>[];
  var pos = 0;
  for (final t in tokens) {
    final start = pos, end = pos + t.text.length;
    pos = end;
    var cut = start;
    for (final (rs, re, cur) in ranges) {
      if (re <= cut || rs >= end) continue;
      final a = math.max(rs, cut), b = math.min(re, end);
      if (a > cut) out.add(CodeToken(t.text.substring(cut - start, a - start), t.kind));
      out.add(CodeToken(t.text.substring(a - start, b - start), t.kind, cur ? FindMark.current : FindMark.match));
      cut = b;
    }
    if (cut < end) out.add(CodeToken(t.text.substring(cut - start), t.kind));
  }
  return out;
}

/// The code view. Keep a [GlobalKey] to call [EditorCodeViewState.revealIndex].
class EditorCodeView extends StatefulWidget {
  const EditorCodeView({
    super.key,
    required this.lines,
    this.fontSize = PdFontSize.s12_5,
    this.lineNumbers = true,
    this.wrap = false,
    this.snapRows = false,
    this.textColor = PdColors.text,
    this.bottomPadding = 0,
    this.controller,
    this.onLineTap,
    this.onNoteTap,
    this.onTopLine,
    this.initialTopLine = 1,
  });

  final List<EdLine> lines;
  final double fontSize;
  final bool lineNumbers;
  final bool wrap;

  /// Phone: rows land on Chrome's whole-pixel positions (P8 golden).
  final bool snapRows;
  final Color textColor;
  final double bottomPadding;
  final ScrollController? controller;

  /// A tap on line [index] (from 0).
  final ValueChanged<int>? onLineTap;

  /// A tap on the note under line [index].
  final ValueChanged<int>? onNoteTap;

  /// The first line in view changed (from 1).
  final ValueChanged<int>? onTopLine;

  /// The line (from 1) put at the top when the view first shows: switching
  /// Edit ⇄ Annotate swaps the edit field for this view, and the first
  /// visible line stays where it was.
  final int initialTopLine;

  static const double padTop = 8;

  @override
  State<EditorCodeView> createState() => EditorCodeViewState();
}

class EditorCodeViewState extends State<EditorCodeView> {
  ScrollController? _own;
  ScrollController get _scroll => widget.controller ?? (_own ??= ScrollController());
  final _revealKey = GlobalKey();
  int? _revealing;
  int _lastTop = 1;

  double get _pitch => widget.fontSize * PdLineHeight.code;
  double get _noteHeight => 13 * PdLineHeight.preview + 8;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    final top = widget.initialTopLine;
    if (top > 1) {
      _lastTop = top;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showTopLine(top);
      });
    }
  }

  @override
  void didUpdateWidget(EditorCodeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      (oldWidget.controller ?? _own)?.removeListener(_onScroll);
      _scroll.addListener(_onScroll);
    }
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _own?.dispose();
    super.dispose();
  }

  /// Offset of line [index] when rows have a fixed height (no wrap).
  double offsetOf(int index) {
    var y = 0.0;
    final n = math.min(index, widget.lines.length);
    for (var i = 0; i < n; i++) {
      y += _pitch;
      if (widget.lines[i].note != null) y += _noteHeight;
    }
    return y;
  }

  void _onScroll() {
    if (!_scroll.hasClients || widget.onTopLine == null) return;
    final off = math.max(0.0, _scroll.offset - EditorCodeView.padTop);
    var line = (off / _pitch).floor() + 1;
    if (!widget.wrap) {
      // Notes take room too: walk until the offset is reached.
      var y = 0.0;
      line = 1;
      for (var i = 0; i < widget.lines.length; i++) {
        final h = _pitch + (widget.lines[i].note != null ? _noteHeight : 0);
        if (y + h > off) break;
        y += h;
        line = i + 2;
      }
    }
    line = line.clamp(1, math.max(1, widget.lines.length));
    if (line != _lastTop) {
      _lastTop = line;
      widget.onTopLine!(line);
    }
  }

  /// Scrolls so line [line] (from 1) is the first one in view.
  void showTopLine(int line) {
    if (!_scroll.hasClients || widget.lines.isEmpty) return;
    final i = (line - 1).clamp(0, widget.lines.length - 1);
    final target = i == 0 ? 0.0 : offsetOf(i) + EditorCodeView.padTop;
    _scroll.jumpTo(math.min(target, _scroll.position.maxScrollExtent));
  }

  /// Scrolls so line [index] (from 0) is in view, a little below the top.
  void revealIndex(int index) {
    if (!_scroll.hasClients || widget.lines.isEmpty) return;
    final i = index.clamp(0, widget.lines.length - 1);
    final target = math.max(0.0, offsetOf(i) + EditorCodeView.padTop - 3 * _pitch);
    final max = _scroll.position.maxScrollExtent;
    _scroll.jumpTo(math.min(target, max));
    if (widget.wrap) {
      // Wrapped rows are taller than [_pitch]: settle on the real row.
      setState(() => _revealing = i);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _revealKey.currentContext;
        if (ctx != null) Scrollable.ensureVisible(ctx, alignment: .15);
        if (mounted) setState(() => _revealing = null);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final style = PdText.code.copyWith(color: widget.textColor, fontSize: widget.fontSize, height: PdLineHeight.code);
    final numW = widget.lineNumbers ? _numberWidth(widget.lines.length, widget.fontSize) : 0.0;
    final snap = widget.snapRows && !widget.wrap && widget.fontSize == PdFontSize.s12_5;
    return ListView.builder(
      controller: _scroll,
      padding: EdgeInsets.only(top: EditorCodeView.padTop, bottom: EditorCodeView.padTop + widget.bottomPadding),
      itemCount: widget.lines.length,
      itemBuilder: (context, i) {
        final line = widget.lines[i];
        Widget row = _Row(
          line: line,
          style: style,
          pitch: _pitch,
          numberWidth: numW,
          wrap: widget.wrap,
          snapShift: snap ? _snapShift(i) : null,
          onTap: widget.onLineTap == null ? null : () => widget.onLineTap!(i),
        );
        if (line.note != null) {
          row = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              row,
              _Note(
                label: line.note!.$1,
                text: line.note!.$2,
                left: PdSpace.s12 + (numW > 0 ? numW + PdSpace.s12 : 0),
                onTap: widget.onNoteTap == null ? null : () => widget.onNoteTap!(i),
              ),
            ],
          );
        }
        if (_revealing == i) row = KeyedSubtree(key: _revealKey, child: row);
        return row;
      },
    );
  }

  /// PcCodeView.rowTop(i) minus the row's natural top: Chrome draws the
  /// glyphs of a line whose box starts at y at floor(y + 5.9); Roboto Mono
  /// in a 21 px box draws them 6 px below the box top.
  double _snapShift(int i) {
    final natural = EditorCodeView.padTop + i * _pitch;
    final snapped = (natural + 5.9).floorToDouble() - 6;
    return snapped - natural;
  }
}

double _numberWidth(int lines, double fontSize) {
  final digits = math.max(1, lines.toString().length);
  return math.max(28.0, (digits * fontSize * .62).ceilToDouble());
}

class _Row extends StatelessWidget {
  const _Row({
    required this.line,
    required this.style,
    required this.pitch,
    required this.numberWidth,
    required this.wrap,
    this.snapShift,
    this.onTap,
  });

  final EdLine line;
  final TextStyle style;
  final double pitch;
  final double numberWidth;
  final bool wrap;
  final double? snapShift;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final (Color? bg, Color? edge) = switch (line.mark) {
      EdMark.modified => (null, PdColors.primary),
      EdMark.added => (null, PdColors.ok),
      EdMark.deleted => (null, PdColors.danger),
      EdMark.annotated => (PdColors.annotationBg, PdColors.warn),
      EdMark.highlighted => (PdColors.codeLineHighlight, null),
      EdMark.none => (null, null),
    };
    final natural = style.copyWith(height: null);
    final plain = style.color!;
    final spans = <InlineSpan>[
      for (final t in line.tokens)
        if (t.find == FindMark.none)
          TextSpan(text: t.text, style: TextStyle(color: pdTokenColor(t.kind, plain)))
        else if (wrap)
          // Wrapped text cannot hold widget spans that break: a background.
          TextSpan(
            text: t.text,
            style: TextStyle(
              color: pdTokenColor(t.kind, plain),
              backgroundColor: t.find == FindMark.current ? PdColors.warn.withValues(alpha: .35) : PdColors.findMatchBg,
            ),
          )
        else
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: Container(
              decoration: t.find == FindMark.match
                  ? BoxDecoration(color: PdColors.findMatchBg, borderRadius: BorderRadius.circular(PdRadius.r2))
                  : null,
              foregroundDecoration: t.find == FindMark.current
                  ? BoxDecoration(border: Border.all(color: PdColors.warn), borderRadius: BorderRadius.circular(PdRadius.r2))
                  : null,
              child: Text(t.text, style: natural.copyWith(color: pdTokenColor(t.kind, plain))),
            ),
          ),
    ];
    final number = numberWidth > 0
        ? SizedBox(
            width: numberWidth,
            child: Text(line.number?.toString() ?? '', textAlign: TextAlign.right, style: style.copyWith(color: PdColors.faint)),
          )
        : null;
    final text = Text.rich(
      TextSpan(style: style, children: spans),
      style: style,
      softWrap: wrap,
      maxLines: wrap ? null : 1,
      overflow: wrap ? TextOverflow.visible : TextOverflow.clip,
    );
    final shift = snapShift;
    Widget content = Row(
      crossAxisAlignment: wrap || shift != null ? CrossAxisAlignment.start : CrossAxisAlignment.center,
      children: [
        if (number != null) ...[number, const SizedBox(width: PdSpace.s12)],
        Expanded(child: text),
      ],
    );
    if (shift != null) {
      // Phone golden: a 21 px box at Chrome's whole-pixel row.
      content = OverflowBox(
        alignment: Alignment.topLeft,
        minHeight: 21,
        maxHeight: 21,
        child: Transform.translate(offset: Offset(0, shift), child: content),
      );
    }
    Widget row = Container(
      height: wrap ? null : pitch,
      constraints: wrap ? BoxConstraints(minHeight: pitch) : null,
      decoration: BoxDecoration(color: bg),
      foregroundDecoration: edge == null ? null : BoxDecoration(border: Border(left: BorderSide(color: edge, width: 3))),
      padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12),
      alignment: shift != null ? Alignment.topLeft : null,
      child: content,
    );
    if (onTap != null) row = GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: row);
    return row;
  }
}

/// `.note`: --warn-c, radius 10, 13px / 1.4 UI font, bold --warn label,
/// margin `2px 14px 6px 52px`, padding `0 12px` (the left margin follows the
/// line-number column).
class _Note extends StatelessWidget {
  const _Note({required this.label, required this.text, required this.left, this.onTap});

  final String label;
  final String text;
  final double left;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final base = PdText.body.copyWith(fontSize: PdFontSize.s13, height: PdLineHeight.preview);
    final note = Container(
      margin: EdgeInsets.fromLTRB(left, 2, 14, 6),
      padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12),
      constraints: const BoxConstraints(minHeight: 13 * PdLineHeight.preview),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(color: PdColors.warnC, borderRadius: BorderRadius.circular(PdRadius.r10)),
      child: Text.rich(
        TextSpan(style: base, children: [
          TextSpan(text: label, style: const TextStyle(color: PdColors.warn, fontWeight: FontWeight.w600)),
          const WidgetSpan(child: SizedBox(width: PdSpace.s6)),
          TextSpan(text: text),
        ]),
        style: base,
        maxLines: 4,
        overflow: TextOverflow.ellipsis,
      ),
    );
    if (onTap == null) return note;
    return GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: note);
  }
}

/// [CodeTokenKind] is re-exported for callers building lines by hand.
typedef EdTokenKind = CodeTokenKind;
