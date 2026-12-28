// W6-C cubits: the policy follows the app lifecycle, the plan / watching
// count, per-computer "kept", and the live "2 of 3 connected" count.

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/di/di.dart';
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/features/background/background_cubits.dart';
import 'package:playdown_mobile/features/computers/data/store.dart';
import 'package:playdown_mobile/features/computers/ui/wiring.dart';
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
    final c = appDeps();
    addTearDown(c.close);
    expect(c.read<AppBackgroundPolicy>().it, isNull);
    expect(c.read<BackgroundPlanCubit>().state, BackgroundPlan.none);
    expect(c.read<WatchingCountCubit>().state, 0);
    expect(c.read<KeptInBackgroundCubit>('a').state, isFalse);
    expect(c.read<LiveConnectedCountsCubit>().state, (0, 0));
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
    late Deps c;
    late LinkHub hub;

    setUp(() async {
      lifecycle([AppLifecycleState.resumed]);
      clock = FakeClock();
      server = FakeServer();
      service = FakeService();
      final list = [computer('a'), computer('b'), computer('c', keep: false)];
      store = JsonComputerStore.memory(computers: list, tokens: {for (final x in list) x.id: x.id});
      prefs = MemoryPrefsStore();
      c = appDeps([
          make<ComputerStoreSeam>((deps) => ComputerStoreSeam(store)),
          put<PrefsStore>(prefs),
          make<LinkHub>((deps) {
            final h = LinkHub(opener: server.open, clock: clock);
            deps.onClose(h.dispose);
            return h;
          }),
          put<BackgroundService>(service),
          put(BackgroundSupported(true)),
        ]);
      hub = c.read<LinkHub>();
      for (final x in list) {
        hub.connect(x.id, targetOf(x));
      }
      c.listen((LiveConnectedCountsCubit c) => c.state, (_, _) {});
      c.listen((WatchingCountCubit c) => c.state, (_, _) {});
      c.read<AppBackgroundPolicy>().it;
      await settle();
    });

    tearDown(() {
      c.close();
      lifecycle([AppLifecycleState.resumed]);
    });

    test('plan, watching count and kept flags', () {
      expect(c.read<BackgroundPlanCubit>().state.keep, {'a', 'b'});
      expect(c.read<WatchingCountCubit>().state, 2);
      expect(c.read<KeptInBackgroundCubit>('a').state, isTrue);
      expect(c.read<KeptInBackgroundCubit>('c').state, isFalse);
      expect(service.last, (true, 'Watching 2 computers', 2));
    });

    test('live count: 3 of 3 in front, 2 of 3 once the background closes the others, 3 of 3 back in front', () async {
      expect(c.read<LiveConnectedCountsCubit>().state, (3, 3));
      toBackground();
      await settle();
      expect(c.read<AppBackgroundPolicy>().it!.background, isTrue);
      clock.advance(const Duration(seconds: 29));
      expect(c.read<LiveConnectedCountsCubit>().state, (3, 3));
      clock.advance(const Duration(seconds: 2));
      await settle();
      expect(c.read<LiveConnectedCountsCubit>().state, (2, 3));
      toFront();
      await settle();
      expect(c.read<AppBackgroundPolicy>().it!.background, isFalse);
      expect(c.read<LiveConnectedCountsCubit>().state, (3, 3));
    });

    test("turning a computer off (P7 ⋮ / T5) removes it from the background count", () async {
      toBackground();
      await settle();
      await store.update('b', keepConnected: false);
      await settle();
      expect(c.read<WatchingCountCubit>().state, 1);
      expect(c.read<KeptInBackgroundCubit>('b').state, isFalse);
      expect(service.last, (true, 'Watching 1 computer', 1));
      clock.advance(const Duration(seconds: 31));
      await settle();
      expect(c.read<LiveConnectedCountsCubit>().state, (1, 3));
    });

    test('the global switch drives the plan', () async {
      await prefs.set(SettingsPrefs.keepConnected, false);
      await settle();
      expect(c.read<WatchingCountCubit>().state, 0);
      expect(service.last, (false, '', 0));
      await prefs.set(SettingsPrefs.keepConnected, true);
      await settle();
      expect(c.read<WatchingCountCubit>().state, 2);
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
      expect(c.read<LiveConnectedCountsCubit>().state, (2, 3));
    });

    test('disposing the container stops the service', () async {
      c.close();
      await settle();
      expect(service.last, (false, '', 0));
      // tearDown disposes again: harmless.
      c = appDeps();
    });
  });
}
