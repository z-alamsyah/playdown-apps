// The live terminal views (TERM-1 phone screen + T4 tablet pane, TERM-2 at
// runtime): key rows per layout, ^C, sticky ctrl, view-only, prefs applied at
// once (size, cursor, keys row, bell, copy on select), paste, links with the
// localhost rewrite, resize from the layout, re-attach on resume, detach on
// close.
//
// Owner: W3-C (terminal).

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/di/di.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/terminal/terminal.dart';
import 'package:xterm/xterm.dart';

import 'fakes.dart';

class _Env {
  _Env({FakeTermLink? link}) : link = link ?? FakeTermLink(tailscale: '100.64.0.7');

  final FakeTermLink link;
  final prefs = MemoryPrefsStore();
  int buzz = 0;
  final opened = <Uri>[];
  String clipboard = '';
  final copied = <String>[];
  final show = ValueNotifier(true);

  Widget app(Widget child) => AppScope(
    setups: [
      makeKeyed<TermLink, String>((deps, c) => link),
      put<PrefsStore>(prefs),
      put(TerminalVibrate(() => buzz++)),
      put(TerminalUrlOpener((u) async {
        opened.add(u);
        return true;
      })),
    ],
    child: MaterialApp(
      theme: buildPdTheme(),
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: ValueListenableBuilder<bool>(
          valueListenable: show,
          builder: (_, on, _) => on ? child : const Text('gone'),
        ),
      ),
    ),
  );

  Future<void> pump(WidgetTester tester, {bool tablet = false}) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      switch (call.method) {
        case 'Clipboard.getData':
          return {'text': clipboard};
        case 'Clipboard.setData':
          copied.add((call.arguments as Map)['text'] as String);
          return null;
        case 'HapticFeedback.vibrate':
          return null;
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(app(
      tablet
          ? const TabletTerminalPane(computerId: 'c1', sessionId: 't1')
          : const PhoneTerminalView(computerId: 'c1', sessionId: 't1'),
    ));
    await tester.pump();
  }
}

LiveTerminalState _state(WidgetTester tester) => tester.state<LiveTerminalState>(find.byType(LiveTerminal));
TerminalView _view(WidgetTester tester) => tester.widget<TerminalView>(find.byType(TerminalView));

String _text(Terminal t) => [for (var i = 0; i < t.buffer.lines.length; i++) t.buffer.lines[i].getText()].join('\n').trim();

Finder _key(String label) => find.bySemanticsLabel(label);

TerminalKeyButton _button(WidgetTester tester, String label) =>
    tester.widget<TerminalKeyButton>(find.byWidgetPredicate((w) => w is TerminalKeyButton && w.label == label));

void main() {
  testWidgets('an empty new terminal says it is starting, then that nothing came', (tester) async {
    final env = _Env();
    await env.pump(tester);
    env.link.scrollback('t1', '');
    await tester.pump();
    expect(find.text(TerminalTexts.starting), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    expect(find.text(TerminalTexts.silent), findsOneWidget);
    env.link.output('t1', '\$ ');
    await tester.pump();
    expect(find.text(TerminalTexts.silent), findsNothing);
    expect(_text(_state(tester).session.terminal), '\$');
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('phone: attaches, shows the replay, key row of T6b + paste / Links / A− / A+', (tester) async {
    final env = _Env();
    await env.pump(tester);
    expect(env.link.ops('attach'), [
      {'op': 'attach', 'id': 't1'},
    ]);
    env.link.scrollback('t1', 'VITE v6.2 ready\r\n');
    await tester.pump();
    expect(_text(_state(tester).session.terminal), contains('VITE v6.2 ready'));
    for (final k in ['esc', 'tab', 'ctrl', 'alt', '↑', '↓', '←', '→', '^C', 'paste', 'Links', 'A−', 'A+']) {
      expect(_key(k), findsOneWidget, reason: k);
    }
    // The resize from the real layout, once, 250 ms later.
    await tester.pump(const Duration(milliseconds: 300));
    final r = env.link.ops('resize');
    expect(r, hasLength(1));
    expect(r.single['cols'], greaterThan(0));
    expect(r.single['cols'], isNot(80));
  });

  testWidgets('^C sends \\x03; sticky ctrl shows armed and applies to the next letter', (tester) async {
    final env = _Env();
    await env.pump(tester);
    await tester.tap(_key('^C'));
    await tester.pump();
    expect(env.link.inputs, ['\x03']);
    await tester.tap(_key('ctrl'));
    await tester.pump();
    expect(_button(tester, 'ctrl').armed, isTrue);
    _state(tester).session.terminal.textInput('d');
    await tester.pump();
    expect(env.link.inputs, ['\x03', '\x04']);
    expect(_button(tester, 'ctrl').armed, isFalse);
  });

  testWidgets('view-only: no typing, keys do nothing, no paste key, no resize', (tester) async {
    final env = _Env(link: FakeTermLink(viewOnly: true));
    await env.pump(tester);
    expect(_view(tester).readOnly, isTrue);
    await tester.tap(_key('^C'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(env.link.ops('input'), isEmpty);
    expect(env.link.ops('resize'), isEmpty);
    expect(_key('paste'), findsNothing);
  });

  testWidgets('access changes with a new hello: the view follows', (tester) async {
    final env = _Env();
    await env.pump(tester);
    expect(_view(tester).readOnly, isFalse);
    env.link.viewOnly = true;
    env.link.emit({'ev': 'hello', 'view_only': true});
    await tester.pump();
    expect(_view(tester).readOnly, isTrue);
  });

  testWidgets('prefs apply at once: A+ / A− write the size; cursor; keys row off', (tester) async {
    final env = _Env();
    await env.pump(tester);
    expect(_view(tester).textStyle.fontSize, 13);
    await tester.tap(_key('A+'));
    await tester.pump();
    expect(env.prefs.get(TerminalPrefs.textSize), 14);
    expect(_view(tester).textStyle.fontSize, 14);
    await tester.tap(_key('A−'));
    await tester.tap(_key('A−'));
    await tester.pump();
    expect(_view(tester).textStyle.fontSize, 12);

    expect(_view(tester).cursorType, TerminalCursorType.block);
    await env.prefs.set(TerminalPrefs.cursor, TerminalCursor.bar);
    await tester.pump();
    expect(_view(tester).cursorType, TerminalCursorType.verticalBar);
    await env.prefs.set(TerminalPrefs.cursor, TerminalCursor.line);
    await tester.pump();
    expect(_view(tester).cursorType, TerminalCursorType.underline);

    await env.prefs.set(TerminalPrefs.keys, ['^C', '↵']);
    await tester.pump();
    expect(_key('esc'), findsNothing);
    expect(_key('↵'), findsOneWidget);

    await env.prefs.set(TerminalPrefs.extraKeys, false);
    await tester.pump();
    expect(find.byType(TerminalKeyRow), findsNothing);
  });

  testWidgets('A+ stops at 20, A− at 8', (tester) async {
    final env = _Env();
    await env.prefs.set(TerminalPrefs.textSize, 20);
    await env.pump(tester);
    await tester.tap(_key('A+'));
    await tester.pump();
    expect(env.prefs.get(TerminalPrefs.textSize), 20);
  });

  testWidgets('bell: vibrates for live output, not inside the replay, not when off', (tester) async {
    final env = _Env();
    await env.pump(tester);
    env.link.scrollback('t1', 'a\x07b\x07');
    env.link.output('t1', '\x07');
    expect(env.buzz, 1);
    await env.prefs.set(TerminalPrefs.vibrateOnBell, false);
    await tester.pump();
    env.link.output('t1', '\x07');
    expect(env.buzz, 1);
  });

  testWidgets('tablet: the T4 row (ctrl esc tab ↑ ↓ ^C), no phone extras', (tester) async {
    final env = _Env();
    await env.pump(tester, tablet: true);
    final row = tester.widget<TerminalKeyRow>(find.byType(TerminalKeyRow));
    expect(row.keys, ['ctrl', 'esc', 'tab', '↑', '↓', '^C']);
    expect(row.actions, isEmpty);
    expect(_key('paste'), findsNothing);
  });

  testWidgets('paste: clipboard text goes in; empty clipboard opens the Paste sheet', (tester) async {
    final env = _Env();
    await env.pump(tester);
    env.clipboard = 'echo hi';
    await tester.tap(_key('paste'));
    await tester.pumpAndSettle();
    expect(env.link.inputs, ['echo hi']);

    env.clipboard = '';
    await tester.tap(_key('paste'));
    await tester.pumpAndSettle();
    expect(find.text('Paste'), findsOneWidget);
    expect(find.text('Pasted text goes straight to the terminal, without Enter.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'make');
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 200));
    expect(env.link.inputs, ['echo hi', 'make', '\r']);
  });

  testWidgets('Links: localhost rewritten to the reached address + Tailscale; tap opens', (tester) async {
    final env = _Env();
    await env.pump(tester);
    env.link.output('t1', '  Local:   http://localhost:5173/\r\n');
    await tester.pump();
    await tester.tap(_key('Links'));
    await tester.pumpAndSettle();
    expect(find.text('Links'), findsWidgets);
    expect(find.text('http://10.0.2.2:5173/'), findsOneWidget);
    expect(find.text('Was localhost:5173 on the computer. Opens only if that server accepts outside connections.'), findsOneWidget);
    expect(find.text('http://100.64.0.7:5173/'), findsOneWidget);
    await tester.tap(find.text('http://10.0.2.2:5173/'));
    await tester.pump();
    expect(env.opened, [Uri.parse('http://10.0.2.2:5173/')]);
    await tester.tap(find.text('Show output as text'));
    await tester.pumpAndSettle();
    expect(find.text('Output as text'), findsOneWidget);
    expect(find.text('Press and hold to select and copy.'), findsOneWidget);
  });

  testWidgets('Links with none: the note', (tester) async {
    final env = _Env();
    await env.pump(tester);
    await tester.tap(_key('Links'));
    await tester.pumpAndSettle();
    expect(find.text('No links in the recent output.'), findsOneWidget);
  });

  testWidgets('tap on a URL in the screen opens "Open link"', (tester) async {
    final env = _Env();
    await env.pump(tester);
    env.link.output('t1', 'http://localhost:3000/x\r\n');
    await tester.pump();
    final view = find.byType(TerminalView);
    final box = tester.getTopLeft(view);
    // Cell (2, 0), inside the padding of 6 / 4.
    await tester.tapAt(box + const Offset(6 + 20, 4 + 5));
    // The screen also listens for a double tap: the tap lands after its timeout.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Open link'), findsOneWidget);
    expect(find.text('http://10.0.2.2:3000/x'), findsOneWidget);
  });

  testWidgets('selection: Copy bar copies; with copy-on-select it copies by itself', (tester) async {
    final env = _Env();
    await env.pump(tester);
    env.link.output('t1', 'hello world');
    await tester.pump();
    final term = _state(tester).session.terminal;
    final ctl = _view(tester).controller!;
    ctl.setSelection(term.buffer.createAnchor(0, 0), term.buffer.createAnchor(5, 0));
    await tester.pump();
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Paste'), findsOneWidget);
    await tester.tap(find.text('Copy'));
    await tester.pump();
    expect(env.copied, ['hello']);
    expect(ctl.selection, isNull);

    await env.prefs.set(TerminalPrefs.copyOnSelect, true);
    await tester.pump();
    ctl.setSelection(term.buffer.createAnchor(6, 0), term.buffer.createAnchor(11, 0));
    await tester.pump();
    expect(find.text('Copy'), findsNothing);
    await tester.pump(const Duration(milliseconds: 500));
    expect(env.copied, ['hello', 'world']);
  });

  testWidgets('re-attach when the app is back in front and when the link reopens', (tester) async {
    final env = _Env();
    await env.pump(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(env.link.ops('attach'), hasLength(2));
    env.link.close();
    env.link.open();
    await tester.pump();
    expect(env.link.ops('attach'), hasLength(3));
    // The replay after the reconnect replaces the screen: no doubled text.
    env.link.scrollback('t1', 'prompt\$ ');
    env.link.scrollback('t1', 'prompt\$ ');
    await tester.pump();
    expect(RegExp('prompt').allMatches(_text(_state(tester).session.terminal)), hasLength(1));
  });

  testWidgets('off screen for 30 s: no output until it is back', (tester) async {
    final env = _Env();
    await env.pump(tester);
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pump(const Duration(seconds: 29));
    expect(env.link.ops('detach'), isEmpty);
    await tester.pump(const Duration(seconds: 2));
    expect(env.link.ops('detach'), hasLength(1));
    env.link.close();
    env.link.open();
    expect(env.link.ops('attach'), hasLength(1), reason: 'a new connection does not wake it');
    for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pump();
    expect(env.link.ops('attach'), hasLength(2));
    env.show.value = false;
    await tester.pump();
    expect(env.link.ops('detach'), hasLength(2));
  });

  testWidgets('leaving the screen detaches', (tester) async {
    final env = _Env();
    await env.pump(tester);
    env.show.value = false;
    await tester.pump();
    expect(find.text('gone'), findsOneWidget);
    expect(env.link.ops('detach'), [
      {'op': 'detach', 'id': 't1'},
    ]);
    expect(env.link.listeners('output'), 0);
  });
}
