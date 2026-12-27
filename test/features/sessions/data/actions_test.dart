import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/sessions/data/actions.dart';
import 'package:playdown_mobile/features/sessions/data/history.dart';
import 'package:playdown_mobile/features/sessions/data/index.dart';
import 'package:playdown_mobile/features/sessions/data/local_store.dart';
import 'package:playdown_mobile/features/sessions/data/models.dart';

import 'fakes.dart';

void main() {
  late FakeSessionLink a;
  late SessionsIndex index;
  late SessionsLocal local;
  late SessionActions actions;

  setUp(() async {
    a = FakeSessionLink();
    local = SessionsLocal(MemoryPrefsStore());
    index = SessionsIndex(linkOf: (_) => a, local: local)..setComputers(const [IndexComputer(id: 'A', name: 'Office Mac')]);
    actions = SessionActions(
      linkOf: (_) => a,
      snapshot: () => index.current,
      snapshots: index.snapshots,
      local: local,
      expectWait: const Duration(milliseconds: 200),
      openWait: const Duration(milliseconds: 200),
    );
    a.up();
    a.workspaces([wsRow('main', '/p/main'), wsRow('win-1', '/p/one')]);
    a.sessions([row('t1', 'idle', 'main'), row('c1', 'blocked', 'main', chat: true), row('t3', 'idle', 'win-1')]);
    await settle();
  });

  tearDown(() => index.dispose());

  /// The fake desktop adds a row when asked to open one.
  void desktopOpens(String id, {bool chat = false}) {
    a.onSend = (op) {
      if (op['op'] == 'ui_open' || op['op'] == 'open') {
        Future<void>.delayed(const Duration(milliseconds: 10), () {
          a.sessions([...a.status.sessions, row(id, 'idle', '${op['ws'] ?? 'main'}', chat: chat)]);
        });
      }
    };
  }

  test('Start agent (D-4): ui_open in that window, then the new row', () async {
    desktopOpens('c9', chat: true);
    final k = await actions.newChat('A', ws: 'win-1');
    expect(a.ops('ui_open').single, {'op': 'ui_open', 'ws': 'win-1'});
    expect(k, const SessionKey('A', 'c9'));
  });

  test('Terminal: open {ws, agent:false}, then the new row', () async {
    desktopOpens('t4');
    final k = await actions.newTerminal('A', 'main');
    expect(a.ops('open').single, {'op': 'open', 'ws': 'main', 'agent': false});
    expect(k, const SessionKey('A', 't4'));
  });

  test('expectNew: null when nothing new shows in that window in time', () async {
    final k = await actions.newTerminal('A', 'win-1');
    expect(k, isNull);
    // A new row in another window does not count.
    a.onSend = (_) => a.sessions([...a.status.sessions, row('t7', 'idle', 'main')]);
    expect(await actions.newTerminal('A', 'win-1'), isNull);
  });

  test('expectNew: the computer sent an error and no session: its words', () async {
    a.onSend = (_) => a.deliver({'ev': 'error', 'msg': 'unknown op'});
    await expectLater(
      actions.newChat('A', ws: 'main'),
      throwsA(
        isA<SessionActionError>()
            .having((e) => e.code, 'code', 'start')
            .having((e) => e.text, 'text', 'No new session showed up on Office Mac. It said: unknown op'),
      ),
    );
    expect(a.handlers('error'), 0);
  });

  test('expectNew: an error that belongs to something else does not end the wait', () async {
    a.onSend = (_) {
      a.deliver({'ev': 'error', 'msg': 'unknown op'});
      Future<void>.delayed(const Duration(milliseconds: 10), () {
        a.sessions([...a.status.sessions, row('c9', 'idle', 'main', chat: true)]);
      });
    };
    expect(await actions.newChat('A', ws: 'main'), const SessionKey('A', 'c9'));
    expect(a.handlers('error'), 0);
  });

  test('fork: the new session, or at once the reason why there is none', () async {
    desktopOpens('c7', chat: true);
    expect(await actions.fork('A', ws: 'main', row: 'c1', turnKey: 'k3'), const SessionKey('A', 'c7'));
    final op = a.ops('ui_open').single;
    expect(op['fork'], {'id': 'c1', 'k': 'k3'});
    expect(op['cid'], isA<String>());

    a.onSend = (_) {
      // Another message's answer is not this one's.
      a.deliver({'ev': 'ui_ack', 'id': 'c1', 'cid': 'other', 'ok': false, 'why': 'busy'});
      a.deliver({'ev': 'ui_ack', 'id': 'c1', 'cid': a.ops('ui_open').last['cid'], 'ok': false, 'why': 'unloaded'});
    };
    final clock = Stopwatch()..start();
    await expectLater(
      actions.fork('A', ws: 'main', row: 'c1', turnKey: 'k1'),
      throwsA(isA<SessionActionError>().having((e) => e.code, 'code', 'fork').having((e) => e.text, 'text', noForkText('unloaded'))),
    );
    expect(clock.elapsed, lessThan(actions.expectWait));
    expect(a.handlers('ui_ack'), 0);
  });

  test('expectNew: the connection is lost while waiting: offline', () async {
    a.onSend = (_) => a.down();
    await expectLater(actions.newChat('A', ws: 'main'), throwsA(SessionActionError.offline));
  });

  test('resume: an open row (rid) opens it; else ui_open {ws, resume}', () async {
    final open = HistoryEntry(id: 'aaaa', modified: DateTime(2026), rowId: 'c1');
    expect(await actions.resume('A', open, ws: 'main'), const SessionKey('A', 'c1'));
    expect(a.ops('ui_open'), isEmpty);
    desktopOpens('c5', chat: true);
    final past = HistoryEntry(id: '11111111-1111-1111-1111-111111111111', modified: DateTime(2026));
    expect(await actions.resume('A', past, ws: 'main'), const SessionKey('A', 'c5'));
    expect(a.ops('ui_open').single, {'op': 'ui_open', 'ws': 'main', 'resume': '11111111-1111-1111-1111-111111111111'});
  });

  test('rename (cleaned), close, stop chat / terminal', () {
    actions.rename(const SessionKey('A', 't1'), '  build\nlogs ');
    actions.rename(const SessionKey('A', 't1'), '');
    actions.close(const SessionKey('A', 't3'));
    actions.interrupt(const SessionKey('A', 'c1'));
    actions.interrupt(const SessionKey('A', 't1'));
    expect(a.sent, [
      {'op': 'rename', 'id': 't1', 'name': 'build logs'},
      {'op': 'rename', 'id': 't1', 'name': ''},
      {'op': 'close', 'id': 't3'},
      {'op': 'ui_interrupt', 'id': 'c1'},
      {'op': 'input', 'id': 't1', 'data': 'Aw=='},
    ]);
  });

  test('allow / deny with their options', () {
    const c1 = SessionKey('A', 'c1');
    actions.allow(c1, 'p1');
    actions.allow(c1, 'p1', always: true);
    actions.allow(c1, 'p2', mode: 'acceptEdits');
    actions.allow(c1, 'p3', answers: {'Which?': 'a, b'});
    actions.deny(c1, 'p1');
    actions.deny(c1, 'p1', message: '  not now  ');
    actions.deny(c1, 'p1', message: 'x' * 3000);
    expect(a.sent.take(6).toList(), [
      {'op': 'ui_allow', 'id': 'c1', 'req': 'p1'},
      {'op': 'ui_allow', 'id': 'c1', 'req': 'p1', 'always': true},
      {'op': 'ui_allow', 'id': 'c1', 'req': 'p2', 'mode': 'acceptEdits'},
      {'op': 'ui_allow', 'id': 'c1', 'req': 'p3', 'answers': {'Which?': 'a, b'}},
      {'op': 'ui_deny', 'id': 'c1', 'req': 'p1'},
      {'op': 'ui_deny', 'id': 'c1', 'req': 'p1', 'message': 'not now'},
    ]);
    expect((a.sent.last['message'] as String).length, maxDenyMessage);
  });

  test('view-only: every write refused here, nothing sent', () async {
    a.up(viewOnly: true);
    await settle();
    expect(() => actions.close(const SessionKey('A', 't1')), throwsA(SessionActionError.readonly));
    expect(() => actions.allow(const SessionKey('A', 'c1'), 'p1'), throwsA(SessionActionError.readonly));
    expect(() => actions.newChat('A', ws: 'main'), throwsA(SessionActionError.readonly));
    expect(a.sent, isEmpty);
  });

  test('offline / unknown computer', () async {
    a.down();
    await settle();
    expect(() => actions.close(const SessionKey('A', 't1')), throwsA(SessionActionError.offline));
    expect(() => actions.close(const SessionKey('Z', 't1')), throwsA(SessionActionError.unknown));
  });

  test('ensureWindow: the open window, else workspace_open and the listed window', () async {
    expect(await actions.ensureWindow('A', '/p/one/'), 'win-1');
    expect(a.rpcs, isEmpty);
    a.onRpc = (cmd, args) async {
      Future<void>.delayed(const Duration(milliseconds: 10), () {
        a.workspaces([...[for (final w in a.status.workspaces) wsRow(w.ws, w.root)], wsRow('win-3', '/p/new')]);
      });
      return {'ws': 'win-3', 'existing': false};
    };
    expect(await actions.ensureWindow('A', '/p/new'), 'win-3');
    expect(a.rpcs.single.$1, 'workspace_open');
    expect(a.rpcs.single.$2, {'path': '/p/new'});
    expect(local.recentFolders('A'), ['/p/new']);
    a.onRpc = (cmd, args) async => throw const LinkError('no such folder');
    expect(
      () => actions.ensureWindow('A', '/nope'),
      throwsA(isA<SessionActionError>().having((e) => e.text, 'text', 'There is no folder /nope on Office Mac.')),
    );
  });

  test('listDir: folders first, null on an older desktop', () async {
    expect(await actions.listDir('A', '/p'), isNull); // "not available remotely"
    a.onRpc = (cmd, args) async => [
      {'name': 'b.txt', 'path': '/p/b.txt', 'is_dir': false, 'size': 3},
      {'name': 'src', 'path': '/p/src', 'is_dir': true, 'items': 4},
      {'name': 'Docs', 'path': '/p/Docs', 'is_dir': true},
    ];
    expect([for (final e in (await actions.listDir('A', '/p'))!) e.name], ['Docs', 'src']);
    expect((await actions.listDir('A', '/p', foldersOnly: false))!.length, 3);
    a.onRpc = (cmd, args) async => throw const LinkError('outside the folders open in Playdown');
    expect(() => actions.listDir('A', '/etc'), throwsA(isA<SessionActionError>().having((e) => e.code, 'code', 'list')));
  });
}
