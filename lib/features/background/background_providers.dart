// Riverpod access to the background policy (NOTIF-4, SET-2 live count).
//
// main.dart starts the policy once, after the store → links feeder:
//
//   container.read(backgroundPolicyProvider);
//
// It is inert (null) while the app is not wired to the saved computers
// (`computerStoreSeamProvider` is null: goldens, the debug gallery, tests of
// other groups), so nothing needs overriding there.
//
// Providers:
//   backgroundPolicyProvider        BackgroundPolicy?  (null = not wired)
//   backgroundPlanProvider          BackgroundPlan     the computers kept now
//   watchingCountProvider           int                "Watching N computers"
//   keptInBackgroundProvider(id)    bool               that computer stays connected in the background
//   liveConnectedCountsProvider     (int, int)         (connected now, paired): "2 of 3 connected"
//   backgroundSupportedProvider     bool               Android only (D-15)
//   backgroundServiceProvider       BackgroundService  the `pd/alerts` `service` call
//   backgroundGraceProvider         BackgroundGrace    iOS `pd/platform endBackgroundGrace` (W7-B)
//
// Owner: W6-C (background policy).

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener, AppLifecycleState, WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart' show linkHubProvider, offScreenProvider;
import '../computers/ui/providers.dart' show computerLinkStatusProvider, savedListProvider;
import '../computers/ui/wiring.dart' show computerStoreSeamProvider;
import '../prefs/prefs_store.dart';
import 'background_grace.dart';
import 'background_policy.dart';
import 'background_service.dart';

export 'background_policy.dart' show BackgroundPlan, BackgroundPolicy, planBackground;
export 'background_grace.dart' show BackgroundGrace, ChannelBackgroundGrace, NoBackgroundGrace, backgroundGraceChannel;
export 'background_service.dart' show BackgroundService, ChannelBackgroundService, NoBackgroundService, backgroundServiceChannel, watchingText;

/// Whether this platform keeps links in the background: Android only. iOS
/// suspends the app; its alerts are in-app only (D-15).
final backgroundSupportedProvider = Provider<bool>(
  (ref) => !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
);

/// The foreground service switch (tests override it with a fake).
final backgroundServiceProvider = Provider<BackgroundService>(
  (ref) => ref.watch(backgroundSupportedProvider) ? ChannelBackgroundService() : const NoBackgroundService(),
);

/// Ends the iOS background task when the grace ends or the app is back in
/// front (W7-B request 1); nothing on Android and elsewhere.
final backgroundGraceProvider = Provider<BackgroundGrace>(
  (ref) => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS ? ChannelBackgroundGrace() : const NoBackgroundGrace(),
);

/// Whether a lifecycle state means "in the background" for the links.
bool isBackgroundState(AppLifecycleState? s) => s == AppLifecycleState.paused || s == AppLifecycleState.detached;

/// The policy, fed by the app's lifecycle. Null while the app is not wired
/// to the saved computers.
final backgroundPolicyProvider = Provider<BackgroundPolicy?>((ref) {
  final store = ref.watch(computerStoreSeamProvider);
  if (store == null) return null;
  final policy = BackgroundPolicy(
    hub: ref.watch(linkHubProvider),
    store: store,
    prefs: ref.watch(prefsStoreProvider),
    service: ref.watch(backgroundServiceProvider),
    supported: ref.watch(backgroundSupportedProvider),
    grace: ref.watch(backgroundGraceProvider),
    background: isBackgroundState(WidgetsBinding.instance.lifecycleState),
  );
  final life = AppLifecycleListener(
    onStateChange: (s) {
      if (isBackgroundState(s)) {
        policy.appPaused();
        ref.read(offScreenProvider).value = true;
      }
      if (s == AppLifecycleState.resumed) {
        policy.appResumed();
        ref.read(offScreenProvider).value = false;
      }
    },
  );
  ref.onDispose(() {
    life.dispose();
    policy.dispose();
  });
  return policy;
});

/// The computers kept connected in the background now (none when not wired).
final backgroundPlanProvider = NotifierProvider<BackgroundPlanNotifier, BackgroundPlan>(BackgroundPlanNotifier.new);

class BackgroundPlanNotifier extends Notifier<BackgroundPlan> {
  @override
  BackgroundPlan build() {
    final policy = ref.watch(backgroundPolicyProvider);
    if (policy == null) return BackgroundPlan.none;
    final sub = policy.plans.listen((p) => state = p);
    ref.onDispose(sub.cancel);
    return policy.plan;
  }
}

/// "Watching N computers": how many computers stay connected in the background.
final watchingCountProvider = Provider<int>((ref) => ref.watch(backgroundPlanProvider).count);

/// Whether computer [id] stays connected while the app is in the background
/// (its own switch, the global switch, Android, not removed).
final keptInBackgroundProvider = Provider.family<bool, String>(
  (ref, id) => ref.watch(backgroundPlanProvider.select((p) => p.kept(id))),
);

/// (connected now, paired) over the saved computers' live links: the
/// "2 of 3 computers connected now" of SET-2. Counts the same links the
/// computer screens show; in the background only the kept computers stay
/// connected, so the count follows the policy. (0, 0) when not wired.
final liveConnectedCountsProvider = Provider<(int, int)>((ref) {
  final saved = ref.watch(savedListProvider);
  var on = 0;
  for (final c in saved) {
    if (ref.watch(computerLinkStatusProvider(c.id).select((s) => s.online))) on++;
  }
  return (on, saved.length);
});
