// A live terminal session of a paired computer: the screen (xterm) over the
// extra keys row. Used by the phone terminal screen (at the session route,
// under the session header) and the tablet terminal tab (T4 right pane).
//
//   tap a URL            → "Open link" (localhost → the computer's address)
//   long-press           → selects a word; a Copy / Paste bar shows (Copy is
//                          automatic with "Copy when text is selected")
//   key row              → keys from the prefs (T6b), sticky ctrl / alt;
//                          the phone adds paste, Links, A− / A+
//   app back in front    → re-attach (a fresh replay)
//
// The prefs (text size, cursor, keys row, bell, copy on select) apply at
// once. View-only: the screen takes no typing, the keys are dimmed.
//
// Owner: W3-C (terminal).

import 'dart:async';

import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:xterm/xterm.dart';

import '../../../app/di/di.dart';
import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../housekeeping/limits.dart';
import '../../prefs/prefs_store.dart';
import '../links.dart';
import '../pd_terminal.dart';
import '../term_link.dart';
import '../terminal_prefs.dart';
import 'key_row.dart';
import 'terminal_cursor.dart';
import 'terminal_sheets.dart';
import 'terminal_texts.dart';

/// Vibrates for a bell. Tests override it.
class TerminalVibrate extends Held<void Function()> {
  const TerminalVibrate(super.it);
}

/// The terminal colours: the T4 panel (`#010409` / `#c9d1d9`), the app's
/// primary for the cursor, GitHub dark ANSI colours.
const pdTerminalTheme = TerminalTheme(
  cursor: PdColors.primary,
  selection: Color(0x6658A6FF),
  foreground: PdColors.terminalText,
  background: PdColors.terminalBg,
  black: Color(0xFF484F58),
  red: Color(0xFFFF7B72),
  green: Color(0xFF3FB950),
  yellow: Color(0xFFD29922),
  blue: Color(0xFF58A6FF),
  magenta: Color(0xFFBC8CFF),
  cyan: Color(0xFF39C5CF),
  white: Color(0xFFB1BAC4),
  brightBlack: Color(0xFF6E7681),
  brightRed: Color(0xFFFFA198),
  brightGreen: Color(0xFF56D364),
  brightYellow: Color(0xFFE3B341),
  brightBlue: Color(0xFF79C0FF),
  brightMagenta: Color(0xFFD2A8FF),
  brightCyan: Color(0xFF56D4DD),
  brightWhite: Color(0xFFFFFFFF),
  searchHitBackground: Color(0xFFD29922),
  searchHitBackgroundCurrent: Color(0xFF3FB950),
  searchHitForeground: Color(0xFF0D1117),
);

/// The screen's theme: [pdTerminalTheme] with a transparent cursor, which
/// [TerminalCursorLayer] draws instead (xterm 4.0 draws Bar / Line in the
/// first row, W5A-1).
final _screenTheme = terminalThemeWithCursor(pdTerminalTheme, const Color(0x00000000));

/// The screen's padding, inside the terminal box. The rows are clipped to
/// the box inside it ([_InsetClip]).
const _screenPadding = EdgeInsets.symmetric(horizontal: PdSpace.s6, vertical: PdSpace.s4);

TerminalCursorType cursorTypeOf(TerminalCursor c) => switch (c) {
  TerminalCursor.block => TerminalCursorType.block,
  TerminalCursor.bar => TerminalCursorType.verticalBar,
  TerminalCursor.line => TerminalCursorType.underline,
};

class LiveTerminal extends StatefulWidget {
  const LiveTerminal({
    super.key,
    required this.computerId,
    required this.sessionId,
    required this.layout,
    this.autofocus = false,
  });

  final String computerId;

  /// The terminal session id (`t1`).
  final String sessionId;
  final TerminalLayout layout;

  /// Opens the keyboard at once (phone).
  final bool autofocus;

  @override
  State<LiveTerminal> createState() => LiveTerminalState();
}

class LiveTerminalState extends State<LiveTerminal> {
  late PdTerminal _term;
  final _view = TerminalController();
  final _viewKey = GlobalKey<TerminalViewState>();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  late final AppLifecycleListener _life;
  Timer? _copyTimer;

  /// Off screen this long: the computer stops sending the output.
  static const awayGrace = Duration(seconds: 30);
  Timer? _away;
  bool _selection = false;

  /// The session behind this view (for tests).
  PdTerminal get session => _term;

  @override
  void initState() {
    super.initState();
    _term = _open();
    _view.addListener(_onSelection);
    _life = AppLifecycleListener(
      onPause: () {
        _away?.cancel();
        _away = Timer(awayGrace, () => _term.sleep());
      },
      onResume: () {
        _away?.cancel();
        _term.resumed();
      },
    );
  }

  PdTerminal _open() {
    final t = PdTerminal(
      link: context.read<TermLink>(widget.computerId),
      id: widget.sessionId,
      maxLines: context.read<MemoryLimits>().terminalLines,
      vibrate: context.read<TerminalVibrate>().it,
    );
    t.addListener(_changed);
    return t;
  }

  @override
  void didUpdateWidget(LiveTerminal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.computerId != widget.computerId || oldWidget.sessionId != widget.sessionId) {
      _term.removeListener(_changed);
      _term.dispose();
      _view.clearSelection();
      _term = _open();
      _replays = 0;
    }
  }

  @override
  void dispose() {
    _copyTimer?.cancel();
    _away?.cancel();
    _life.dispose();
    _view.removeListener(_onSelection);
    _view.dispose();
    _focus.dispose();
    _scroll.dispose();
    _term.removeListener(_changed);
    _term.dispose();
    super.dispose();
  }

  int _replays = 0;

  void _changed() {
    if (!mounted) return;
    // A replay replaced the screen: the old selection points nowhere.
    if (_term.replays != _replays) {
      _replays = _term.replays;
      if (_view.selection != null) _view.clearSelection();
    }
    setState(() {});
  }

  // ------------------------------------------------------------ selection
  void _onSelection() {
    final has = _view.selection != null;
    if (has != _selection) setState(() => _selection = has);
    if (has && context.read<PrefsStore>().get(TerminalPrefs.copyOnSelect)) {
      _copyTimer?.cancel();
      _copyTimer = Timer(const Duration(milliseconds: 400), () => _copy(clear: false));
    }
  }

  String? _selectedText() {
    final sel = _view.selection;
    if (sel == null) return null;
    final text = _term.terminal.buffer.getText(sel);
    return text.isEmpty ? null : text;
  }

  Future<void> _copy({bool clear = true}) async {
    final text = _selectedText();
    if (text != null) await Clipboard.setData(ClipboardData(text: text));
    if (clear && mounted) _view.clearSelection();
  }

  // ---------------------------------------------------------------- paste
  Future<void> paste() async {
    if (!_term.canType) return;
    _view.clearSelection();
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    if (!mounted) return;
    if (text.isNotEmpty) {
      _term.paste(text);
      return;
    }
    final got = await showTerminalPaste(context);
    if (got == null || got.text.isEmpty) return;
    _term.paste(got.text);
    if (got.enter) _term.typeText('', enter: true);
  }

  // ---------------------------------------------------------------- links
  List<LinkRow> _rowsFor(String url) {
    final link = _term.link;
    return linkRows(url, hostOf(link.addr), link.tailscale);
  }

  // xterm 4.0 never calls TerminalView.onTapUp, so taps are read from the
  // raw pointer: down and up close together, quickly, is a tap.
  Offset? _downAt;
  Duration _downTime = Duration.zero;

  void _pointerDown(PointerDownEvent e) {
    _downAt = e.position;
    _downTime = e.timeStamp;
  }

  void _pointerUp(PointerUpEvent e) {
    final at = _downAt;
    _downAt = null;
    if (at == null || (e.position - at).distance > kTouchSlop) return;
    if (e.timeStamp - _downTime > const Duration(milliseconds: 400)) return;
    final render = _viewKey.currentState?.renderTerminal;
    if (render == null || !render.attached) return;
    final cell = render.getCellOffset(render.globalToLocal(e.position));
    final url = urlAt(_term.terminal.buffer, cell.y, cell.x);
    if (url == null) return;
    _focus.unfocus();
    showTerminalLinks(context, rows: _rowsFor(url));
  }

  void openLinks() {
    _focus.unfocus();
    final rows = [for (final u in findLinks(_term.terminal)) ..._rowsFor(u)];
    showTerminalLinks(
      context,
      rows: rows,
      all: true,
      onShowText: () {
        final text = bufferLines(_term.terminal.buffer, 400).join('\n').replaceFirst(RegExp(r'\s+$'), '');
        Navigator.of(context).maybePop();
        showTerminalText(context, text);
      },
    );
  }

  // ------------------------------------------------------------ text size
  void _size(int delta) {
    final prefs = context.read<PrefsStore>();
    final now = TerminalPrefs.clampSize(prefs.get(TerminalPrefs.textSize));
    final next = TerminalPrefs.clampSize(now + delta);
    if (next != now) prefs.set(TerminalPrefs.textSize, next);
  }

  // ---------------------------------------------------------------- build
  @override
  Widget build(BuildContext context) {
    final s = context.watchTerminalSettings();
    _term.vibrateOnBell = s.vibrateOnBell;
    final canType = _term.canType;
    final phone = widget.layout == TerminalLayout.phone;

    final screen = TerminalView(
      _term.terminal,
      key: _viewKey,
      controller: _view,
      scrollController: _scroll,
      focusNode: _focus,
      autofocus: widget.autofocus && canType,
      theme: _screenTheme,
      textStyle: TerminalStyle(
        fontSize: s.textSize.toDouble(),
        fontFamily: PdFonts.mono,
        fontFamilyFallback: PdFonts.monoFallback,
      ),
      cursorType: cursorTypeOf(s.cursor),
      readOnly: !canType,
      keyboardType: TextInputType.visiblePassword,
      padding: _screenPadding,
    );

    final bar = _selection && (!s.copyOnSelect || canType)
        ? Positioned(
            top: PdSpace.s8,
            right: PdSpace.s8,
            child: _SelectionBar(
              onCopy: s.copyOnSelect ? null : _copy,
              onPaste: canType ? paste : null,
            ),
          )
        : null;

    return ColoredBox(
      color: PdColors.terminalBg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  // xterm 4.0 does not clip: the half row at the top of a
                  // scrolled screen (the screen is rarely a whole number of
                  // rows high) was drawn over the session header (W5A-1).
                  child: ClipRect(
                    clipper: const _InsetClip(_screenPadding),
                    child: Listener(
                      behavior: HitTestBehavior.translucent,
                      onPointerDown: _pointerDown,
                      onPointerUp: _pointerUp,
                      onPointerCancel: (_) => _downAt = null,
                      // xterm 4.0 insets its rows by MediaQuery.padding (the
                      // system bars), which the session screen already keeps
                      // clear of: on the phone that cost ~6 rows and left a
                      // blank band above the text.
                      child: MediaQuery.removePadding(
                        context: context,
                        removeTop: true,
                        removeBottom: true,
                        removeLeft: true,
                        removeRight: true,
                        child: screen,
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: TerminalCursorLayer(
                        viewKey: _viewKey,
                        terminal: _term.terminal,
                        focusNode: _focus,
                        scroll: _scroll,
                        cursorType: cursorTypeOf(s.cursor),
                        color: pdTerminalTheme.cursor,
                      ),
                    ),
                  ),
                ),
                if (_term.wait != TermWait.none && _term.online)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(PdSpace.s24),
                          child: Text(
                            _term.wait == TermWait.silent ? TerminalTexts.silent : TerminalTexts.starting,
                            textAlign: TextAlign.center,
                            style: PdText.sheetSub.copyWith(color: PdColors.terminalText),
                          ),
                        ),
                      ),
                    ),
                  ),
                ?bar,
              ],
            ),
          ),
          if (s.extraKeys)
            TerminalKeyRow(
              keys: s.keysFor(widget.layout),
              enabled: canType,
              armed: {
                if (_term.isArmed(TermModifier.ctrl)) 'ctrl',
                if (_term.isArmed(TermModifier.alt)) 'alt',
              },
              onKey: _term.key,
              scroll: phone,
              actions: phone
                  ? [
                      if (!_term.viewOnly) TerminalRowAction(TerminalTexts.paste, onPressed: canType ? paste : null),
                      TerminalRowAction(TerminalTexts.links, icon: PdIcons.link, tooltip: TerminalTexts.links, onPressed: openLinks),
                      TerminalRowAction(TerminalTexts.smaller, onPressed: s.textSize > TerminalPrefs.minTextSize ? () => _size(-1) : null),
                      TerminalRowAction(TerminalTexts.larger, onPressed: s.textSize < TerminalPrefs.maxTextSize ? () => _size(1) : null),
                    ]
                  : const [],
            ),
        ],
      ),
    );
  }
}

/// Clips to the box inside [padding]: the screen's rows, not its padding.
class _InsetClip extends CustomClipper<Rect> {
  const _InsetClip(this.padding);

  final EdgeInsets padding;

  @override
  Rect getClip(Size size) => padding.deflateRect(Offset.zero & size);

  @override
  bool shouldReclip(_InsetClip oldClipper) => oldClipper.padding != padding;
}

/// Copy / Paste over the screen while text is selected.
class _SelectionBar extends StatelessWidget {
  const _SelectionBar({this.onCopy, this.onPaste});

  final VoidCallback? onCopy;
  final VoidCallback? onPaste;

  @override
  Widget build(BuildContext context) {
    Widget item(String label, VoidCallback onTap) => InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(PdRadius.r8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12, vertical: PdSpace.s8),
        child: Text(label, style: PdText.buttonSmall.copyWith(color: PdColors.primary)),
      ),
    );
    return Material(
      color: PdColors.elev,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(PdRadius.r8),
        side: const BorderSide(color: PdColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onCopy != null) item(TerminalTexts.copy, onCopy!),
          if (onPaste != null) item(TerminalTexts.pasteAction, onPaste!),
        ],
      ),
    );
  }
}

void registerTerminalLiveTerminal(Deps deps) {
  deps.lazy<TerminalVibrate>((deps) => TerminalVibrate(HapticFeedback.vibrate));
}
