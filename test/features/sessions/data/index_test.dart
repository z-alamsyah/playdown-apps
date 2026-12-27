import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/sessions/data/index.dart';
import 'package:playdown_mobile/features/sessions/data/local_store.dart';
import 'package:playdown_mobile/features/sessions/data/models.dart';

import '../../../data/support.dart' show FakeClock;
import 'fakes.dart';

void main() {
  late FakeClock clock;
  late MemoryPrefsStore prefs;
  late SessionsLocal local;
  late Map<String, FakeSessionLink> links;
  late SessionsIndex index;

  SessionsIndex make() => SessionsIndex(linkOf: (c) => links.putIfAbsent(c, FakeSessionLink.new), local: local, clock: clock);

  setUp(() {
    clock = FakeClock(DateTime(2026, 12, 24, 14));
    prefs = MemoryPrefsStore();
    local = SessionsLocal(prefs);
    links = {};
    index = make();
    index.setComputers(const [IndexComputer(id: 'A', name: 'Office Mac'), IndexComputer(id: 'B', name: 'Studio')]);
  });

  tearDown(() => index.dispose());

  /// A as the fake desktop starts (FB: main, win-1, win-2).
  void fakeA() {
    final a = links['A']!;
    a.up(hello: {'proto': 4, 'version': '0.7.0', 'playdown': true, 'home': '/Users/zico'});
    a.workspaces([
      wsRow('main', '/Users/zico/fake/main', sessions: 4, blocked: 1, branch: 'main'),
      wsRow('win-1', '/Users/zico/fake/one', sessions: 1),
      wsRow('win-2', '/Users/zico/fake/two'),
    ]);
    a.sessions([
      row('t1', 'idle', 'main'),
      row('t2', 'working', 'main', title: 'build'),
      row('t3', 'idle', 'win-1', custom: 'logs'),
      row('c1', 'blocked', 'main', chat: true, title: 'Fix the discount bug'),
      row('c2', 'done', 'main', chat: true, title: 'Live stream demo'),
    ]);
  }

  test('SESS-1: rows of both computers, keyed by computer + id, with names, status and folders', () async {
    fakeA();
    links['B']!
      ..up()
      ..workspaces([wsRow('main', '/home/me/b/main')])
      ..sessions([row('t1', 'blocked', 'main')]);
    await settle();
    final snap = index.current;
    expect(snap.sessions.length, 6);
    expect(snap.needsYou, 2);
    final c1 = snap.session(const SessionKey('A', 'c1'))!;
    expect(c1.status, SessionStatus.needsYou);
    expect(c1.name, 'Fix the discount bug');
    expect(c1.chat, isTrue);
    expect(c1.where, 'Office Mac · main');
    expect(c1.root, '/Users/zico/fake/main');
    expect(c1.folderPath, '~/fake/main');
    expect(snap.session(const SessionKey('A', 'c2'))!.status, SessionStatus.idle); // done → Idle
    expect(snap.session(const SessionKey('A', 't3'))!.name, 'logs');
    // Same id on two computers: two sessions.
    expect(snap.session(const SessionKey('B', 't1'))!.where, 'Studio · main');
    expect(snap.session(const SessionKey('B', 't1'))!.folderPath, '~/b/main'); // fallback rewrite
    // Folders keyed by computer + root, with the branch (S-D2).
    final main = snap.folder(const FolderKey('A', '/Users/zico/fake/main'))!;
    expect(main.ws, 'main');
    expect(main.branch, 'main');
    expect(main.blocked, 1);
    expect(main.cached, isFalse);
    expect(snap.sessionsIn(main.key).length, 4);
    expect(snap.computer('A')!.home, '/Users/zico');
    expect(snap.computer('A')!.playdown, isTrue);
  });

  test('a status change moves the row into Needs you (SESS-1 acceptance)', () async {
    fakeA();
    await settle();
    expect(index.current.needsYou, 1);
    final seen = <int>[];
    final sub = index.snapshots.listen((s) => seen.add(s.needsYou));
    final a = links['A']!;
    a.sessions([for (final r in a.status.sessions) r['id'] == 't1' ? {...r, 'status': 'blocked'} : r]);
    await settle();
    expect(index.current.needsYou, 2);
    expect(index.current.session(const SessionKey('A', 't1'))!.status, SessionStatus.needsYou);
    expect(seen.last, 2);
    await sub.cancel();
  });

  test('since: unknown in the first list, the change time after, S-D1 value when sent', () async {
    fakeA();
    await settle();
    expect(index.current.session(const SessionKey('A', 't2'))!.since, isNull);
    clock.advance(const Duration(minutes: 3));
    final a = links['A']!;
    a.sessions([
      for (final r in a.status.sessions)
        if (r['id'] == 't1') {...r, 'status': 'working'} else r,
      row('t4', 'idle', 'win-2'),
      row('t5', 'working', 'main', extra: {'since': DateTime(2026, 12, 24, 13).millisecondsSinceEpoch}),
    ]);
    await settle();
    final s = index.current;
    expect(s.session(const SessionKey('A', 't1'))!.since, DateTime(2026, 12, 24, 14, 3));
    expect(s.session(const SessionKey('A', 't1'))!.timeAt(DateTime(2026, 12, 24, 14, 5)), '2m');
    expect(s.session(const SessionKey('A', 't2'))!.since, isNull); // unchanged since the baseline
    expect(s.session(const SessionKey('A', 't4'))!.since, DateTime(2026, 12, 24, 14, 3)); // new row
    expect(s.session(const SessionKey('A', 't5'))!.since, DateTime(2026, 12, 24, 13));
  });

  test('S-D1 fields: pv preview and simple check, wf progress, agent terminals', () async {
    final a = links['A']!;
    a.up();
    a.workspaces([wsRow('main', '/p/main')]);
    a.sessions([
      row('c1', 'blocked', 'main', chat: true, extra: {
        'pv': {'r': 'p1', 'n': 'Bash', 'v': 'Run', 'd': 'cargo test', 'cmd': 'cargo test --lib cart'},
      }),
      row('c2', 'working', 'main', chat: true, extra: {
        'wf': {'nm': 'dg-wave', 'cur': 3, 'of': 7, 'el': 3720000},
      }),
      row('t1', 'working', 'main', extra: {'agent': true}),
    ]);
    await settle();
    final s = index.current;
    final c1 = s.session(const SessionKey('A', 'c1'))!;
    expect(c1.preview, 'Allow Bash: `cargo test --lib cart`?');
    expect(c1.quickAnswer, isTrue);
    final c2 = s.session(const SessionKey('A', 'c2'))!;
    expect(c2.preview, 'Workflow dg-wave · phase 3 of 7 · 1h 2m');
    expect(c2.previewMuted, isTrue);
    expect(c2.progress, closeTo(3 / 7, 1e-9));
    expect(s.session(const SessionKey('A', 't1'))!.agent, isTrue);
  });

  test('offline: the last sessions (cached, idle) and folders stay, also in a new run', () async {
    fakeA();
    await settle();
    links['A']!.down();
    await settle();
    final c = index.current.computer('A')!;
    expect(c.online, isFalse);
    expect({for (final s in c.sessions) s.key.id}, {'t1', 't2', 't3', 'c1', 'c2'});
    expect(c.sessions.every((s) => s.cached && s.status == SessionStatus.idle), isTrue, reason: 'nothing runs or waits as far as we know');
    expect(index.current.needsYou, 0);
    expect(index.current.session(const SessionKey('A', 'c1'))!.name, 'Fix the discount bug');
    expect(index.current.session(const SessionKey('A', 'c1'))!.root, '/Users/zico/fake/main');
    expect(c.foldersCached, isTrue);
    expect([for (final f in c.folders) f.name], ['main', 'one', 'two']);
    expect(c.folders.first.cached, isTrue);
    expect(c.folders.first.ws, isNull);
    expect(c.folders.first.path, '~/fake/main');
    expect(c.folders.first.branch, 'main');
    // A new run (no link up yet) still shows the cached folders and home.
    final again = make()..setComputers(const [IndexComputer(id: 'A', name: 'Office Mac')]);
    links['A']!.status = const LinkStatus();
    await settle();
    final c2 = again.current.computer('A')!;
    expect(c2.folders.length, 3);
    expect(c2.home, '/Users/zico');
    expect(c2.sessions.length, 5);
    expect(c2.sessions.every((s) => s.cached), isTrue);
    // Connected again: the computer's own list, nothing kept in between it.
    links['A']!
      ..up()
      ..workspaces([wsRow('main', '/Users/zico/fake/main')])
      ..sessions([row('t2', 'working', 'main', title: 'build')]);
    await settle();
    final c3 = again.current.computer('A')!;
    expect([for (final s in c3.sessions) (s.key.id, s.cached)], [('t2', false)]);
    again.dispose();
  });

  test('S-C4 Playdown closed: no rows, cached folders, flag; back when it is up', () async {
    fakeA();
    await settle();
    final a = links['A']!;
    a.deliver({'ev': 'playdown', 'up': false});
    await settle();
    var c = index.current.computer('A')!;
    expect(c.playdownClosed, isTrue);
    expect(c.sessions, isEmpty);
    expect(c.foldersCached, isTrue);
    expect(c.folders.length, 3);
    a.deliver({'ev': 'playdown', 'up': true});
    a.workspaces([wsRow('main', '/Users/zico/fake/main')]);
    a.sessions([row('t1', 'idle', 'main')]);
    await settle();
    c = index.current.computer('A')!;
    expect(c.playdownClosed, isFalse);
    expect(c.sessions.length, 1);
    expect(c.folders.length, 1);
    // hello.playdown false on connect works the same.
    a.down();
    a.up(hello: {'playdown': false});
    await settle();
    expect(index.current.computer('A')!.playdownClosed, isTrue);
    expect(index.current.computer('A')!.sessions, isEmpty);
  });

  test('an old companion (no playdown field) counts as running', () async {
    final a = links['A']!;
    a.up(hello: {'proto': 3});
    a.sessions([row('t1', 'idle', 'main')]);
    await settle();
    expect(index.current.computer('A')!.playdown, isNull);
    expect(index.current.sessions.length, 1);
    expect(index.current.session(const SessionKey('A', 't1'))!.folderName, ''); // no workspaces yet
    expect(index.current.session(const SessionKey('A', 't1'))!.where, 'Office Mac');
  });

  test('hidden tabs of sessions no longer listed are forgotten', () async {
    await local.setHidden(const SessionKey('A', 't1'), true);
    await local.setHidden(const SessionKey('A', 'gone'), true);
    fakeA();
    await settle();
    expect(local.hiddenTabs(), {const SessionKey('A', 't1')});
  });

  test('seen folders are remembered from workspaces', () async {
    fakeA();
    await settle();
    expect([for (final s in local.seenFolders('A')) s.name], ['main', 'one', 'two']);
  });

  test('view-only: the hello while up, the stored access while down', () async {
    index.setComputers(const [IndexComputer(id: 'A', name: 'Office Mac', viewOnly: true)]);
    await settle();
    expect(index.current.computer('A')!.viewOnly, isTrue);
    links['A']!.up(viewOnly: false);
    await settle();
    expect(index.current.computer('A')!.viewOnly, isFalse);
    expect(index.current.computer('A')!.kind, 'lan');
  });

  test('removing a computer stops watching it; a new link object is re-watched', () async {
    fakeA();
    await settle();
    index.setComputers(const [IndexComputer(id: 'B', name: 'Studio')]);
    expect(links['A']!.handlers('hello'), 0);
    expect(index.current.computer('A'), isNull);
    // B's link replaced (forgotten and paired again under the same id).
    final old = links['B']!;
    links['B'] = FakeSessionLink();
    index.setComputers(const [IndexComputer(id: 'B', name: 'Studio')]);
    expect(old.handlers('hello'), 0);
    expect(links['B']!.handlers('hello'), 1);
  });

  test('a link already up when watched: its list is the baseline', () async {
    final pre = FakeSessionLink();
    links['C'] = pre;
    pre.up();
    pre.sessions([row('t1', 'idle', 'main')]);
    await settle();
    index.setComputers(const [IndexComputer(id: 'C', name: 'Late')]);
    expect(index.current.session(const SessionKey('C', 't1'))!.since, isNull);
    pre.sessions([row('t1', 'working', 'main')]);
    await settle();
    expect(index.current.session(const SessionKey('C', 't1'))!.since, clock.now());
  });
}
