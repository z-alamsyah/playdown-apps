// The session screen shell's data (SESS-7): rows → sessions, names, the
// P4a switcher, presence, the actions' protocol ops.
// Owner: W2-C (session screen).

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/models.dart';
import 'package:playdown_mobile/features/session/data/session_actions.dart';
import 'package:playdown_mobile/features/session/data/session_shell.dart';

import 'support.dart';

ShellSession _s(String c, String id, String name, {String? cn, SessionStatus st = SessionStatus.idle}) =>
    ShellSession(computer: c, id: id, name: name, kind: ShellKind.terminal, status: st, computerName: cn);

void main() {
  group('rows', () {
    test('display name = custom || title || label (|| id)', () {
      expect(sessionDisplayName(row('t1', label: 'Terminal 1', title: 'vim', custom: 'build')), 'build');
      expect(sessionDisplayName(row('t1', label: 'Terminal 1', title: 'vim')), 'vim');
      expect(sessionDisplayName(row('t1', label: 'Terminal 1', custom: '')), 'Terminal 1');
      expect(sessionDisplayName(row('t9')), 't9');
    });

    test('status: blocked → needs you, working → working, idle / done → idle', () {
      expect(sessionStatusOf('blocked'), SessionStatus.needsYou);
      expect(sessionStatusOf('working'), SessionStatus.working);
      expect(sessionStatusOf('idle'), SessionStatus.idle);
      expect(sessionStatusOf('done'), SessionStatus.idle);
      expect(sessionStatusOf('???'), SessionStatus.idle);
      expect(sessionDot(SessionStatus.needsYou), Dot.ask);
      expect(sessionDot(SessionStatus.working), Dot.run);
      expect(sessionDot(SessionStatus.idle), Dot.off);
    });

    test('a row with its folder, kind and badge', () {
      final s = shellSessionFromRow(
        row('c1', label: 'Claude', title: 'Wave 2 build', status: 'working', chat: true, ws: 'win-1'),
        computer: 'mb',
        computerName: 'Office Mac',
        workspaces: [workspace('main', '/Users/me/proj'), workspace('win-1', '/Users/me/web-app')],
      )!;
      expect(s.key, const SessionKey('mb', 'c1'));
      expect(s.name, 'Wave 2 build');
      expect(s.kind, ShellKind.chat);
      expect(s.badge, 'UI');
      expect(s.status, SessionStatus.working);
      expect(s.folder, 'web-app');
      expect(s.root, '/Users/me/web-app');
      expect(sessionWhereLine(s), 'Office Mac · web-app');
      expect(sessionWhereLine(s, offline: true), 'Office Mac · web-app · offline');

      final t = shellSessionFromRow(row('t1', label: 'Terminal 1', ws: 'win-9'), computer: 'mb')!;
      expect(t.kind, ShellKind.terminal);
      expect(t.badge, isNull);
      expect(t.agent, 'Claude');
      String agent(String label) => shellSessionFromRow(row('c2', label: label, chat: true), computer: 'mb')!.agent;
      expect((agent('Claude'), agent('OpenCode'), agent('')), ('Claude', 'OpenCode', 'Claude'));
      expect(t.folder, isNull);
      expect(sessionWhereLine(t, computerName: 'Office Mac'), 'Office Mac');
      expect(shellSessionFromRow({'label': 'no id'}, computer: 'mb'), isNull);
    });
  });

  group('switcher (P4a)', () {
    final all = [
      _s('mb', 'c1', 'Project module revamp', cn: 'MacBook Kerja', st: SessionStatus.needsYou),
      _s('mb', 'c2', 'Wave 2 build', cn: 'MacBook Kerja', st: SessionStatus.working),
      _s('mini', 'c1', 'Release notes', cn: 'Mac mini', st: SessionStatus.needsYou),
      _s('mini', 't1', 'claude', cn: 'Mac mini', st: SessionStatus.working),
    ];

    test('another computer’s sessions say which; the current one is selected', () {
      final sw = buildSwitcher(all, const SessionKey('mb', 'c2'));
      expect(sw.count, 4);
      expect(sw.chips.map((c) => c.label), ['Project module revamp', 'Wave 2 build', 'Release notes · Mac mini', 'claude · Mac mini']);
      expect(sw.chips.map((c) => c.dot), [Dot.ask, Dot.run, Dot.ask, Dot.run]);
      expect(sw.chips.map((c) => c.selected), [false, true, false, false]);
      expect(sw.previous, const SessionKey('mb', 'c1'));
      expect(sw.next, const SessionKey('mini', 'c1'));
    });

    test('the same id on two computers is two sessions; from the other side the suffix flips', () {
      final sw = buildSwitcher(all, const SessionKey('mini', 'c1'));
      expect(sw.chips.where((c) => c.selected).single.label, 'Release notes');
      expect(sw.chips.first.label, 'Project module revamp · MacBook Kerja');
    });

    test('no wrap at the ends; nothing selected when the session is not listed', () {
      expect(buildSwitcher(all, const SessionKey('mb', 'c1')).previous, isNull);
      expect(buildSwitcher(all, const SessionKey('mini', 't1')).next, isNull);
      final gone = buildSwitcher(all, const SessionKey('mb', 'gone'));
      expect(gone.chips.any((c) => c.selected), isFalse);
      expect(gone.previous, isNull);
      expect(gone.next, isNull);
      expect(buildSwitcher(const [], const SessionKey('mb', 'x')).count, 0);
    });
  });

  test('presence: listed / offline / waiting / closed / missing', () {
    expect(shellPresence(listed: true, online: false, seen: false, waited: false), ShellPresence.listed);
    expect(shellPresence(listed: false, online: false, seen: true, waited: true), ShellPresence.offline);
    expect(shellPresence(listed: false, online: true, seen: false, waited: false), ShellPresence.waiting);
    expect(shellPresence(listed: false, online: true, seen: false, waited: true), ShellPresence.missing);
    expect(shellPresence(listed: false, online: true, seen: true, waited: false), ShellPresence.closed);
  });

  test('actions send the protocol ops', () {
    final sent = <(String, Map<String, Object?>)>[];
    final a = LinkShellActions((c, op) {
      sent.add((c, op));
      return true;
    });
    const k = SessionKey('mb', 't1');
    expect(a.rename(k, '  my build\n'), isTrue); // cleaned by the sessions data (W2-A)
    expect(a.rename(k, ''), isTrue);
    expect(a.rename(k, 'x' * 2000), isFalse);
    a.stop(const SessionKey('mb', 'c2'), ShellKind.chat);
    a.stop(k, ShellKind.terminal);
    a.close(k);
    expect([for (final e in sent) [e.$1, e.$2]], [
      ['mb', {'op': 'rename', 'id': 't1', 'name': 'my build'}],
      ['mb', {'op': 'rename', 'id': 't1', 'name': ''}],
      ['mb', {'op': 'ui_interrupt', 'id': 'c2'}],
      ['mb', {'op': 'input', 'id': 't1', 'data': 'Aw=='}],
      ['mb', {'op': 'close', 'id': 't1'}],
    ]);
  });
}
