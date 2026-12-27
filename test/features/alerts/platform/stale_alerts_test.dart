// Notifications of an earlier run: "needs you" ones whose session no longer
// waits are taken back at start; "finished" ones stay.

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/alerts/data/alert_models.dart';
import 'package:playdown_mobile/features/alerts/platform/fake_alerts_platform.dart';
import 'package:playdown_mobile/features/alerts/platform/stale_alerts.dart';

import 'support.dart';

AlertPost _post(String computer, String session, {AlertKind kind = AlertKind.needsYou}) => AlertPost(
  key: alertKeyOf(computer, session),
  kind: kind,
  title: 't',
  text: 'x',
  publicTitle: 'Playdown',
  publicText: 'A session needs you',
  lockVisible: false,
  computer: computer,
  ws: 'main',
  session: session,
);

void main() {
  late FakeAlertsPlatform platform;
  late Map<String, TestLink> links;

  StaleAlertSweeper make({Set<String> paired = const {'A', 'B'}, Duration wait = const Duration(milliseconds: 200)}) =>
      StaleAlertSweeper(platform: platform, linkOf: (c) => links.putIfAbsent(c, TestLink.new), isPaired: paired.contains, wait: wait);

  setUp(() async {
    platform = FakeAlertsPlatform();
    links = {};
    await platform.post(_post('A', 't1'));
    await platform.post(_post('A', 't2'));
    await platform.post(_post('A', 't3', kind: AlertKind.finished));
  });

  test('only sessions that no longer wait lose their notification', () async {
    links['A'] = TestLink(up(sessions: [row('t1', 'blocked'), row('t2', 'idle'), row('t3', 'idle')]));
    final gone = await make().sweep();
    expect(gone, ['A/t2']);
    expect(platform.showing.keys, unorderedEquals(['A/t1', 'A/t3']));
  });

  test('waits for the first list after the link comes up', () async {
    links['A'] = TestLink(connecting);
    final f = make(wait: const Duration(seconds: 5)).sweep();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    links['A']!.set(up());
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(platform.cancels, isEmpty, reason: 'no list yet');
    links['A']!.set(up(sessions: [row('t2', 'blocked')]));
    expect(await f, ['A/t1']);
  });

  test('a forgotten computer: its notifications go at once', () async {
    final gone = await make(paired: {'B'}).sweep();
    expect(gone, unorderedEquals(['A/t1', 'A/t2']));
    expect(platform.showing.keys, ['A/t3']);
  });

  test('a computer that does not answer is left alone', () async {
    links['A'] = TestLink(down);
    expect(await make().sweep(), isEmpty);
    expect(platform.showing, hasLength(3));
  });

  test('up with no session at all for the whole wait: nothing waits', () async {
    links['A'] = TestLink(up());
    expect(await make().sweep(), unorderedEquals(['A/t1', 'A/t2']));
  });

  test('Playdown closed: nothing waits', () async {
    links['A'] = TestLink(up(hello: {'playdown': false}));
    expect(await make().sweep(), unorderedEquals(['A/t1', 'A/t2']));
  });
}
