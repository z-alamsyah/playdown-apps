// NOTIF-3: a notification tap is held until the link is ready (≤ 15 s), then
// opens P4 (phone) or the folder with the session's tab (tablet).

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/alerts/platform/alerts_channel.dart';
import 'package:playdown_mobile/features/alerts/platform/open_from_notification.dart';

import 'support.dart';

void main() {
  late TestClock clock;
  late Map<String, TestLink> links;
  late List<AlertOpenTarget> opened;
  late List<String> retried;
  late AlertOpenHolder holder;

  AlertOpenHolder make({Set<String> paired = const {'A', 'B'}}) => AlertOpenHolder(
    linkOf: (c) => links.putIfAbsent(c, TestLink.new),
    isPaired: paired.contains,
    retry: retried.add,
    clock: clock,
  )..consumer = opened.add;

  setUp(() {
    clock = TestClock();
    links = {};
    opened = [];
    retried = [];
    holder = make();
  });

  tearDown(() => holder.dispose());

  AlertOpenRequest tap(String id, String c, {String s = 't1', String w = 'main', String root = ''}) =>
      AlertOpenRequest(id: id, computer: c, session: s, ws: w, root: root);

  test('link up with the session listed: opens at once (warm start)', () {
    links['A'] = TestLink(up(sessions: [row('t1', 'blocked')]));
    holder.request(tap('1', 'A', root: '/p/main'));
    expect(opened, [const AlertOpenTarget(computer: 'A', session: 't1', ws: 'main', root: '/p/main')]);
    expect(holder.waiting, isNull);
    expect(retried, isEmpty);
  });

  test('cold start: held while connecting, opens when the list arrives', () {
    links['A'] = TestLink(connecting);
    holder.request(tap('1', 'A'));
    expect(opened, isEmpty);
    expect(holder.waiting?.id, '1');
    expect(retried, isEmpty, reason: 'already connecting');
    clock.advance(const Duration(seconds: 3));
    links['A']!.set(up()); // hello, no list yet
    expect(opened, isEmpty);
    links['A']!.set(up(sessions: [row('t1', 'blocked')], workspaces: [ws('main', '/p/main', 'main')]));
    expect(opened.single, const AlertOpenTarget(computer: 'A', session: 't1', ws: 'main', root: '/p/main'));
    expect(links['A']!.hasListeners, isFalse);
  });

  test('a link waiting out its backoff is retried now', () {
    links['A'] = TestLink(down);
    holder.request(tap('1', 'A'));
    expect(retried, ['A']);
  });

  test('still down after 15 s: dropped (Tauri)', () {
    links['A'] = TestLink(down);
    holder.request(tap('1', 'A'));
    clock.advance(const Duration(seconds: 14));
    expect(holder.waiting, isNotNull);
    clock.advance(const Duration(seconds: 1));
    expect(holder.waiting, isNull);
    expect(opened, isEmpty);
    links['A']!.set(up(sessions: [row('t1', 'blocked')]));
    expect(opened, isEmpty, reason: 'too late');
  });

  test('the session is gone: the computer opens without it', () {
    links['A'] = TestLink(up(sessions: [row('t2', 'idle')]));
    holder.request(tap('1', 'A', root: '/p/main'));
    expect(opened.single, const AlertOpenTarget(computer: 'A', ws: 'main', root: '/p/main'));
    expect(opened.single.location(tablet: false), '/');
    expect(opened.single.location(tablet: true), '/t/folder/A/%2Fp%2Fmain');
  });

  test('up but no session listed for 15 s (none at all): opens without it', () {
    links['A'] = TestLink(up());
    holder.request(tap('1', 'A'));
    expect(opened, isEmpty);
    clock.advance(const Duration(seconds: 15));
    expect(opened.single, const AlertOpenTarget(computer: 'A', ws: 'main'));
  });

  test('Playdown closed: opens without waiting for a list', () {
    links['A'] = TestLink(up(hello: {'playdown': false}));
    holder.request(tap('1', 'A'));
    expect(opened.single.session, '');
  });

  test('a forgotten computer is ignored', () {
    holder.request(tap('1', 'Z'));
    expect(holder.waiting, isNull);
    expect(opened, isEmpty);
  });

  test('the same tap twice (open + takeOpen) counts once', () {
    links['A'] = TestLink(up(sessions: [row('t1', 'blocked')]));
    holder.request(tap('1', 'A'));
    holder.request(tap('1', 'A'));
    expect(opened, hasLength(1));
  });

  test('the newest tap wins', () {
    links['A'] = TestLink(connecting);
    links['B'] = TestLink(connecting);
    holder.request(tap('1', 'A'));
    holder.request(tap('2', 'B', s: 'c1'));
    links['A']!.set(up(sessions: [row('t1', 'blocked')]));
    expect(opened, isEmpty);
    links['B']!.set(up(sessions: [row('c1', 'blocked')]));
    expect(opened.single.computer, 'B');
    expect(opened.single.session, 'c1');
    clock.advance(const Duration(seconds: 20));
    expect(opened, hasLength(1));
  });

  test('ready before the router listens: kept for the consumer', () {
    final h2 = AlertOpenHolder(
      linkOf: (c) => links.putIfAbsent(c, TestLink.new),
      isPaired: (_) => true,
      clock: clock,
    );
    links['A'] = TestLink(up(sessions: [row('t1', 'blocked')]));
    h2.request(tap('1', 'A'));
    final got = <AlertOpenTarget>[];
    h2.consumer = got.add;
    expect(got.single.session, 't1');
    h2.consumer = got.add;
    expect(got, hasLength(1), reason: 'given once');
    h2.dispose();
  });

  test('root comes from the workspaces when the tap has none', () {
    links['A'] = TestLink(up(sessions: [row('t1', 'blocked', ws: 'win-2')], workspaces: [ws('win-2', '/code/x', 'x')]));
    holder.request(tap('1', 'A', w: 'win-2'));
    expect(opened.single.root, '/code/x');
  });

  group('location', () {
    test('phone: P4 of the session', () {
      const t = AlertOpenTarget(computer: 'c 1', session: 't/1', root: '/p/main');
      expect(t.location(tablet: false), '/session/c%201/t%2F1');
    });

    test('tablet: the folder with the session tab active', () {
      const t = AlertOpenTarget(computer: 'A', session: 't1', root: '/p/main');
      expect(t.location(tablet: true), '/t/folder/A/%2Fp%2Fmain?session=t1');
    });

    test('tablet without a folder: the phone route (the router maps it)', () {
      const t = AlertOpenTarget(computer: 'A', session: 't1');
      expect(t.location(tablet: true), '/session/A/t1');
    });

    test('tablet without session or folder: home', () {
      expect(const AlertOpenTarget(computer: 'A').location(tablet: true), '/t');
    });
  });
}
