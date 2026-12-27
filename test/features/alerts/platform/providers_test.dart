// The wiring: `pd/alerts` taps reach the holder (cold and warm start), button
// presses reach the link, and nothing runs while the app is not wired.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/alerts/data/alert_models.dart';
import 'package:playdown_mobile/features/alerts/platform/alerts_platform_providers.dart';
import 'package:playdown_mobile/features/alerts/platform/fake_alerts_platform.dart';
import 'package:playdown_mobile/features/computers/data/computer.dart';
import 'package:playdown_mobile/features/computers/data/store.dart';
import 'package:playdown_mobile/features/computers/ui/wiring.dart';
import 'package:playdown_mobile/features/sessions/data/providers.dart' show sessionLinkOfProvider;

import 'support.dart';

SavedComputer _pc(String id) => SavedComputer(
  id: id,
  name: 'Mac $id',
  addrs: const [SavedAddr(addr: '10.0.2.2:7499', kind: 'lan')],
  access: 'full',
  added: DateTime(2026, 12, 25),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeAlertsPlatform platform;
  late Map<String, TestLink> links;

  ProviderContainer make({bool wired = true}) {
    final store = JsonComputerStore.memory(computers: [_pc('A')], tokens: {'A': 'tok'});
    final c = ProviderContainer(
      overrides: [
        alertsPlatformProvider.overrideWithValue(platform),
        sessionLinkOfProvider.overrideWithValue((id) => links.putIfAbsent(id, TestLink.new)),
        if (wired) computerStoreSeamProvider.overrideWithValue(store),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  setUp(() {
    platform = FakeAlertsPlatform();
    links = {};
  });

  test('cold start: the tap that started the app opens once the link is up', () async {
    links['A'] = TestLink(connecting);
    platform.pendingOpen = const AlertOpenRequest(id: 'x1', computer: 'A', session: 't1', ws: 'main', root: '/p/main');
    final c = make();
    final opened = <String>[];
    c.read(alertOpenHolderProvider).consumer = (t) => opened.add(t.location(tablet: false));
    c.read(alertsPlatformWiringProvider);
    await Future<void>.delayed(Duration.zero);
    expect(platform.pendingOpen, isNull, reason: 'taken');
    expect(opened, isEmpty);
    links['A']!.set(up(sessions: [row('t1', 'blocked')]));
    expect(opened, ['/session/A/t1']);
  });

  test('warm start: a tap while running opens at once', () async {
    links['A'] = TestLink(up(sessions: [row('t1', 'blocked')]));
    final c = make();
    final opened = <String>[];
    c.read(alertOpenHolderProvider).consumer = (t) => opened.add(t.location(tablet: true));
    c.read(alertsPlatformWiringProvider);
    platform.tap('A', session: 't1', ws: 'main', root: '/p/main');
    expect(opened, ['/t/folder/A/%2Fp%2Fmain?session=t1']);
  });

  test('Allow on a notification sends ui_allow and the notification goes', () async {
    links['A'] = TestLink(up(sessions: [row('c1', 'blocked', pv: {'r': 'p1', 'n': 'Bash'})]));
    final c = make();
    c.read(alertsPlatformWiringProvider);
    const r = AlertActionRequest(key: 'A/c1', computer: 'A', session: 'c1', req: 'p1', act: 'allow');
    expect(await platform.press(r), isTrue);
    expect(links['A']!.sent.single, {'op': 'ui_allow', 'id': 'c1', 'req': 'p1'});
  });

  test('a custom sender (AlertCenter.answer) can be plugged in', () async {
    links['A'] = TestLink(up(sessions: [row('c1', 'blocked')]));
    final got = <String>[];
    final store = JsonComputerStore.memory(computers: [_pc('A')], tokens: {'A': 'tok'});
    final c = ProviderContainer(
      overrides: [
        alertsPlatformProvider.overrideWithValue(platform),
        sessionLinkOfProvider.overrideWithValue((id) => links.putIfAbsent(id, TestLink.new)),
        computerStoreSeamProvider.overrideWithValue(store),
        alertAnswerSendProvider.overrideWithValue((r) {
          got.add('${r.act}:${r.req}');
          return true;
        }),
      ],
    );
    addTearDown(c.dispose);
    c.read(alertsPlatformWiringProvider);
    await platform.press(const AlertActionRequest(key: 'A/c1', computer: 'A', session: 'c1', req: 'p1', act: 'deny'));
    expect(got, ['deny:p1']);
    expect(links['A']!.sent, isEmpty);
  });

  test('not wired (goldens, gallery): no handlers, nothing taken', () async {
    platform.pendingOpen = const AlertOpenRequest(id: 'x1', computer: 'A', session: 't1');
    final c = make(wired: false);
    c.read(alertsPlatformWiringProvider);
    await Future<void>.delayed(Duration.zero);
    expect(platform.onOpen, isNull);
    expect(platform.onAction, isNull);
    expect(platform.pendingOpen, isNotNull);
  });

  test('disposing the container removes the handlers', () async {
    final c = make();
    c.read(alertsPlatformWiringProvider);
    expect(platform.onOpen, isNotNull);
    c.dispose();
    expect(platform.onOpen, isNull);
    expect(platform.onAction, isNull);
  });

  test('stale notification of a forgotten computer is swept at start', () async {
    platform.showing['Z/t1'] = _postFor('Z', 't1');
    final c = make();
    c.read(alertsPlatformWiringProvider);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(platform.cancels, ['Z/t1']);
  });

  test('the default platform: the channel on Android, none on iOS (D-15)', () {
    final android = ProviderContainer();
    addTearDown(android.dispose);
    expect(android.read(alertsPlatformProvider), isA<ChannelAlertsPlatform>());
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final ios = ProviderContainer();
    addTearDown(ios.dispose);
    expect(ios.read(alertsPlatformProvider), isA<NoAlertsPlatform>());
  });
}

AlertPost _postFor(String computer, String session) => AlertPost(
  key: alertKeyOf(computer, session),
  kind: AlertKind.needsYou,
  title: 'Needs you — Mac',
  text: 'x',
  publicTitle: 'Playdown',
  publicText: 'A session needs you',
  lockVisible: false,
  computer: computer,
  ws: 'main',
  session: session,
);
