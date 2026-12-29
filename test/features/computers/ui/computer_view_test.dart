// Text and state rules of the computer cards (COMP-1, PAIR-4, PAIR-5 UI).
// Owner: W1-D.

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/data/mock/fixtures.dart';
import 'package:playdown_mobile/data/models.dart';
import 'package:playdown_mobile/features/computers/ui/computer_view.dart';
import 'package:playdown_mobile/features/computers/ui/cubits.dart';

import 'support.dart';

void main() {
  final now = DateTime(2026, 12, 25, 14, 4);

  group('ComputerView.live', () {
    test('online over Tailscale: the design lines', () {
      final v = ComputerView.live(
        saved(),
        up(
          sessions: [
            {'id': 'a', 'status': 'blocked'},
            {'id': 'b', 'status': 'working'},
            {'id': 'c', 'status': 'idle'},
            {'id': 'd', 'status': 'done'},
            {'id': 'e', 'status': 'idle'},
          ],
          workspaces: [ws('win-1', '/Users/me/work/web-app'), ws('win-2', '/Users/me/oss/playdown'), ws('win-3', '/x')],
        ),
        now: now,
      );
      expect(v.phase, LinkPhase.online);
      expect(v.statusLine, 'Connected · Tailscale · Full access');
      expect(v.shortStatus, 'Tailscale · Full access');
      expect(v.detailLine, 'Connected through Tailscale · Full access · Companion 0.7.0');
      expect(v.summary, '5 sessions · 1 needs you · 3 projects');
      expect(v.dot, Dot.ok);
      expect(v.canRetry, isFalse);
    });

    test('online over Wi-Fi, view only from hello (store said full)', () {
      final v = ComputerView.live(saved(), up(addr: '192.168.1.20:7423', kind: 'lan', viewOnly: true), now: now);
      expect(v.statusLine, 'Wi-Fi, not encrypted · View only');
      expect(v.viewOnly, isTrue);
      expect(v.summary, '0 sessions · 0 projects');
    });

    test('the kind falls back to the saved address kind', () {
      final v = ComputerView.live(saved(), up(addr: '192.168.1.20:7423', kind: null), now: now);
      expect(v.statusLine, 'Wi-Fi, not encrypted · Full access');
    });

    test('offline since the last time it was heard (store access)', () {
      final v = ComputerView.live(
        saved(access: 'view', lastOnline: DateTime(2026, 12, 25, 13, 10)),
        const LinkStatus(state: LinkState.down, error: 'connection refused'),
        now: now,
      );
      expect(v.phase, LinkPhase.offline);
      expect(v.statusLine, 'Offline since 13:10 · View only');
      expect(v.shortStatus, 'Offline · View only');
      expect(v.detailLine, 'Offline since 13:10 · View only');
      expect(v.summary, '');
      expect(v.canRetry, isTrue);
      expect(v.dot, Dot.off);
    });

    test('the link\'s lastOnline wins over the stored one; another day shows the date', () {
      final v = ComputerView.live(
        saved(lastOnline: DateTime(2026, 12, 20, 8)),
        LinkStatus(state: LinkState.down, lastOnline: DateTime(2026, 12, 24, 22, 5)),
        now: now,
      );
      expect(v.statusLine, 'Offline since 24 Dec 22:05 · Full access');
    });

    test('never heard: "Offline · access"', () {
      final v = ComputerView.live(saved(), const LinkStatus(state: LinkState.idle), now: now);
      expect(v.statusLine, 'Offline · Full access');
    });

    test('connecting (first attempt) vs retrying after a failure', () {
      final first = ComputerView.live(saved(), const LinkStatus(state: LinkState.connecting), now: now);
      expect(first.phase, LinkPhase.connecting);
      expect(first.statusLine, 'Connecting…');
      expect(first.canRetry, isFalse);
      final again = ComputerView.live(saved(), const LinkStatus(state: LinkState.connecting, error: 'timeout'), now: now);
      expect(again.phase, LinkPhase.offline);
    });

    test('removed (401): never retried', () {
      final v = ComputerView.live(saved(), const LinkStatus(state: LinkState.refused, error: 'revoked'), now: now);
      expect(v.phase, LinkPhase.removed);
      expect(v.statusLine, 'Removed');
      expect(v.canRetry, isFalse);
      expect(v.removed, isTrue);
    });

    test('alias wins; blank alias is ignored', () {
      expect(ComputerView.live(saved(alias: 'Work'), up(), now: now).name, 'Work');
      expect(ComputerView.live(saved(alias: '  '), up(), now: now).name, 'MacBook Kerja');
    });

    test('companion version: hello first, then the stored one', () {
      final v = ComputerView.live(saved(version: '0.6.0'), up(version: ''), now: now);
      expect(v.version, '0.6.0');
      expect(v.detailLine, 'Connected through Tailscale · Full access · Companion 0.6.0');
    });
  });

  test('ComputerView.fromMock reproduces the design', () {
    final mb = ComputerView.fromMock(Mock.macbook);
    expect(mb.statusLine, 'Connected · Tailscale · Full access');
    expect(mb.detailLine, Mock.macbookDetailLine);
    expect(mb.summary, '5 sessions · 1 needs you · 3 projects');
    final linux = ComputerView.fromMock(Mock.linuxBox);
    expect(linux.statusLine, 'Offline since 13:10 · View only');
    expect(linux.viewOnly, isTrue);
    expect(linux.canRetry, isTrue);
    expect(ComputerView.fromMock(Mock.macMini).detailLine, 'Connected through Wi-Fi · Full access · Companion 0.7.0');
  });

  group('helpers', () {
    test('kindLabel', () {
      expect(kindLabel('tailscale'), 'Tailscale');
      expect(kindLabel('lan'), 'Wi-Fi');
      expect(kindLabel('https'), 'HTTPS');
      expect(kindLabel('x'), '');
    });

    test('shortPath and folderName', () {
      expect(shortPath('/Users/me/work/web-app'), '~/work/web-app');
      expect(shortPath('/home/me/dotfiles'), '~/dotfiles');
      expect(shortPath('/Users/me'), '~');
      expect(shortPath('/opt/src'), '/opt/src');
      expect(folderName('~/work/web-app'), 'web-app');
      expect(folderName(r'C:\src\app'), 'app');
    });

    test('computerSummary singulars', () {
      expect(computerSummary(sessions: 1, needsYou: 0, projects: 1), '1 session · 1 project');
    });

    test('ProjectView lines (P7 / T5)', () {
      final p = ProjectView.fromMock(Mock.webApp);
      expect(p.branchLine, 'feat/chats · 4 sessions · 1 needs you');
      expect(p.pathLine, '~/work/web-app · feat/chats');
      expect(p.sessionsLine, '4 sessions · 1 needs you');
      expect(ProjectView.fromMock(Mock.playdownMb).branchLine, 'main · 1 session');
      expect(ProjectView.fromMock(Mock.apiGateway).pathLine, '~/work/api-gateway · recent');
      final w = ProjectView.fromWorkspace(ws('win-1', '/Users/me/work/web-app', sessions: 2, blocked: 1));
      expect(w.path, '~/work/web-app');
      expect(w.branchLine, '2 sessions · 1 needs you');
      expect(w.ws, 'win-1');
    });

    test('sessionFromRow: name and status mapping', () {
      final s = sessionFromRow({'id': 's1', 'label': 'zsh', 'title': 'Build', 'custom': '', 'status': 'blocked', 'kind': 'claude-ui', 'ws': 'win-1'}, 'mb');
      expect(s.title, 'Build');
      expect(s.status, SessionStatus.needsYou);
      expect(s.kind, SessionKind.agent);
      expect(s.badge, 'UI');
      expect(s.folderId, 'win-1');
      final t = sessionFromRow({'id': 's2', 'label': 'zsh', 'custom': 'Mine', 'status': 'done'}, 'mb');
      expect(t.title, 'Mine');
      expect(t.status, SessionStatus.idle);
      expect(t.kind, SessionKind.terminal);
      expect(sessionFromRow({'id': 's3', 'label': 'x', 'status': 'working'}, 'mb').status, SessionStatus.working);
    });

    test('kindFor: saved kind, else derived', () {
      final c = saved();
      expect(kindFor(c, '100.88.14.7:7423'), 'tailscale');
      expect(kindFor(c, ''), '');
      expect(kindFor(saved(addrs: const []), '100.64.0.9:7423'), 'tailscale');
      expect(kindFor(saved(addrs: const []), '192.168.1.5:7423'), 'lan');
    });
  });
}

