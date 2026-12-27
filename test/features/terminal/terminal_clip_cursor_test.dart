// W5A-1: with the keyboard open and more output than fits, the phone
// terminal drew its top half row over the session header (no clip) and the
// Bar / Line cursor in the first visible row (xterm 4.0 keeps only the x of
// the cursor cell for those shapes). The screen now clips to its rows and
// the cursor is drawn at the cell xterm reports, for every shape.
//
// Owner: W3-C (terminal).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/app/theme/tokens.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/terminal/terminal.dart';
import 'package:xterm/xterm.dart';

import 'fakes.dart';

// ---- the fake bridge's t1 screen (FB `t1_screen`): colours, wide
// characters, links, long lines that wrap at 20 px.
String _sgr(String c, String t) => '\x1b[${c}m$t\x1b[0m';

String _chart() {
  final sixteen = [
    for (final c in [for (var i = 0; i < 8; i++) 30 + i, for (var i = 0; i < 8; i++) 90 + i]) _sgr('$c', '\u2588\u2588'),
  ].join();
  final backs = [
    for (final c in [for (var i = 0; i < 8; i++) 40 + i, for (var i = 0; i < 8; i++) 100 + i]) '\x1b[${c}m  \x1b[0m',
  ].join();
  final ramp = '${[for (var i = 16; i < 232; i += 4) '\x1b[38;5;${i}m\u2588'].join()}\x1b[0m';
  final rgb = '${[for (var i = 0; i < 64; i++) '\x1b[38;2;${255 - i * 4};${i * 4};128m\u2588'].join()}\x1b[0m';
  final styles = [
    for (final p in const [
      ['1', 'bold'],
      ['2', 'dim'],
      ['3', 'italic'],
      ['4', 'underline'],
      ['7', 'inverse'],
      ['9', 'strike'],
      ['1;4;31', 'all red'],
    ])
      _sgr(p[0], p[1]),
  ].join(' ');
  return '16:  $sixteen\r\nbg:  $backs\r\n256: $ramp\r\nrgb: $rgb\r\n$styles\r\n';
}

String _t1() {
  final listing =
      "${_sgr('1;34', 'src')}  ${_sgr('1;34', 'tests')}  ${_sgr('1;32', 'build.sh')}  "
      "${_sgr('36', 'latest')} -> src  README.md  Cargo.toml  ${_sgr('1;31', 'core.dump')}\r\n";
  return 'fake terminal t1 (main)\r\n\$ ls --color\r\n$listing\$ ./colours.sh\r\n${_chart()}\$ cat hello.txt\r\n'
      'h\u00e9llo w\u00f6rld \u2014 \u4f60\u597d\uff0c\u4e16\u754c \u2014 \u{1f389} \u2713 e\u0301 \u250c\u2500\u252c\u2500\u2510\r\n'
      '\$ npm run dev\r\n  \u279c  Local:   http://localhost:5173/\r\n'
      '  \u279c  Network: http://127.0.0.1:5173/   docs: https://playdown.app/docs\r\n'
      '  \x1b]8;;http://localhost:3000/admin\x1b\\admin panel (OSC 8 link)\x1b]8;;\x1b\\\r\n'
      '\$ printf \'done\\a\'\r\ndone\x07\r\n\$ ';
}

class _Phone {
  final link = FakeTermLink();
  final prefs = MemoryPrefsStore();

  /// The terminal's height: the keyboard opening shrinks it.
  final height = ValueNotifier<double>(700);

  Future<void> pump(WidgetTester tester, TerminalCursor cursor) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await prefs.set(TerminalPrefs.textSize, 20);
    await prefs.set(TerminalPrefs.cursor, cursor);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          terminalLinkProvider.overrideWith((ref, c) => link),
          prefsStoreProvider.overrideWithValue(prefs),
          terminalVibrateProvider.overrideWithValue(() {}),
        ],
        child: MaterialApp(
          theme: buildPdTheme(),
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // The P4 session header above the terminal.
                Container(height: 64, color: Colors.white),
                ValueListenableBuilder<double>(
                  valueListenable: height,
                  builder: (_, h, _) => SizedBox(
                    height: h,
                    child: const PhoneTerminalView(computerId: 'c1', sessionId: 't1'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    link.scrollback('t1', _t1());
    await tester.pump();
  }

  /// The keyboard opens: focus, then the terminal shrinks frame by frame.
  Future<void> openKeyboard(WidgetTester tester) async {
    tester.widget<TerminalView>(find.byType(TerminalView)).focusNode!.requestFocus();
    await tester.pump();
    for (var h = 700.0; h >= 380; h -= 20) {
      height.value = h;
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(milliseconds: 300));
  }
}

/// The LiveTerminal's box, its screen rows and cursor cell (in its own
/// coordinates).
({RenderBox live, Rect screen, Rect cell, Terminal terminal}) _geometry(WidgetTester tester) {
  final live = tester.renderObject<RenderBox>(find.byType(LiveTerminal));
  final view = tester.state<TerminalViewState>(find.byType(TerminalView));
  final RenderBox screen = view.renderTerminal;
  final origin = live.localToGlobal(Offset.zero);
  return (
    live: live,
    screen: (screen.localToGlobal(Offset.zero) - origin) & screen.size,
    cell: view.globalCursorRect.shift(-origin),
    terminal: tester.state<LiveTerminalState>(find.byType(LiveTerminal)).session.terminal,
  );
}

bool _near(Offset a, Offset b) => (a - b).distance < 0.01;

bool _isCursorPaint(Object? p) => p is Paint && p.color.toARGB32() == PdColors.primary.toARGB32();

void main() {
  testWidgets('20 px, keyboard open, output taller than the view: rows clip to the screen, the prompt stays in view', (
    tester,
  ) async {
    final phone = _Phone();
    await phone.pump(tester, TerminalCursor.block);
    await phone.openKeyboard(tester);
    final g = _geometry(tester);
    // More output than rows: the screen is scrolled.
    expect(g.terminal.buffer.lines.length, greaterThan(g.terminal.viewHeight));
    // The cursor is on the last prompt, and that row is inside the screen.
    expect(g.terminal.buffer.lines[g.terminal.buffer.absoluteCursorY].getText().trimRight(), r'$');
    expect(g.screen.top <= g.cell.top && g.cell.bottom <= g.screen.bottom + 0.01, isTrue, reason: '${g.cell} in ${g.screen}');
    // Everything the screen paints is clipped to its rows: the half row at
    // the top no longer reaches the header.
    expect(g.live, paints..clipRect(rect: g.screen));
  });

  for (final cursor in TerminalCursor.values) {
    testWidgets('${cursor.label} cursor is drawn at the cursor cell after the keyboard shrinks the screen', (tester) async {
      final phone = _Phone();
      await phone.pump(tester, cursor);
      await phone.openKeyboard(tester);
      final g = _geometry(tester);
      final c = g.cell;
      expect(c.top, greaterThan(g.screen.top + c.height), reason: 'the prompt row is not the first row');

      bool atCell(Symbol method, List<dynamic> args) {
        switch (method) {
          case #drawRect:
            return _isCursorPaint(args[1]) && (args[0] as Rect).topLeft.dx == c.left && (args[0] as Rect).top == c.top;
          case #drawLine:
            if (!_isCursorPaint(args[2])) return false;
            final (a, b) = (args[0] as Offset, args[1] as Offset);
            return switch (cursor) {
              TerminalCursor.bar => _near(a, c.topLeft) && _near(b, c.bottomLeft),
              TerminalCursor.line => _near(a, Offset(c.left, c.bottom - 1)) && _near(b, Offset(c.right, c.bottom - 1)),
              TerminalCursor.block => false,
            };
        }
        return false;
      }

      expect(g.live, paints..something(atCell));
      // And no cursor line anywhere else (xterm drew Bar / Line at the top
      // of the screen). Filled rects in the cursor colour are also text
      // backgrounds (ANSI blue), so only lines are checked.
      expect(
        g.live,
        paints..everything((method, args) {
          if (method != #drawLine || !_isCursorPaint(args[2])) return true;
          if (!atCell(method, args)) throw 'cursor drawn away from $c: $args';
          return true;
        }),
      );
    });
  }

  testWidgets('unfocused: an outline at the cursor cell; hidden while the program hides it', (tester) async {
    final phone = _Phone();
    await phone.pump(tester, TerminalCursor.bar);
    await tester.pump(const Duration(milliseconds: 300));
    var g = _geometry(tester);
    expect(
      g.live,
      paints..something(
        (method, args) =>
            method == #drawRect &&
            _isCursorPaint(args[1]) &&
            (args[1] as Paint).style == PaintingStyle.stroke &&
            (args[0] as Rect) == g.cell,
      ),
    );
    phone.link.output('t1', '\x1b[?25l');
    await tester.pump();
    g = _geometry(tester);
    expect(
      g.live,
      isNot(
        paints..something(
          (method, args) =>
              method == #drawRect && _isCursorPaint(args[1]) && (args[1] as Paint).style == PaintingStyle.stroke,
        ),
      ),
    );
  });
}
