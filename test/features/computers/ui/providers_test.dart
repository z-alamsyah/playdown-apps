// Feature providers and actions of the computer screens, against fakes of
// the store (W1-B) and the links (W1-C). Owner: W1-D.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/data/mock/fixtures.dart';
import 'package:playdown_mobile/features/computers/data/computer.dart';
import 'package:playdown_mobile/features/computers/data/computer_color.dart';
import 'package:playdown_mobile/features/computers/ui/computer_view.dart';
import 'package:playdown_mobile/features/computers/ui/providers.dart';

import 'support.dart';

void main() {
  test('not wired: the mock fixtures (goldens, gallery)', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    expect(c.read(computersLiveProvider), isFalse);
    expect(c.read(computerViewsProvider).map((v) => v.name), ['MacBook Kerja', 'Mac mini', 'Linux box']);
    expect(c.read(computerProjectsProvider('macbook')).map((p) => p.name), ['web-app', 'playdown', 'api-gateway']);
    expect(c.read(computerSessionsProvider('macmini')).length, Mock.sessions.where((s) => s.computerId == 'macmini').length);
    expect(c.read(computerViewOnlyProvider('linux')), isTrue);
  });

  group('live', () {
    late FakeStore store;
    late FakeLinks links;
    late ProviderContainer c;
    final unpaired = <(String, String)>[];
    var unpairAnswer = true;

    setUp(() {
      unpaired.clear();
      unpairAnswer = true;
      store = FakeStore([saved(), saved(id: 'mini', name: 'Mac mini', addrs: const [SavedAddr(addr: '10.0.2.2:7499', kind: 'lan')])], {
        'mb': 'tok-mb',
        'mini': 'tok-mini',
      });
      links = FakeLinks()
        ..set('mb', up(workspaces: [ws('win-1', '/Users/me/work/web-app', sessions: 4, blocked: 1)]))
        ..set('mini', const LinkStatus(state: LinkState.down, error: 'refused'));
      c = ProviderContainer(
        overrides: liveOverrides(
          store,
          links,
          unpair: (sc, token) async {
            unpaired.add((sc.id, token));
            return unpairAnswer;
          },
        ),
      );
      addTearDown(c.dispose);
    });

    test('cards follow the store and the links', () async {
      final sub = c.listen(computerViewsProvider, (_, _) {}, fireImmediately: true);
      addTearDown(sub.close);
      var views = c.read(computerViewsProvider);
      expect(views.map((v) => v.statusLine), ['Connected · Tailscale · Full access', 'Offline · Full access']);
      expect(views.first.summary, '0 sessions · 1 project');

      links.set('mini', up(addr: '10.0.2.2:7499', kind: 'lan', viewOnly: true));
      await pumpEventQueue();
      views = c.read(computerViewsProvider);
      expect(views[1].statusLine, 'Connected · Wi-Fi · View only');
      expect(c.read(computerViewOnlyProvider('mini')), isTrue);

      await store.update('mb', alias: 'Work');
      await pumpEventQueue();
      expect(c.read(computerViewsProvider).first.name, 'Work');

      links.set('mb', const LinkStatus(state: LinkState.refused, error: 'revoked'));
      await pumpEventQueue();
      expect(c.read(removedComputersProvider), {'mb'});
    });

    test('projects: open windows, then folders seen before (closed now)', () async {
      final sub = c.listen(computerProjectsProvider('mb'), (_, _) {}, fireImmediately: true);
      addTearDown(sub.close);
      expect(c.read(computerProjectsProvider('mb')).map((p) => (p.name, p.open)), [('web-app', true)]);
      links.set('mb', up(workspaces: [ws('win-2', '/Users/me/oss/playdown')]));
      await pumpEventQueue();
      final list = c.read(computerProjectsProvider('mb'));
      expect(list.map((p) => (p.name, p.open, p.recent)), [('playdown', true, false), ('web-app', false, true)]);
      expect(list.last.root, '/Users/me/work/web-app');
      expect(list.last.path, '~/work/web-app');
    });

    test('sessions tab rows', () {
      links.set('mb', up(sessions: [{'id': 's1', 'label': 'zsh', 'status': 'working', 'ws': 'win-1'}]));
      expect(c.read(computerSessionsProvider('mb')).single.title, 'zsh');
    });

    test('rename, keep connected, retry', () async {
      final a = c.read(computerActionsProvider);
      await a.edit('mb', alias: '  Work  ', color: ComputerColor.teal);
      await a.setKeepConnected('mb', false);
      a.retry('mini');
      expect(store.updates, [('mb', 'Work', null), ('mb', null, false)]);
      expect(store.all.first.keepConnected, isFalse);
      expect(links.retried, ['mini']);
    });

    test('forget: self-unpair with the token (D-6), then local forget + link dropped', () async {
      final remote = await c.read(computerActionsProvider).forget('mb');
      expect(remote, isTrue);
      expect(unpaired, [('mb', 'tok-mb')]);
      expect(store.forgotten, ['mb']);
      expect(links.removed, ['mb']);
    });

    test('forget on an older companion: local only', () async {
      unpairAnswer = false;
      final remote = await c.read(computerActionsProvider).forget('mini');
      expect(remote, isFalse);
      expect(store.forgotten, ['mini']);
    });

    test('open folder: workspace_open, then waits for the window', () async {
      final a = c.read(computerActionsProvider);
      final f = a.openFolder('mb', '/Users/me/work/api');
      await pumpEventQueue();
      final (id, cmd, args) = links.rpcs.single;
      expect((id, cmd), ('mb', 'workspace_open'));
      expect(args, {'path': '/Users/me/work/api'});
      links.set('mb', up(workspaces: [ws('win-1', '/Users/me/work/web-app'), ws('win-3', '/Users/me/work/api')]));
      expect(await f, 'win-3');
    });

    test('open folder errors: "no such folder" in words, others as sent, timeout', () async {
      final a = c.read(computerActionsProvider);
      links.onRpc = (_, _, _) => Future.error(const LinkError('no such folder'));
      await expectLater(
        a.openFolder('mb', '/nope'),
        throwsA(isA<OpenFolderError>().having((e) => e.text, 'text', 'There is no folder /nope on MacBook Kerja.')),
      );
      links.onRpc = (_, _, _) => Future.error(const LinkError('the folder must be a full path'));
      await expectLater(
        a.openFolder('mb', 'rel'),
        throwsA(isA<OpenFolderError>().having((e) => e.text, 'text', 'the folder must be a full path')),
      );
      links.onRpc = null;
      await expectLater(
        a.openFolder('mb', '/Users/me/x', wait: const Duration(milliseconds: 20)),
        throwsA(isA<OpenFolderError>().having((e) => e.text, 'text', ComputerTexts.openTimeout)),
      );
    });

    test('removed dialog shown once per computer', () {
      final n = c.read(removedShownProvider.notifier);
      expect(n.claim('mb'), isTrue);
      expect(n.claim('mb'), isFalse);
    });
  });
}
