// The terminal cursor, drawn over the xterm screen (W5A-1).
//
// xterm 4.0 draws the Bar and Line cursors at the top of its box: its
// painter keeps only the x of the cursor cell and draws the bar from y 0 to
// the cell height (the line at y = cell height - 1). So with Bar / Line the
// cursor showed in the first visible row, not after the prompt. The screen
// now draws its own cursor in a transparent colour, and this layer draws the
// real one at the cell xterm reports (`RenderTerminal.cursorOffset`), for
// every shape: filled block / bar / line when focused, an outline when not
// (as xterm does), only when the program shows the cursor, clipped to the
// screen's box.
//
// Owner: W3-C (terminal).

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:xterm/xterm.dart';

/// [theme] with the cursor colour replaced (the screen gets a transparent
/// one, so only [TerminalCursorLayer] draws it).
TerminalTheme terminalThemeWithCursor(TerminalTheme theme, Color cursor) => TerminalTheme(
  cursor: cursor,
  selection: theme.selection,
  foreground: theme.foreground,
  background: theme.background,
  black: theme.black,
  red: theme.red,
  green: theme.green,
  yellow: theme.yellow,
  blue: theme.blue,
  magenta: theme.magenta,
  cyan: theme.cyan,
  white: theme.white,
  brightBlack: theme.brightBlack,
  brightRed: theme.brightRed,
  brightGreen: theme.brightGreen,
  brightYellow: theme.brightYellow,
  brightBlue: theme.brightBlue,
  brightMagenta: theme.brightMagenta,
  brightCyan: theme.brightCyan,
  brightWhite: theme.brightWhite,
  searchHitBackground: theme.searchHitBackground,
  searchHitBackgroundCurrent: theme.searchHitBackgroundCurrent,
  searchHitForeground: theme.searchHitForeground,
);

/// Draws the cursor of [terminal] over the [TerminalView] behind [viewKey].
/// Put it in a Stack over the view (it takes no pointer events).
class TerminalCursorLayer extends LeafRenderObjectWidget {
  const TerminalCursorLayer({
    super.key,
    required this.viewKey,
    required this.terminal,
    required this.focusNode,
    required this.scroll,
    required this.cursorType,
    required this.color,
  });

  final GlobalKey<TerminalViewState> viewKey;
  final Terminal terminal;
  final FocusNode focusNode;

  /// The view's scroll controller: a scroll moves the cursor.
  final ScrollController scroll;
  final TerminalCursorType cursorType;
  final Color color;

  @override
  RenderTerminalCursor createRenderObject(BuildContext context) => RenderTerminalCursor(
    viewKey: viewKey,
    terminal: terminal,
    focusNode: focusNode,
    scroll: scroll,
    cursorType: cursorType,
    color: color,
  );

  @override
  void updateRenderObject(BuildContext context, RenderTerminalCursor renderObject) {
    renderObject
      ..viewKey = viewKey
      ..terminal = terminal
      ..focusNode = focusNode
      ..scroll = scroll
      ..cursorType = cursorType
      ..color = color
      // The screen may have laid out again (text size, a new replay).
      ..markNeedsPaint();
  }
}

class RenderTerminalCursor extends RenderBox {
  RenderTerminalCursor({
    required GlobalKey<TerminalViewState> viewKey,
    required Terminal terminal,
    required FocusNode focusNode,
    required ScrollController scroll,
    required TerminalCursorType cursorType,
    required Color color,
  }) : _viewKey = viewKey,
       _terminal = terminal,
       _focusNode = focusNode,
       _scroll = scroll,
       _cursorType = cursorType,
       _color = color;

  GlobalKey<TerminalViewState> _viewKey;
  set viewKey(GlobalKey<TerminalViewState> v) {
    if (v == _viewKey) return;
    _viewKey = v;
    markNeedsPaint();
  }

  Terminal _terminal;
  set terminal(Terminal v) {
    if (v == _terminal) return;
    if (attached) _terminal.removeListener(markNeedsPaint);
    _terminal = v;
    if (attached) _terminal.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  FocusNode _focusNode;
  set focusNode(FocusNode v) {
    if (v == _focusNode) return;
    if (attached) _focusNode.removeListener(markNeedsPaint);
    _focusNode = v;
    if (attached) _focusNode.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  ScrollController _scroll;
  set scroll(ScrollController v) {
    if (v == _scroll) return;
    if (attached) _scroll.removeListener(markNeedsPaint);
    _scroll = v;
    if (attached) _scroll.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  TerminalCursorType _cursorType;
  set cursorType(TerminalCursorType v) {
    if (v == _cursorType) return;
    _cursorType = v;
    markNeedsPaint();
  }

  Color _color;
  set color(Color v) {
    if (v == _color) return;
    _color = v;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _terminal.addListener(markNeedsPaint);
    _focusNode.addListener(markNeedsPaint);
    _scroll.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _terminal.removeListener(markNeedsPaint);
    _focusNode.removeListener(markNeedsPaint);
    _scroll.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  bool hitTestSelf(Offset position) => false;

  /// The screen's box and the cursor cell, in this box's coordinates; null
  /// when there is nothing to draw.
  (Rect, Rect)? get cursorGeometry {
    if (!attached || !hasSize || !_terminal.cursorVisibleMode) return null;
    final state = _viewKey.currentState;
    if (state == null || !state.mounted) return null;
    try {
      final RenderBox screen = state.renderTerminal;
      if (!screen.attached || !screen.hasSize) return null;
      final cell = state.globalCursorRect;
      final box = globalToLocal(screen.localToGlobal(Offset.zero)) & screen.size;
      return (box, cell.shift(globalToLocal(Offset.zero)));
    } catch (_) {
      // The screen is not laid out yet.
      return null;
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final g = cursorGeometry;
    if (g == null) return;
    final (box, cell) = g;
    if (!box.overlaps(cell)) return;
    final canvas = context.canvas;
    canvas.save();
    canvas.clipRect(box.shift(offset));
    final c = cell.shift(offset);
    final paint = Paint()
      ..color = _color
      ..strokeWidth = 1;
    if (!_focusNode.hasFocus) {
      paint.style = PaintingStyle.stroke;
      canvas.drawRect(c, paint);
    } else {
      switch (_cursorType) {
        case TerminalCursorType.block:
          paint.style = PaintingStyle.fill;
          canvas.drawRect(c, paint);
        case TerminalCursorType.underline:
          canvas.drawLine(Offset(c.left, c.bottom - 1), Offset(c.right, c.bottom - 1), paint);
        case TerminalCursorType.verticalBar:
          canvas.drawLine(c.topLeft, c.bottomLeft, paint);
      }
    }
    canvas.restore();
  }
}
