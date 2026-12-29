// The typing surface (re_editor, D-1): the document's text with the mockup's
// code colours, line numbers, git gutter edge, word wrap, text size and tab
// size from the editor prefs, Cut / Copy / Paste / Select all on a long
// press. Used in Edit mode when nothing else is shown over the code (the
// phone's ✎ mode; the tablet's Edit tab while Annotate and Changes are off).
// The read-only views use EditorCodeView, which draws the mockup exactly.
//
// Owner: W4-C (editor).

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:re_editor/re_editor.dart';

import '../../../app/theme/tokens.dart';
import '../data/doc_store.dart';
import '../data/editor_prefs.dart';
import '../data/find.dart';
import '../data/highlight.dart';
import '../data/line_diff.dart' show GutterMark;
import '../data/re_highlight_langs.dart';

class EditorTextField extends StatefulWidget {
  const EditorTextField({
    super.key,
    required this.docs,
    required this.doc,
    required this.settings,
    this.language,
    this.readOnly = false,
    this.gutter = const {},
    this.match,
    this.reveals,
    this.onTopLine,
    this.initialTopLine = 1,
    this.autofocus = false,
    this.bottomPadding = 0,
  });

  final EditorDocs docs;
  final EditorDocument doc;
  final EditorSettings settings;
  final String? language;
  final bool readOnly;

  /// Git marks by line (from 1).
  final Map<int, GutterMark> gutter;

  /// The current find match: selected and scrolled into view.
  final FindMatch? match;

  /// Lines (from 1) to scroll to (Outline taps, Go to line).
  final Stream<int>? reveals;
  final ValueChanged<int>? onTopLine;

  /// The line (from 1) put at the top when the field first shows (Annotate
  /// off again: the first visible line stays where it was).
  final int initialTopLine;
  final bool autofocus;
  final double bottomPadding;

  @override
  State<EditorTextField> createState() => EditorTextFieldState();
}

class EditorTextFieldState extends State<EditorTextField> {
  late CodeLineEditingController _ctl;
  final _scroll = CodeScrollController();
  late int _revision;
  bool _applying = false;
  StreamSubscription<int>? _reveals;
  int _lastTop = 1;

  /// The edit controller (tests read the text through it).
  CodeLineEditingController get controller => _ctl;

  @override
  void initState() {
    super.initState();
    _ctl = _controllerFor(widget.doc.content, widget.settings.tabSize);
    _revision = widget.doc.revision;
    _ctl.addListener(_onEdit);
    _scroll.verticalScroller.addListener(_onScroll);
    _reveals = widget.reveals?.listen(goToLine);
    widget.docs.addListener(_onDocs);
    final top = widget.initialTopLine;
    if (top > 1) {
      _lastTop = top;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showTopLine(top);
      });
    }
    if (widget.match != null) WidgetsBinding.instance.addPostFrameCallback((_) => _select(widget.match!));
  }

  double get _pitch => widget.settings.textSize * PdLineHeight.code;

  /// Scrolls so line [line] (from 1) is the first one in view (the same
  /// line count [_onScroll] reports).
  void _showTopLine(int line) {
    final v = _scroll.verticalScroller;
    if (!v.hasClients) return;
    // Half a pixel in, so float rounding never reads back as the line above.
    final target = (line - 1) * _pitch + .5;
    v.jumpTo(math.min(target, v.position.maxScrollExtent));
  }

  CodeLineEditingController _controllerFor(String text, int tab) =>
      CodeLineEditingController.fromText(text, CodeLineOptions(indentSize: tab));

  @override
  void didUpdateWidget(EditorTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settings.tabSize != widget.settings.tabSize || !identical(oldWidget.doc, widget.doc)) {
      final sel = _ctl.selection;
      _ctl
        ..removeListener(_onEdit)
        ..dispose();
      _ctl = _controllerFor(widget.doc.content, widget.settings.tabSize);
      _revision = widget.doc.revision;
      _ctl.addListener(_onEdit);
      if (identical(oldWidget.doc, widget.doc)) {
        try {
          _ctl.selection = sel;
        } catch (_) {}
      }
    }
    if (oldWidget.reveals != widget.reveals) {
      unawaited(_reveals?.cancel());
      _reveals = widget.reveals?.listen(goToLine);
    }
    if (!identical(oldWidget.docs, widget.docs)) {
      oldWidget.docs.removeListener(_onDocs);
      widget.docs.addListener(_onDocs);
    }
    final m = widget.match;
    if (m != null && m != oldWidget.match) _select(m);
  }

  @override
  void dispose() {
    widget.docs.removeListener(_onDocs);
    unawaited(_reveals?.cancel());
    _scroll.verticalScroller.removeListener(_onScroll);
    _ctl
      ..removeListener(_onEdit)
      ..dispose();
    super.dispose();
  }

  /// The document's text was replaced from outside (reload, JSON format,
  /// replace all, Use the server's): the field takes it.
  void _onDocs() {
    final d = widget.doc;
    if (d.revision == _revision) return;
    _revision = d.revision;
    if (_ctl.text == d.content) return;
    _applying = true;
    try {
      _ctl.text = d.content;
    } finally {
      _applying = false;
    }
  }

  void _onEdit() {
    if (_applying) return;
    final t = _ctl.text;
    if (t != widget.doc.content) widget.docs.setContent(widget.doc.path, t);
  }

  void _onScroll() {
    final cb = widget.onTopLine;
    if (cb == null || !_scroll.verticalScroller.hasClients) return;
    final line = math.max(1, (_scroll.verticalScroller.offset / _pitch).floor() + 1);
    if (line != _lastTop) {
      _lastTop = line;
      cb(line);
    }
  }

  /// Puts the caret at the start of [line] (from 1) and shows it.
  void goToLine(int line) {
    final count = _ctl.codeLines.length;
    if (count == 0) return;
    final i = (line - 1).clamp(0, count - 1);
    _ctl.selection = CodeLineSelection.collapsed(index: i, offset: 0);
    _ctl.makePositionCenterIfInvisible(CodeLinePosition(index: i, offset: 0));
  }

  void _select(FindMatch m) {
    if (m.line >= _ctl.codeLines.length) return;
    _ctl.selection = CodeLineSelection(baseIndex: m.line, baseOffset: m.start, extentIndex: m.line, extentOffset: m.end);
    _ctl.makePositionCenterIfInvisible(CodeLinePosition(index: m.line, offset: m.start));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.settings;
    final lang = widget.language;
    final mode = lang == null ? null : editorLanguages[lang];
    final numberStyle = PdText.code.copyWith(color: PdColors.faint, fontSize: s.textSize, height: PdLineHeight.code);
    return CodeEditor(
      controller: _ctl,
      scrollController: _scroll,
      readOnly: widget.readOnly,
      wordWrap: s.wrap,
      autofocus: widget.autofocus,
      autocompleteSymbols: false,
      padding: EdgeInsets.fromLTRB(PdSpace.s12, 8, PdSpace.s12, 8 + widget.bottomPadding),
      style: CodeEditorStyle(
        fontSize: s.textSize,
        fontFamily: PdText.code.fontFamily,
        fontFamilyFallback: PdText.code.fontFamilyFallback,
        fontHeight: PdLineHeight.code,
        textColor: PdColors.text,
        backgroundColor: PdColors.bg,
        selectionColor: PdColors.primary.withValues(alpha: .35),
        highlightColor: PdColors.findMatchBg,
        cursorColor: PdColors.primary,
        cursorLineColor: PdColors.codeLineHighlight.withValues(alpha: .5),
        codeTheme: mode == null
            ? null
            : CodeHighlightTheme(languages: {lang!: CodeHighlightThemeMode(mode: mode)}, theme: editorScopeStyles()),
      ),
      toolbarController: _toolbar,
      indicatorBuilder: (context, editing, chunks, notifier) => Row(
        children: [
          _GutterEdge(notifier: notifier, marks: widget.gutter),
          if (s.lineNumbers)
            Padding(
              padding: const EdgeInsets.only(left: PdSpace.s8),
              child: DefaultCodeLineNumber(
                controller: editing,
                notifier: notifier,
                textStyle: numberStyle,
                focusedTextStyle: numberStyle.copyWith(color: PdColors.muted),
                minNumberCount: 3,
              ),
            ),
        ],
      ),
    );
  }
}

/// Long-press menu: Cut / Copy / Paste / Select all.
final _toolbar = MobileSelectionToolbarController(
  builder: ({required context, required anchors, required controller, required onDismiss, required onRefresh}) =>
      AdaptiveTextSelectionToolbar.buttonItems(
        anchors: anchors,
        buttonItems: [
          ContextMenuButtonItem(type: ContextMenuButtonType.cut, onPressed: () {
            controller.cut();
            onDismiss();
          }),
          ContextMenuButtonItem(type: ContextMenuButtonType.copy, onPressed: () {
            controller.copy();
            onDismiss();
          }),
          ContextMenuButtonItem(type: ContextMenuButtonType.paste, onPressed: () {
            controller.paste();
            onDismiss();
          }),
          ContextMenuButtonItem(type: ContextMenuButtonType.selectAll, onPressed: () {
            controller.selectAll();
            onRefresh();
          }),
        ],
      ),
);

/// The git edge (3 px, like `.gm` / `.ga`) beside the visible lines.
class _GutterEdge extends StatelessWidget {
  const _GutterEdge({required this.notifier, required this.marks});

  final ValueNotifier<CodeIndicatorValue?> notifier;
  final Map<int, GutterMark> marks;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 3,
    // Repaints from the notifier: re_editor sets it during layout, so no
    // rebuild (setState) may follow from it.
    child: CustomPaint(painter: _EdgePainter(notifier, marks), size: Size.infinite),
  );
}

class _EdgePainter extends CustomPainter {
  _EdgePainter(this.notifier, this.marks) : super(repaint: notifier);
  final ValueNotifier<CodeIndicatorValue?> notifier;
  final Map<int, GutterMark> marks;

  @override
  void paint(Canvas canvas, Size size) {
    final v = notifier.value;
    if (v == null || marks.isEmpty) return;
    for (final p in v.paragraphs) {
      final m = marks[p.index + 1];
      if (m == null) continue;
      final paint = Paint()
        ..color = switch (m) {
          GutterMark.added => PdColors.ok,
          GutterMark.modified => PdColors.primary,
          GutterMark.deleted => PdColors.danger,
        };
      canvas.drawRect(Rect.fromLTWH(0, p.top, size.width, p.height), paint);
    }
  }

  @override
  bool shouldRepaint(_EdgePainter old) => old.notifier != notifier || old.marks != marks;
}
