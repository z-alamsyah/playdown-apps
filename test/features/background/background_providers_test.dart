// W6-C providers: the policy follows the app lifecycle, the plan / watching
// count, per-computer "kept", and the live "2 of 3 connected" count.

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/data/providers.dart' show linkHubProvider;
import 'package:playdown_mobile/features/background/background_providers.dart';
import 'package:playdown_mobile/features/computers/data/store.dart';
import 'package:playdown_mobile/features/computers/ui/wiring.dart' show computerStoreSeamProvider;
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/settings/data/settings_prefs.dart';

import 'support.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  void lifecycle(List<AppLifecycleState> states) {
    for (final s in states) {
      binding.handleAppLifecycleStateChanged(s);
    }
  }

  void toBackground() =>
      lifecycle([AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]);
  void toFront() => lifecycle([AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]);

  test('not wired (goldens, gallery): inert', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    expect(c.read(backgroundPolicyProvider), isNull);
    expect(c.read(backgroundPlanProvider), BackgroundPlan.none);
    expect(c.read(watchingCountProvider), 0);
    expect(c.read(keptInBackgroundProvider('a')), isFalse);
    expect(c.read(liveConnectedCountsProvider), (0, 0));
  });

  test('isBackgroundState', () {
    expect(isBackgroundState(AppLifecycleState.paused), isTrue);
    expect(isBackgroundState(AppLifecycleState.detached), isTrue);
    expect(isBackgroundState(AppLifecycleState.hidden), isFalse);
    expect(isBackgroundState(AppLifecycleState.inactive), isFalse);
    expect(isBackgroundState(AppLifecycleState.resumed), isFalse);
    expect(isBackgroundState(null), isFalse);
  });

  group('wired', () {
    late FakeClock clock;
    late FakeServer server;
    late FakeService service;
    late JsonComputerStore store;
    late MemoryPrefsStore prefs;
    late ProviderContainer c;
    late LinkHub hub;

    setUp(() async {
      lifecycle([AppLifecycleState.resumed]);
      clock = FakeClock();
      server = FakeServer();
      service = FakeService();
      final list = [computer('a'), computer('b'), computer('c', keep: false)];
      store = JsonComputerStore.memory(computers: list, tokens: {for (final x in list) x.id: x.id});
      prefs = MemoryPrefsStore();
      c = ProviderContainer(
        overrides: [
          computerStoreSeamProvider.overrideWith((ref) => store),
          prefsStoreProvider.overrideWithValue(prefs),
          linkHubProvider.overrideWith((ref) {
            final h = LinkHub(opener: server.open, clock: clock);
            ref.onDispose(h.dispose);
            return h;
          }),
          backgroundServiceProvider.overrideWithValue(service),
          backgroundSupportedProvider.overrideWithValue(true),
        ],
      );
      hub = c.read(linkHubProvider);
      for (final x in list) {
        hub.connect(x.id, targetOf(x));
      }
      c.listen(liveConnectedCountsProvider, (_, _) {});
      c.listen(watchingCountProvider, (_, _) {});
      c.read(backgroundPolicyProvider);
      await settle();
    });

    tearDown(() {
      c.dispose();
      lifecycle([AppLifecycleState.resumed]);
    });

    test('plan, watching count and kept flags', () {
      expect(c.read(backgroundPlanProvider).keep, {'a', 'b'});
      expect(c.read(watchingCountProvider), 2);
      expect(c.read(keptInBackgroundProvider('a')), isTrue);
      expect(c.read(keptInBackgroundProvider('c')), isFalse);
      expect(service.last, (true, 'Watching 2 computers', 2));
    });

    test('live count: 3 of 3 in front, 2 of 3 once the background closes the others, 3 of 3 back in front', () async {
      expect(c.read(liveConnectedCountsProvider), (3, 3));
      toBackground();
      await settle();
      expect(c.read(backgroundPolicyProvider)!.background, isTrue);
      clock.advance(const Duration(seconds: 29));
      expect(c.read(liveConnectedCountsProvider), (3, 3));
      clock.advance(const Duration(seconds: 2));
      await settle();
      expect(c.read(liveConnectedCountsProvider), (2, 3));
      toFront();
      await settle();
      expect(c.read(backgroundPolicyProvider)!.background, isFalse);
      expect(c.read(liveConnectedCountsProvider), (3, 3));
    });

    test("turning a computer off (P7 ⋮ / T5) removes it from the background count", () async {
      toBackground();
      await settle();
      await store.update('b', keepConnected: false);
      await settle();
      expect(c.read(watchingCountProvider), 1);
      expect(c.read(keptInBackgroundProvider('b')), isFalse);
      expect(service.last, (true, 'Watching 1 computer', 1));
      clock.advance(const Duration(seconds: 31));
      await settle();
      expect(c.read(liveConnectedCountsProvider), (1, 3));
    });

    test('the global switch drives the plan', () async {
      await prefs.set(SettingsPrefs.keepConnected, false);
      await settle();
      expect(c.read(watchingCountProvider), 0);
      expect(service.last, (false, '', 0));
      await prefs.set(SettingsPrefs.keepConnected, true);
      await settle();
      expect(c.read(watchingCountProvider), 2);
      expect(service.last, (true, 'Watching 2 computers', 2));
    });

    test('detached (activity gone, engine alive) counts as background', () async {
      lifecycle([
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.detached,
      ]);
      await settle();
      clock.advance(const Duration(seconds: 31));
      await settle();
      expect(c.read(liveConnectedCountsProvider), (2, 3));
    });

    test('disposing the container stops the service', () async {
      c.dispose();
      await settle();
      expect(service.last, (false, '', 0));
      // tearDown disposes again: harmless.
      c = ProviderContainer();
    });
  });
}
