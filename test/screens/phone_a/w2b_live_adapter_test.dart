// W2-B: the live adapter (home_live.dart) over the sessions data (W2-A),
// with a fake link and a fixed snapshot.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/data/sync/models.dart' show Json;
import 'package:playdown_mobile/features/sessions/data/link_port.dart';
import 'package:playdown_mobile/features/sessions/data/models.dart';
import 'package:playdown_mobile/features/sessions/data/providers.dart';
import 'package:playdown_mobile/features/sessions/ui/phone/home_live.dart';
import 'package:playdown_mobile/features/sessions/ui/phone/home_models.dart' as home;
import 'package:playdown_mobile/features/sessions/ui/phone/home_port.dart';

class FakeLink implements SessionLink {
  FakeLink({this.viewOnly = false, this.online = true});

  final bool viewOnly;
  final bool online;
  final sent = <Json>[];
  final handlers = <String, List<void Function(Json)>>{};
  Object? Function(String cmd, Json args)? onRpc;

  /// Answers `ui_history` (null: no answer).
  Json? Function(Json op)? historyReply;

  @override
  LinkStatus get status => LinkStatus(state: online ? LinkState.up : LinkState.down, viewOnly: viewOnly);

  @override
  Stream<LinkStatus> get statusChanges => const Stream.empty();

  @override
  bool send(Json obj) {
    if (!online) return false;
    sent.add(obj);
    if (obj['op'] == 'ui_history' && historyReply != null) {
      final reply = historyReply!(obj);
      if (reply != null) {
        scheduleMicrotask(() {
          for (final h in List.of(handlers['ui_history'] ?? const <void Function(Json)>[])) {
            h(reply);
          }
        });
      }
    }
    return true;
  }

  @override
  void Function() on(String ev, void Function(Json ev) fn) {
    handlers.putIfAbsent(ev, () => []).add(fn);
    return () => handlers[ev]?.remove(fn);
  }

  @override
  Future<Object?> rpc(String cmd, Json args, {Duration timeout = const Duration(seconds: 30)}) async {
    final r = onRpc?.call(cmd, args);
    if (r is LinkError) throw r;
    return r;
  }
}

const officeRoot = '/Users/me/work/main';

SessionsSnapshot snapshot() => SessionsSnapshot(
  computers: [
    ComputerSessions(
      id: 'office',
      name: 'Office Mac',
      state: LinkState.up,
      playdown: true,
      home: '/Users/me',
      kind: 'tailscale',
      folders: const [
        LiveFolder(
          key: FolderKey('office', officeRoot),
          ws: 'main',
          name: 'main',
          path: '~/work/main',
          computerName: 'Office Mac',
          sessions: 2,
          blocked: 1,
        ),
      ],
      sessions: const [
        LiveSession(
          key: SessionKey('office', 'c1'),
          label: 'fix login',
          rawStatus: 'blocked',
          chat: true,
          ws: 'main',
          computerName: 'Office Mac',
          root: officeRoot,
          pending: PendingRequest(req: 'p1', name: 'Bash', verb: 'Run', cmd: 'pnpm test'),
        ),
        LiveSession(
          key: SessionKey('office', 't1'),
          label: 'dev server',
          rawStatus: 'working',
          chat: false,
          ws: 'main',
          computerName: 'Office Mac',
          root: officeRoot,
          workflow: WorkflowProgress(name: 'ship', current: 2, of: 4, elapsed: Duration(minutes: 3)),
        ),
      ],
    ),
    const ComputerSessions(id: 'view', name: 'Viewer', state: LinkState.up, viewOnly: true, kind: 'lan'),
    const ComputerSessions(id: 'gone', name: 'Gone', state: LinkState.refused),
  ],
);

ProviderContainer container({required Map<String, FakeLink> links, bool live = true}) {
  final c = ProviderContainer(
    overrides: [
      ...phoneHomeLiveOverrides,
      sessionsLiveProvider.overrideWithValue(live),
      sessionsSnapshotProvider.overrideWith(() => SessionsSnapshotNotifier(snapshot())),
      sessionLinkOfProvider.overrideWithValue((cid) => links[cid] ?? FakeLink(online: false)),
      pendingPeekProvider.overrideWith((ref, key) async => null),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  test('computers: online, view only, link label; a revoked one is left out', () {
    final c = container(links: {});
    final list = c.read(phoneHomeComputersProvider);
    expect([for (final x in list) x.id], ['office', 'view']);
    expect(list[0].linkLabel, 'Tailscale');
    expect(list[0].canStart, isTrue);
    expect(list[1].linkLabel, 'Wi-Fi');
    expect(list[1].viewOnly, isTrue);
    expect(list[1].canStart, isFalse);
    expect(c.read(phoneCanWriteProvider), isTrue);
  });

  test('folders: open windows, then folders used from this phone', () async {
    final c = container(links: {});
    expect(c.read(phoneHomeFoldersProvider).single.open, isTrue);
    await c.read(sessionsLocalProvider).rememberFolder('office', '/Users/me/work/old');
    final list = c.read(phoneHomeFoldersProvider);
    expect([for (final f in list) f.root], [officeRoot, '/Users/me/work/old']);
    expect(list[0].ws, 'main');
    expect(list[0].path, '~/work/main');
    expect(list[0].needsYou, 1);
    expect(list[1].open, isFalse);
    expect(list[1].recent, isTrue);
    expect(list[1].path, '~/work/old');
  });

  test('sessions: pending request and workflow carried over', () {
    final c = container(links: {});
    final list = c.read(phoneHomeSessionsProvider);
    final chat = list.firstWhere((s) => s.id == 'c1');
    expect(chat.status, SessionStatus.needsYou);
    expect(chat.chat, isTrue);
    expect(chat.folder, const home.FolderRef('office', officeRoot));
    expect(chat.pending!.simple, isTrue);
    expect(chat.pending!.tool, 'Bash');
    expect(chat.pending!.cmd, 'pnpm test');
    final term = list.firstWhere((s) => s.id == 't1');
    expect(term.kind, SessionKind.terminal);
    expect(term.workflow!.total, 4);
    expect(term.workflow!.fraction, 0.5);
    expect(c.read(phoneNeedsYouCountProvider), 1);
  });

  test('not live: the design fixtures and the mock port', () {
    final c = container(links: {}, live: false);
    expect(c.read(phoneSessionsPortProvider).live, isFalse);
    expect(c.read(phoneHomeComputersProvider), isNotEmpty);
    expect(c.read(phoneHomeComputersProvider).any((x) => x.id == 'office'), isFalse);
  });

  test('allow / deny send ui_allow / ui_deny; view only is refused', () async {
    final office = FakeLink();
    final c = container(links: {'office': office, 'view': FakeLink(viewOnly: true)});
    final port = c.read(phoneSessionsPortProvider);
    expect(port.live, isTrue);
    await port.allow('office', 'c1', 'p1');
    await port.deny('office', 'c1', 'p1');
    expect([for (final o in office.sent) '${o['op']} ${o['id']} ${o['req']}'], ['ui_allow c1 p1', 'ui_deny c1 p1']);
    await expectLater(port.allow('view', 'x', 'r'), throwsA(isA<home.SessionsActionError>()));
  });

  test('history by window; rows map to entries (open = rid)', () async {
    final office = FakeLink()
      ..historyReply = (op) => {
        'ev': 'ui_history',
        'cwd': officeRoot,
        'q': op['q'],
        'more': true,
        'sessions': [
          {'id': 'h1', 't': 'Fix login', 'p': 'last', 'f': 'first', 'm': 1766600000, 'c': 12, 'br': 'main'},
          {'id': 'h2', 't': '', 'p': '', 'm': 1766500000, 'rid': 'c1'},
        ],
      };
    final c = container(links: {'office': office});
    final port = c.read(phoneSessionsPortProvider);
    final folder = c.read(phoneHomeFoldersProvider).single;
    final page = await port.history(folder);
    expect(office.sent.single['ws'], 'main');
    expect(office.sent.single.containsKey('cwd'), isFalse);
    expect(page.more, isTrue);
    expect(page.entries.map((e) => e.id), ['h1', 'h2']);
    expect(page.entries[0].firstPrompt, 'first');
    expect(page.entries[0].count, 12);
    expect(page.entries[0].modified, DateTime.fromMillisecondsSinceEpoch(1766600000 * 1000));
    expect(page.entries[1].open, isTrue);
    expect(page.entries[1].openId, 'c1');
  });

  test('history of a closed folder asks by cwd; an older desktop answer is filtered for find', () async {
    final office = FakeLink()
      ..historyReply = (op) => {
        'ev': 'ui_history',
        'cwd': '/Users/me/work/old',
        'sessions': [
          {'id': 'a', 't': 'Payments refactor', 'm': 1766600000},
          {'id': 'b', 't': 'Docs', 'm': 1766600000},
        ],
      };
    final c = container(links: {'office': office});
    final port = c.read(phoneSessionsPortProvider);
    const closed = home.HomeFolder(computerId: 'office', root: '/Users/me/work/old', name: 'old', recent: true);
    final page = await port.history(closed, find: 'payments', before: DateTime.fromMillisecondsSinceEpoch(1766000000000));
    final op = office.sent.single;
    expect(op['cwd'], '/Users/me/work/old');
    expect(op['find'], 'payments');
    expect(op['before'], 1766000000);
    expect(page.entries.map((e) => e.id), ['a']);
  });

  test('history errors: view only by path and offline map to an action error', () async {
    final c = container(links: {'office': FakeLink(viewOnly: true)});
    final port = c.read(phoneSessionsPortProvider);
    const closed = home.HomeFolder(computerId: 'office', root: '/x', name: 'x');
    await expectLater(port.history(closed), throwsA(isA<home.SessionsActionError>()));
    final c2 = container(links: {'office': FakeLink(online: false)});
    await expectLater(
      c2.read(phoneSessionsPortProvider).history(c2.read(phoneHomeFoldersProvider).first),
      throwsA(isA<home.SessionsActionError>()),
    );
  });

  test('openFolder: the open window, else workspace_open; errors become text', () async {
    final office = FakeLink()
      ..onRpc = (cmd, args) => cmd == 'workspace_open' ? const LinkError('no such folder') : null;
    final c = container(links: {'office': office});
    final port = c.read(phoneSessionsPortProvider);
    expect(await port.openFolder('office', officeRoot), 'main');
    await expectLater(
      port.openFolder('office', '/nope'),
      throwsA(isA<home.SessionsActionError>().having((e) => e.text, 'text', 'There is no folder /nope on Office Mac.')),
    );
  });

  test('listDir: folders only; an older desktop gives null', () async {
    final office = FakeLink()
      ..onRpc = (cmd, args) => [
        {'name': 'b', 'path': '/Users/me/b', 'is_dir': true},
        {'name': 'a.txt', 'path': '/Users/me/a.txt', 'is_dir': false},
        {'name': 'a', 'path': '/Users/me/a', 'is_dir': true},
      ];
    final c = container(links: {'office': office, 'view': FakeLink()..onRpc = (_, _) => const LinkError('unknown command')});
    final port = c.read(phoneSessionsPortProvider);
    final rows = await port.listDir('office', '/Users/me');
    expect(rows!.map((e) => e.name), ['a', 'b']);
    expect(await port.listDir('view', '/'), isNull);
  });

  test('home folder and remember folder', () async {
    final c = container(links: {});
    final port = c.read(phoneSessionsPortProvider);
    expect(port.home('office'), '/Users/me');
    expect(port.home('view'), isNull);
    port.rememberFolder('office', '/Users/me/typed');
    await Future<void>.delayed(Duration.zero);
    expect(c.read(recentFoldersProvider('office')), ['/Users/me/typed']);
  });
}
