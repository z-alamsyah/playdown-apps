// W6-C background policy (NOTIF-4, SET-2): which links stay open in the
// background, when the others close, and the foreground service switch.
// Real LinkHub + PdLink over a fake socket opener and a hand-moved clock.

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/features/background/background_grace.dart';
import 'package:playdown_mobile/features/background/background_policy.dart';
import 'package:playdown_mobile/features/background/background_providers.dart' show backgroundGraceProvider;
import 'package:playdown_mobile/features/background/background_service.dart';
import 'package:playdown_mobile/features/computers/data/store.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/settings/data/settings_prefs.dart';

import 'support.dart';

class Rig {
  Rig(List<String> ids, {Set<String> off = const {}, bool globalOn = true, this.supported = true}) {
    final list = [for (final id in ids) computer(id, keep: !off.contains(id))];
    store = JsonComputerStore.memory(computers: list, tokens: {for (final id in ids) id: id});
    prefs = MemoryPrefsStore({if (!globalOn) SettingsPrefs.keepConnected.name: false});
    hub = LinkHub(opener: server.open, clock: clock);
    for (final c in list) {
      hub.connect(c.id, targetOf(c));
    }
  }

  final bool supported;
  final clock = FakeClock();
  final server = FakeServer();
  final service = FakeService();
  final grace = FakeGrace();
  late final JsonComputerStore store;
  late final MemoryPrefsStore prefs;
  late final LinkHub hub;
  late final BackgroundPolicy policy;

  BackgroundPolicy start({bool background = false}) => policy = BackgroundPolicy(
    hub: hub,
    store: store,
    prefs: prefs,
    service: service,
    supported: supported,
    grace: grace,
    background: background,
  );

  LinkState state(String id) => hub.link(id).status.state;

  bool open(String id) => state(id) == LinkState.up && !(server.of(id)?.closed ?? true);

  void dispose() {
    policy.dispose();
    hub.dispose();
  }
}

/// Counts `endBackgroundGrace` calls.
class FakeGrace implements BackgroundGrace {
  int ended = 0;

  @override
  Future<void> end() async => ended++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('planBackground', () {
    final a = computer('a'), b = computer('b'), c = computer('c', keep: false);

    test('keeps the computers whose own switch is on', () {
      final p = planBackground(supported: true, keepConnected: true, computers: [a, b, c]);
      expect(p.keep, {'a', 'b'});
      expect(p.count, 2);
      expect(p.service, isTrue);
      expect(p.text, 'Watching 2 computers');
      expect(p.kept('c'), isFalse);
    });

    test('nothing when the global switch is off', () {
      final p = planBackground(supported: true, keepConnected: false, computers: [a, b, c]);
      expect(p, BackgroundPlan.none);
      expect(p.service, isFalse);
    });

    test('nothing on iOS (D-15: in-app only)', () {
      expect(planBackground(supported: false, keepConnected: true, computers: [a, b]), BackgroundPlan.none);
    });

    test('a computer that removed this device is not kept', () {
      final p = planBackground(supported: true, keepConnected: true, computers: [a, b], removed: {'b'});
      expect(p.keep, {'a'});
      expect(p.text, 'Watching 1 computer');
    });

    test('nothing to keep: no service', () {
      expect(planBackground(supported: true, keepConnected: true, computers: [c]).service, isFalse);
      expect(planBackground(supported: true, keepConnected: true, computers: const []).service, isFalse);
    });

    test('plans compare by the kept set', () {
      expect(const BackgroundPlan({'a', 'b'}), const BackgroundPlan({'b', 'a'}));
      expect(const BackgroundPlan({'a'}).hashCode, const BackgroundPlan({'a'}).hashCode);
      expect(const BackgroundPlan({'a'}) == const BackgroundPlan({'b'}), isFalse);
    });

    test('watching text', () {
      expect(watchingText(0), 'Watching 0 computers');
      expect(watchingText(1), 'Watching 1 computer');
      expect(watchingText(3), 'Watching 3 computers');
    });
  });

  group('BackgroundPolicy', () {
    late Rig r;
    tearDown(() => r.dispose());

    test('starts the service in front when computers are kept', () async {
      r = Rig(['a', 'b', 'c'], off: {'c'});
      r.start();
      await settle();
      expect(r.service.calls, [(true, 'Watching 2 computers', 2)]);
      expect(r.policy.serviceRunning, isTrue);
      // In front nothing closes, kept or not.
      r.clock.advance(const Duration(minutes: 2));
      expect(r.open('a') && r.open('b') && r.open('c'), isTrue);
    });

    test('stops a leftover service at start when nothing is kept', () async {
      r = Rig(['a'], globalOn: false);
      r.start();
      await settle();
      expect(r.service.calls, [(false, '', 0)]);
      expect(r.policy.serviceRunning, isFalse);
    });

    test('background: kept links stay open and keep pinging; the rest close after 30 s', () async {
      r = Rig(['a', 'b', 'c'], off: {'c'});
      r.start();
      await settle();
      r.policy.appPaused();
      await settle();
      expect(r.hub.link('c').background, isTrue);
      expect(r.hub.link('a').background, isFalse);

      r.clock.advance(const Duration(seconds: 29));
      expect(r.open('c'), isTrue, reason: 'still inside the grace period');
      r.clock.advance(const Duration(seconds: 2));
      expect(r.open('c'), isFalse);
      expect(r.state('c'), LinkState.down);
      expect(r.server.of('c')!.closed, isTrue);

      final pingsBefore = r.server.of('a')!.pings;
      r.clock.advance(const Duration(minutes: 10));
      // Each ping is answered, so the kept links stay on their first socket.
      expect(r.open('a') && r.open('b'), isTrue);
      expect(r.server.opened('a'), 1);
      expect(r.server.of('a')!.pings, inInclusiveRange(pingsBefore + 19, pingsBefore + 21), reason: 'every 30 s: an old companion');
      // c is not reopened in the background.
      expect(r.server.opened('c'), 1);
    });

    test('a kept link that drops in the background reconnects', () async {
      r = Rig(['a']);
      r.start();
      await settle();
      r.policy.appPaused();
      await settle();
      r.server.of('a')!.onClosed();
      expect(r.state('a'), LinkState.down);
      r.clock.advance(const Duration(seconds: 2));
      await settle();
      expect(r.server.opened('a'), 2);
      expect(r.open('a'), isTrue);
    });

    test('global switch off: every link closes after the grace period, service stops', () async {
      r = Rig(['a', 'b']);
      r.start();
      await settle();
      r.policy.appPaused();
      await settle();
      await r.prefs.set(SettingsPrefs.keepConnected, false);
      await settle();
      expect(r.policy.plan, BackgroundPlan.none);
      expect(r.service.last, (false, '', 0));
      r.clock.advance(const Duration(seconds: 31));
      expect(r.open('a') || r.open('b'), isFalse);
    });

    test('global switch back on in the background reopens the kept links', () async {
      r = Rig(['a'], globalOn: false);
      r.start();
      await settle();
      r.policy.appPaused();
      await settle();
      r.clock.advance(const Duration(seconds: 31));
      expect(r.open('a'), isFalse);
      await r.prefs.set(SettingsPrefs.keepConnected, true);
      await settle();
      expect(r.server.opened('a'), 2);
      expect(r.open('a'), isTrue);
      expect(r.service.last, (true, 'Watching 1 computer', 1));
    });

    test("turning a computer's switch off: count drops; in the background it closes after 30 s", () async {
      r = Rig(['a', 'b']);
      r.start();
      await settle();
      r.policy.appPaused();
      await settle();
      await r.store.update('b', keepConnected: false);
      await settle();
      expect(r.policy.plan.keep, {'a'});
      expect(r.service.last, (true, 'Watching 1 computer', 1));
      r.clock.advance(const Duration(seconds: 29));
      expect(r.open('b'), isTrue);
      r.clock.advance(const Duration(seconds: 2));
      expect(r.open('b'), isFalse);
      expect(r.open('a'), isTrue);
    });

    test('plans stream every change', () async {
      r = Rig(['a', 'b']);
      r.start();
      final seen = <BackgroundPlan>[];
      final sub = r.policy.plans.listen(seen.add);
      await settle();
      await r.store.update('a', keepConnected: false);
      await settle();
      await r.store.forget('b');
      await settle();
      await sub.cancel();
      expect(seen, [const BackgroundPlan({'b'}), BackgroundPlan.none]);
      expect(r.service.last, (false, '', 0));
    });

    test('resume reopens the closed links', () async {
      r = Rig(['a', 'b'], off: {'b'});
      r.start();
      await settle();
      r.policy.appPaused();
      await settle();
      r.clock.advance(const Duration(seconds: 31));
      expect(r.open('b'), isFalse);
      r.policy.appResumed();
      await settle();
      expect(r.open('b'), isTrue);
      expect(r.server.opened('b'), 2);
      expect(r.hub.link('b').background, isFalse);
    });

    test('an older listener pausing the whole hub does not win over the plan', () async {
      r = Rig(['a', 'b'], off: {'b'});
      r.start();
      await settle();
      // Policy first, then the old linkHubProvider listener (same frame).
      r.policy.appPaused();
      r.hub.paused();
      await settle();
      expect(r.hub.link('a').background, isFalse);
      r.clock.advance(const Duration(seconds: 31));
      expect(r.open('a'), isTrue);
      expect(r.open('b'), isFalse);
    });

    test('a computer that removed this device stops counting', () async {
      r = Rig(['a', 'b']);
      r.start();
      await settle();
      r.server.revoked.add('b');
      r.server.of('b')!.onClosed();
      r.clock.advance(const Duration(seconds: 2));
      await settle();
      expect(r.hub.link('b').status.removed, isTrue);
      expect(r.policy.plan.keep, {'a'});
      expect(r.service.last, (true, 'Watching 1 computer', 1));
    });

    test('a refused service start is asked again on resume', () async {
      r = Rig(['a'], globalOn: false);
      r.start();
      await settle();
      r.policy.appPaused();
      await settle();
      r.service.answer = false; // Android 12+: no start from the background
      await r.prefs.set(SettingsPrefs.keepConnected, true);
      await settle();
      expect(r.service.last, (true, 'Watching 1 computer', 1));
      expect(r.policy.serviceRunning, isFalse);
      r.service.answer = true;
      final n = r.service.calls.length;
      r.policy.appResumed();
      await settle();
      expect(r.service.calls.length, n + 1);
      expect(r.service.last, (true, 'Watching 1 computer', 1));
      expect(r.policy.serviceRunning, isTrue);
      // Nothing changed: no more calls.
      r.policy.appPaused();
      r.policy.appResumed();
      await settle();
      expect(r.service.calls.length, n + 1);
    });

    test('calls are one at a time; the last plan wins', () async {
      r = Rig(['a', 'b', 'c']);
      r.start();
      // Three changes before the first call answers.
      await r.store.update('a', keepConnected: false);
      await r.store.update('b', keepConnected: false);
      await settle();
      expect(r.service.last, (true, 'Watching 1 computer', 1));
      expect(r.policy.serviceRunning, isTrue);
    });

    test('iOS: nothing kept, everything closes after the grace period, no service call to start', () async {
      r = Rig(['a'], supported: false);
      r.start();
      await settle();
      expect(r.policy.plan, BackgroundPlan.none);
      expect(r.service.calls.every((c) => !c.$1), isTrue);
      r.policy.appPaused();
      await settle();
      r.clock.advance(const Duration(seconds: 31));
      expect(r.open('a'), isFalse);
    });

    test('started while already in the background applies the plan at once', () async {
      r = Rig(['a', 'b'], off: {'b'});
      r.start(background: true);
      await settle();
      expect(r.policy.background, isTrue);
      r.clock.advance(const Duration(seconds: 31));
      expect(r.open('a'), isTrue);
      expect(r.open('b'), isFalse);
    });

    test('a computer linked while in the background follows the plan', () async {
      r = Rig(['a']);
      r.start();
      await settle();
      r.policy.appPaused();
      await settle();
      // A link created while away that the plan does not keep stays closed.
      final c = computer('n', keep: false);
      r.hub.connect('n', targetOf(c));
      await settle();
      expect(r.hub.link('n').background, isTrue);
      expect(r.open('n'), isFalse);
    });

    test('dispose stops the service', () async {
      r = Rig(['a']);
      r.start();
      await settle();
      r.policy.dispose();
      await settle();
      expect(r.service.last, (false, '', 0));
      // After dispose, changes are ignored.
      final n = r.service.calls.length;
      await r.store.update('a', keepConnected: false);
      r.policy.appPaused();
      await settle();
      expect(r.service.calls.length, n);
    });
  });

  group('iOS background grace (W7-B request 1)', () {
    late Rig r;
    tearDown(() => r.dispose());

    test('ended when the grace ends, under iOS\'s ~30 s limit, once', () async {
      r = Rig(['a'], supported: false);
      r.start();
      await settle();
      r.policy.appPaused();
      await settle();
      expect(BackgroundPolicy.iosGrace, lessThan(const Duration(seconds: 30)));
      r.clock.advance(BackgroundPolicy.iosGrace - const Duration(seconds: 1));
      expect(r.grace.ended, 0, reason: 'still inside the grace');
      r.clock.advance(const Duration(seconds: 1));
      await settle();
      expect(r.grace.ended, 1);
      r.clock.advance(const Duration(minutes: 5));
      await settle();
      expect(r.grace.ended, 1);
    });

    test('ended at once on return to the foreground; the timer is dropped', () async {
      r = Rig(['a'], supported: false);
      r.start();
      await settle();
      r.policy.appPaused();
      await settle();
      r.clock.advance(const Duration(seconds: 5));
      r.policy.appResumed();
      await settle();
      expect(r.grace.ended, 1);
      r.clock.advance(const Duration(minutes: 1));
      await settle();
      expect(r.grace.ended, 1, reason: 'no second call from the old timer');
    });

    test('detached after paused keeps the first timer; resume in front only does nothing', () async {
      r = Rig(['a'], supported: false);
      r.start();
      await settle();
      r.policy.appResumed();
      await settle();
      expect(r.grace.ended, 0, reason: 'was not in the background');
      r.policy.appPaused();
      r.clock.advance(const Duration(seconds: 20));
      r.policy.appPaused(); // detached
      r.clock.advance(BackgroundPolicy.iosGrace - const Duration(seconds: 20));
      await settle();
      expect(r.grace.ended, 1);
    });

    test('started while already in the background: ended when the grace ends', () async {
      r = Rig(['a'], supported: false);
      r.start(background: true);
      await settle();
      r.clock.advance(BackgroundPolicy.iosGrace);
      await settle();
      expect(r.grace.ended, 1);
    });

    test('dispose drops the timer', () async {
      r = Rig(['a'], supported: false);
      r.start();
      await settle();
      r.policy.appPaused();
      r.policy.dispose();
      r.clock.advance(const Duration(minutes: 1));
      await settle();
      expect(r.grace.ended, 0);
    });

  });

  group('BackgroundGrace platform side (W7-B request 1)', () {
    test('ChannelBackgroundGrace sends endBackgroundGrace on pd/platform; missing channel or error is ignored', () async {
      expect(backgroundGraceChannel, 'pd/platform');
      const ch = MethodChannel('pd/platform/test-w7b-grace');
      final calls = <MethodCall>[];
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(ch, (c) async {
        calls.add(c);
        return null;
      });
      await ChannelBackgroundGrace(channel: ch).end();
      expect(calls.single.method, 'endBackgroundGrace');
      messenger.setMockMethodCallHandler(ch, (c) async => throw PlatformException(code: 'x'));
      await ChannelBackgroundGrace(channel: ch).end();
      messenger.setMockMethodCallHandler(ch, null);
      await ChannelBackgroundGrace(channel: ch).end();
    });

    test('provider: the channel on iOS, a no-op on Android', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(c.read(backgroundGraceProvider), isA<ChannelBackgroundGrace>());
      c.invalidate(backgroundGraceProvider);
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(c.read(backgroundGraceProvider), isA<NoBackgroundGrace>());
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('ChannelBackgroundService', () {
    test("default channel is W6-B's pd/alerts", () {
      expect(backgroundServiceChannel, 'pd/alerts');
    });

    test('sends service {on, text, count}; missing channel = false', () async {
      const ch = MethodChannel('pd/platform/test-w6c');
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, (c) async {
        calls.add(c);
        return c.method == 'service' ? (c.arguments as Map)['on'] == true : null;
      });
      final s = ChannelBackgroundService(channel: ch);
      expect(await s.set(on: true, text: 'Watching 2 computers', count: 2), isTrue);
      expect(await s.set(on: false, text: '', count: 0), isFalse);
      expect(calls.first.method, 'service');
      expect(calls.first.arguments, {'on': true, 'text': 'Watching 2 computers', 'count': 2});
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, null);
      expect(await s.set(on: true, text: 'x', count: 1), isFalse);
    });

    test('a platform error answers false', () async {
      const ch = MethodChannel('pd/platform/test-w6c-err');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        ch,
        (c) async => throw PlatformException(code: 'refused'),
      );
      expect(await ChannelBackgroundService(channel: ch).set(on: true, text: 'x', count: 1), isFalse);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, null);
    });

    test('a null answer counts as done', () async {
      const ch = MethodChannel('pd/platform/test-w6c-null');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, (c) async => null);
      expect(await ChannelBackgroundService(channel: ch).set(on: true, text: 'x', count: 1), isTrue);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, null);
    });

    test('NoBackgroundService: stopping is done, starting is not', () async {
      expect(await const NoBackgroundService().set(on: false, text: '', count: 0), isTrue);
      expect(await const NoBackgroundService().set(on: true, text: 'x', count: 1), isFalse);
    });
  });
}
