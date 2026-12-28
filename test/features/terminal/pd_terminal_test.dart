// PdTerminal (TERM-1): attach, every scrollback a full replacement, output
// through one chunked UTF-8 decoder, input / key row / sticky modifiers,
// resize debounce, re-attach on open and resume, detach by the last view,
// view-only, bell suppressed during a replay (TERM-2).
//
// Owner: W3-C (terminal).

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/terminal/pd_terminal.dart';
import 'package:xterm/xterm.dart';

import 'fakes.dart';

String screenText(Terminal t) {
  final lines = <String>[];
  for (var i = 0; i < t.buffer.lines.length; i++) {
    lines.add(t.buffer.lines[i].getText());
  }
  return lines.join('\n').replaceFirst(RegExp(r'\s+$'), '');
}

void main() {
  group('attach', () {
    test('attaches at once when the link is up', () {
      final link = FakeTermLink();
      final t = PdTerminal(link: link, id: 't1');
      expect(link.ops('attach'), [
        {'op': 'attach', 'id': 't1'},
      ]);
      t.dispose();
    });

    test('waits for the link to open, then attaches', () {
      final link = FakeTermLink(online: false);
      final t = PdTerminal(link: link, id: 't1');
      expect(link.sent, isEmpty);
      link.open();
      expect(link.ops('attach'), hasLength(1));
      t.dispose();
    });

    test('re-attaches after every reconnect and on resume', () {
      final link = FakeTermLink();
      final t = PdTerminal(link: link, id: 't1');
      link.close();
      link.open();
      t.resumed();
      expect(link.ops('attach'), hasLength(3));
      t.dispose();
    });

    test('resume while offline sends nothing (the open will)', () {
      final link = FakeTermLink();
      final t = PdTerminal(link: link, id: 't1');
      link.close();
      t.resumed();
      expect(link.ops('attach'), hasLength(1));
      t.dispose();
    });
  });

  group('a terminal whose shell does not run yet', () {
    testWidgets('asks again until the first bytes, then sends the size again', (tester) async {
      final link = FakeTermLink();
      final t = PdTerminal(link: link, id: 't1');
      expect(t.wait, TermWait.none);
      link.scrollback('t1', '');
      expect(t.wait, TermWait.starting);
      final screen = t.terminal;
      await tester.pump(const Duration(seconds: 2));
      expect(link.ops('attach'), hasLength(2));
      link.scrollback('t1', '');
      expect(identical(screen, t.terminal), isTrue);
      await tester.pump(const Duration(milliseconds: 300));
      final sizes = link.ops('resize').length;
      link.output('t1', '\$ ');
      expect(t.wait, TermWait.none);
      await tester.pump(const Duration(milliseconds: 300));
      expect(link.ops('resize'), hasLength(sizes + 1), reason: 'the sizes before it were lost');
      await tester.pump(const Duration(minutes: 1));
      expect(link.ops('attach'), hasLength(2), reason: 'no more asking');
      expect(screenText(t.terminal), '\$');
      t.dispose();
    });

    testWidgets('says so after a while, and asks less often', (tester) async {
      final link = FakeTermLink();
      final t = PdTerminal(link: link, id: 't1');
      link.scrollback('t1', '');
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(seconds: 2));
        link.scrollback('t1', '');
      }
      expect(t.wait, TermWait.silent);
      final asked = link.ops('attach').length;
      await tester.pump(const Duration(seconds: 9));
      expect(link.ops('attach'), hasLength(asked));
      await tester.pump(const Duration(seconds: 1));
      expect(link.ops('attach'), hasLength(asked + 1));
      link.scrollback('t1', '\$ ls');
      expect(t.wait, TermWait.none);
      expect(screenText(t.terminal), '\$ ls');
      t.dispose();
    });

    testWidgets('stops asking when the link closes, off screen and when closed', (tester) async {
      final link = FakeTermLink();
      final t = PdTerminal(link: link, id: 't1');
      link.scrollback('t1', '');
      link.close();
      expect(t.wait, TermWait.none);
      link.open();
      link.scrollback('t1', '');
      t.sleep();
      final asked = link.ops('attach').length;
      await tester.pump(const Duration(minutes: 1));
      expect(link.ops('attach'), hasLength(asked));
      t.resumed();
      link.scrollback('t1', '');
      t.dispose();
      await tester.pump(const Duration(minutes: 1));
      expect(link.ops('attach'), hasLength(asked + 1));
    });

    testWidgets('a running terminal is never asked again', (tester) async {
      final link = FakeTermLink();
      final t = PdTerminal(link: link, id: 't1');
      link.scrollback('t1', '\$ ');
      link.scrollback('t1', '');
      expect(t.wait, TermWait.none);
      await tester.pump(const Duration(minutes: 1));
      expect(link.ops('attach'), hasLength(1));
      t.dispose();
    });
  });

  group('scrollback and output', () {
    test('queries inside a replay get no answer typed back (verifier W3)', () {
      final link = FakeTermLink();
      final t = PdTerminal(link: link, id: 't1');
      // A cursor-position and a device-attributes query left in the ring by
      // a shell prompt: the screen answers them, but that must not reach
      // the program as input.
      link.scrollback('t1', '\$ \x1b[6n\x1b[c');
      expect(link.ops('input'), isEmpty);
      // A live query still gets its answer.
      link.output('t1', '\x1b[6n');
      expect(link.ops('input'), hasLength(1));
      t.dispose();
    });

    test('a scrollback replaces the screen: no duplicated text after a re-attach', () {
      final link = FakeTermLink();
      final t = PdTerminal(link: link, id: 't1');
      link.scrollback('t1', '\$ echo hi\r\nhi\r\n\$ ');
      expect(screenText(t.terminal), contains('hi'));
      final first = t.terminal;
      // The companion restarts: the app re-attaches and gets the same ring.
      link.close();
      link.open();
      link.scrollback('t1', '\$ echo hi\r\nhi\r\n\$ ');
      expect(identical(first, t.terminal), isFalse);
      expect(RegExp('echo hi').allMatches(screenText(t.terminal)), hasLength(1));
      expect(t.replays, 2);
      t.dispose();
    });

    test('output is appended; another terminal\'s data is ignored', () {
      final link = FakeTermLink();
      final t = PdTerminal(link: link, id: 't1');
      link.scrollback('t1', 'one\r\n');
      link.output('t1', 'two\r\n');
      link.output('t2', 'NOT MINE\r\n');
      link.scrollback('t2', 'NOT MINE EITHER');
      final s = screenText(t.terminal);
      expect(s, contains('one'));
      expect(s, contains('two'));
      expect(s, isNot(contains('MINE')));
      t.dispose();
    });

    test('a character split across frames stays whole; bad bytes do not throw', () {
      final link = FakeTermLink();
      final t = PdTerminal(link: link, id: 't1');
      final euro = [0xE2, 0x82, 0xAC]; // €
      link.output('t1', [0x61, euro[0]]);
      link.output('t1', [euro[1], euro[2], 0x62]);
      expect(screenText(t.terminal), 'a€b');
      link.output('t1', [0xFF, 0x63]);
      expect(screenText(t.terminal), 'a€b\uFFFDc');
      t.dispose();
    });

    test('a split character at the end of the ring is completed by the next output', () {
      final link = FakeTermLink();
      final t = PdTerminal(link: link, id: 't1');
      link.scrollback('t1', [0x78, 0xC3]); // x + first byte of é
      link.output('t1', [0xA9]);
      expect(screenText(t.terminal), 'xé');
      t.dispose();
    });

    test('bad base64 is ignored', () {
      final link = FakeTermLink();
      final t = PdTerminal(link: link, id: 't1');
      link.emit({'ev': 'output', 'id': 't1', 'data': '%%%'});
      link.emit({'ev': 'scrollback', 'id': 't1', 'data': 12});
      expect(t.replays, 0);
      t.dispose();
    });

    test('ANSI colours and the alternate screen are interpreted', () {
      final link = FakeTermLink();
      final t = PdTerminal(link: link, id: 't1');
      link.output('t1', '\x1b[31mred\x1b[0m');
      expect(screenText(t.terminal), 'red');
      link.output('t1', '\x1b[?1049h');
      expect(t.terminal.isUsingAltBuffer, isTrue);
      // A replay with a DEC-mode restore suffix leaves the modes set.
      link.scrollback('t1', 'x\x1b[?2004h');
      expect(t.terminal.bracketedPasteMode, isTrue);
      expect(t.terminal.isUsingAltBuffer, isFalse);
      t.dispose();
    });
  });

  group('bell', () {
    test('vibrates for a live bell, not for one inside the replay', () {
      var buzz = 0;
      final link = FakeTermLink();
      final t = PdTerminal(link: link, id: 't1', vibrate: () => buzz++);
      link.scrollback('t1', 'old\x07bells\x07');
      expect(buzz, 0);
      link.output('t1', '\x07');
      expect(buzz, 1);
      t.vibrateOnBell = false;
      link.output('t1', '\x07');
      expect(buzz, 1);
      t.dispose();
    });
  });

  group('input', () {
    test('typing sends input; view-only and offline send nothing', () {
      final link = FakeTermLink();
      final t = PdTerminal(link: link, id: 't1');
      t.terminal.textInput('ls\r');
      expect(link.inputs, ['ls\r']);
      expect(link.ops('input').single['id'], 't1');
      link.viewOnly = true;
      t.terminal.textInput('rm');
      t.key('^C');
      t.paste('x');
      expect(link.inputs, ['ls\r']);
      expect(t.canType, isFalse);
      link.viewOnly = false;
      link.online = false;
      t.terminal.textInput('q');
      expect(link.inputs, ['ls\r']);
      t.dispose();
    });

    test('the soft keyboard Return ("\\n" as text) is sent as Enter (CR); hardware Ctrl+J stays LF', () {
      // iOS: xterm's text input uses the newline action, so Return arrives
      // as the text "\n" (REL-2 simulator check: the fake shell never ran).
      final link = FakeTermLink();
      final t = PdTerminal(link: link, id: 't1');
      t.terminal.textInput('date');
      t.terminal.textInput('\n');
      t.terminal.textInput('a\r\nb\nc');
      expect(link.inputs, ['date', '\r', 'a\rb\rc']);
      t.terminal.keyInput(TerminalKey.keyJ, ctrl: true);
      expect(link.inputs.last, '\n');
      t.dispose();
    });

    test('^C from the key row sends \\x03', () {
      final link = FakeTermLink();
      final t = PdTerminal(link: link, id: 't1');
      t.key('^C');
      expect(link.ops('input').single['data'], 'Aw==');
      t.dispose();
    });

    test('esc, tab, arrows; arrows follow the cursor-key mode', () {
      final link = FakeTermLink();
      final t = PdTerminal(link: link, id: 't1');
      t.key('esc');
      t.key('tab');
      t.key('↑');
      t.key('←');
      link.output('t1', '\x1b[?1h'); // application cursor keys
      t.key('↓');
      expect(link.inputs, ['\x1b', '\t', '\x1b[A', '\x1b[D', '\x1bOB']);
      t.dispose();
    });

    test('sticky ctrl: armed for the next typed letter only', () {
      final link = FakeTermLink();
      final t = PdTerminal(link: link, id: 't1');
      var changes = 0;
      t.addListener(() => changes++);
      t.key('ctrl');
      expect(t.isArmed(TermModifier.ctrl), isTrue);
      expect(changes, 1);
      t.terminal.textInput('c');
      t.terminal.textInput('c');
      expect(link.inputs, ['\x03', 'c']);
      expect(t.isArmed(TermModifier.ctrl), isFalse);
      t.dispose();
    });

    test('a second tap disarms; alt puts ESC in front', () {
      final link = FakeTermLink();
      final t = PdTerminal(link: link, id: 't1');
      t.key('ctrl');
      t.key('ctrl');
      expect(t.isArmed(TermModifier.ctrl), isFalse);
      t.key('alt');
      t.terminal.textInput('b');
      t.key('alt');
      t.key('←');
      expect(link.inputs, ['\x1bb', '\x1b[1;3D']);
      t.dispose();
    });

    test('ctrl with a key-row key, then released', () {
      final link = FakeTermLink();
      final t = PdTerminal(link: link, id: 't1');
      t.key('ctrl');
      t.key('→');
      expect(link.inputs.single, startsWith('\x1b['));
      expect(t.isArmed(TermModifier.ctrl), isFalse);
      t.dispose();
    });

    test('paste honours bracketed paste', () {
      final link = FakeTermLink();
      final t = PdTerminal(link: link, id: 't1');
      t.paste('a b');
      link.output('t1', '\x1b[?2004h');
      t.paste('line1\nline2');
      expect(link.inputs, ['a b', '\x1b[200~line1\nline2\x1b[201~']);
      t.dispose();
    });

    test('keySequence', () {
      expect(keySequence('↑'), '\x1b[A');
      expect(keySequence('↑', appCursor: true), '\x1bOA');
      expect(keySequence('→', ctrl: true), '\x1b[1;5C');
      expect(keySequence('home', ctrl: true, alt: true), '\x1b[1;7H');
      expect(keySequence('pgdn'), '\x1b[6~');
      expect(keySequence('pgup', alt: true), '\x1b[5;3~');
      expect(keySequence('tab', alt: true), '\x1b\t');
      expect(keySequence('↵'), '\r');
      expect(keySequence('nope'), isNull);
    });

    test('applyModifiers', () {
      expect(applyModifiers('a', ctrl: true, alt: false), '\x01');
      expect(applyModifiers('Z', ctrl: true, alt: false), '\x1a');
      expect(applyModifiers('[', ctrl: true, alt: false), '\x1b');
      expect(applyModifiers(' ', ctrl: true, alt: false), '\x00');
      expect(applyModifiers('?', ctrl: true, alt: false), '\x7f');
      expect(applyModifiers('ab', ctrl: true, alt: false), 'ab');
      expect(applyModifiers('x', ctrl: false, alt: true), '\x1bx');
      expect(applyModifiers('c', ctrl: true, alt: true), '\x1b\x03');
    });
  });

  group('resize', () {
    testWidgets('one resize 250 ms after the size settles', (tester) async {
      final link = FakeTermLink();
      final t = PdTerminal(link: link, id: 't1');
      await tester.pump(const Duration(milliseconds: 300));
      expect(link.ops('resize'), [
        {'op': 'resize', 'id': 't1', 'cols': 80, 'rows': 24},
      ]);
      link.sent.clear();
      // A rotation: several sizes in a row, one message.
      t.terminal.resize(100, 30);
      await tester.pump(const Duration(milliseconds: 100));
      t.terminal.resize(120, 40);
      await tester.pump(const Duration(milliseconds: 249));
      expect(link.ops('resize'), isEmpty);
      await tester.pump(const Duration(milliseconds: 1));
      expect(link.ops('resize'), [
        {'op': 'resize', 'id': 't1', 'cols': 120, 'rows': 40},
      ]);
      // The same size again: nothing.
      t.terminal.resize(120, 40);
      await tester.pump(const Duration(milliseconds: 300));
      expect(link.ops('resize'), hasLength(1));
      t.dispose();
    });

    testWidgets('every attach sends the size again (the TUI redraws)', (tester) async {
      final link = FakeTermLink();
      final t = PdTerminal(link: link, id: 't1');
      await tester.pump(const Duration(milliseconds: 300));
      link.close();
      link.open();
      await tester.pump(const Duration(milliseconds: 300));
      expect(link.ops('resize'), hasLength(2));
      // A replay keeps the size and sends nothing new by itself.
      link.scrollback('t1', 'x');
      await tester.pump(const Duration(milliseconds: 300));
      expect(link.ops('resize'), hasLength(2));
      expect(t.terminal.viewWidth, 80);
      t.dispose();
    });

    testWidgets('clamped to 500 x 300', (tester) async {
      final link = FakeTermLink();
      final t = PdTerminal(link: link, id: 't1');
      t.terminal.resize(900, 400);
      await tester.pump(const Duration(milliseconds: 300));
      expect(link.ops('resize').last, {'op': 'resize', 'id': 't1', 'cols': 500, 'rows': 300});
      t.dispose();
    });

    testWidgets('never when view-only', (tester) async {
      final link = FakeTermLink(viewOnly: true);
      final t = PdTerminal(link: link, id: 't1');
      t.terminal.resize(50, 20);
      await tester.pump(const Duration(milliseconds: 300));
      expect(link.ops('attach'), hasLength(1));
      expect(link.ops('resize'), isEmpty);
      t.dispose();
    });

    testWidgets('a disposed terminal sends no late resize', (tester) async {
      final link = FakeTermLink();
      final t = PdTerminal(link: link, id: 't1');
      t.dispose();
      await tester.pump(const Duration(milliseconds: 300));
      expect(link.ops('resize'), isEmpty);
    });
  });

  group('detach', () {
    test('the last view detaches; listeners are removed', () {
      final link = FakeTermLink();
      final a = PdTerminal(link: link, id: 't1');
      final b = PdTerminal(link: link, id: 't1');
      expect(link.attachments.count('t1'), 2);
      a.dispose();
      expect(link.ops('detach'), isEmpty);
      b.dispose();
      expect(link.ops('detach'), [
        {'op': 'detach', 'id': 't1'},
      ]);
      expect(link.listeners('output'), 0);
      expect(link.listeners('scrollback'), 0);
      expect(link.listeners('open'), 0);
    });

    test('offline: nothing to send, the count still drops', () {
      final link = FakeTermLink();
      final t = PdTerminal(link: link, id: 't1');
      link.online = false;
      t.dispose();
      expect(link.ops('detach'), isEmpty);
      expect(link.attachments.count('t1'), 0);
    });
  });
}
