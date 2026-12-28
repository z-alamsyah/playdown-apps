// The background policy (NOTIF-4, SET-2 live count).
//
// main.dart starts the policy once, after the store → links feeder:
//
//   deps.read<AppBackgroundPolicy>();
//
// It is inert (null) while the app is not wired to the saved computers
// (`ComputerStoreSeam` is null: goldens, the debug gallery, tests of
// other groups), so nothing needs a fake there.
//
// What there is:
//   AppBackgroundPolicy             BackgroundPolicy?  (null = not wired)
//   BackgroundPlanCubit             BackgroundPlan     the computers kept now
//   WatchingCountCubit              int                "Watching N computers"
//   KeptInBackgroundCubit(id)       bool               that computer stays connected in the background
//   LiveConnectedCountsCubit        (int, int)         (connected now, paired): "2 of 3 connected"
//   BackgroundSupported             bool               Android only (D-15)
//   BackgroundService               the `pd/alerts` `service` call
//   BackgroundGrace                 iOS `pd/platform endBackgroundGrace` (W7-B)
//
// Owner: W6-C (background policy).

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener, AppLifecycleState, WidgetsBinding;

import '../../app/di/di.dart';
import '../../data/cubits.dart';
import '../computers/ui/cubits.dart';
import '../computers/ui/wiring.dart';
import '../prefs/prefs_store.dart';
import 'background_grace.dart';
import 'background_policy.dart';
import 'background_service.dart';

export 'background_policy.dart' show BackgroundPlan, BackgroundPolicy, planBackground;
export 'background_grace.dart' show BackgroundGrace, ChannelBackgroundGrace, NoBackgroundGrace, backgroundGraceChannel;
export 'background_service.dart' show BackgroundService, ChannelBackgroundService, NoBackgroundService, backgroundServiceChannel, watchingText;

/// Whether this platform keeps links in the background: Android only. iOS
/// suspends the app; its alerts are in-app only (D-15).
class BackgroundSupported extends Held<bool> {
  const BackgroundSupported(super.it);
}

/// Whether a lifecycle state means "in the background" for the links.
bool isBackgroundState(AppLifecycleState? s) => s == AppLifecycleState.paused || s == AppLifecycleState.detached;

/// The policy, fed by the app's lifecycle. Null while the app is not wired
/// to the saved computers.
class AppBackgroundPolicy extends Held<BackgroundPolicy?> {
  const AppBackgroundPolicy(super.it);
}

/// The computers kept connected in the background now (none when not wired).
class BackgroundPlanCubit extends AppCubit<BackgroundPlan> {
  BackgroundPlanCubit(Deps deps) : this._(deps.read<AppBackgroundPolicy>().it);

  BackgroundPlanCubit._(BackgroundPolicy? policy) : super(policy?.plan ?? BackgroundPlan.none) {
    if (policy != null) follow(policy.plans, emit);
  }
}

/// "Watching N computers": how many computers stay connected in the background.
class WatchingCountCubit extends ComputedCubit<int> {
  WatchingCountCubit(Deps deps) : super(deps, (deps) => deps.watch<BackgroundPlanCubit>().state.count);
}

/// Whether computer [id] stays connected while the app is in the background
/// (its own switch, the global switch, Android, not removed).
class KeptInBackgroundCubit extends ComputedCubit<bool> {
  KeptInBackgroundCubit(Deps deps, String id) : super(deps, (deps) => deps.select((BackgroundPlanCubit c) => c.state.kept(id)));
}

/// (connected now, paired) over the saved computers' live links: the
/// "2 of 3 computers connected now" of SET-2. Counts the same links the
/// computer screens show; in the background only the kept computers stay
/// connected, so the count follows the policy. (0, 0) when not wired.
class LiveConnectedCountsCubit extends ComputedCubit<(int, int)> {
  LiveConnectedCountsCubit(Deps deps)
    : super(deps, (deps) {
        final saved = deps.watch<SavedListCubit>().state;
        var on = 0;
        for (final c in saved) {
          if (deps.select((ComputerLinkStatusCubit c) => c.state.online, c.id)) on++;
        }
        return (on, saved.length);
      });
}

void registerBackground(Deps deps) {
  deps.lazy<BackgroundSupported>((deps) => BackgroundSupported(!kIsWeb && defaultTargetPlatform == TargetPlatform.android));
  // The foreground service switch (tests override it with a fake).
  deps.lazy<BackgroundService>((deps) => deps.read<BackgroundSupported>().it ? ChannelBackgroundService() : const NoBackgroundService());
  // Ends the iOS background task when the grace ends or the app is back in
  // front (W7-B request 1); nothing on Android and elsewhere.
  deps.lazy<BackgroundGrace>((deps) => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS ? ChannelBackgroundGrace() : const NoBackgroundGrace());
  deps.lazy<AppBackgroundPolicy>((deps) {
    final store = deps.read<ComputerStoreSeam>().it;
    if (store == null) return AppBackgroundPolicy(null);
    final policy = BackgroundPolicy(
      hub: deps.read<LinkHub>(),
      store: store,
      prefs: deps.read<PrefsStore>(),
      service: deps.read<BackgroundService>(),
      supported: deps.read<BackgroundSupported>().it,
      grace: deps.read<BackgroundGrace>(),
      background: isBackgroundState(WidgetsBinding.instance.lifecycleState),
    );
    final life = AppLifecycleListener(
      onStateChange: (s) {
        if (isBackgroundState(s)) {
          policy.appPaused();
          deps.read<OffScreen>().it.value = true;
        }
        if (s == AppLifecycleState.resumed) {
          policy.appResumed();
          deps.read<OffScreen>().it.value = false;
        }
      },
    );
    deps.onClose(() {
      life.dispose();
      policy.dispose();
    });
    return AppBackgroundPolicy(policy);
  });
  deps.lazy<BackgroundPlanCubit>(BackgroundPlanCubit.new);
  deps.lazy<WatchingCountCubit>(WatchingCountCubit.new);
  deps.keyed<KeptInBackgroundCubit, String>(KeptInBackgroundCubit.new);
  deps.lazy<LiveConnectedCountsCubit>(LiveConnectedCountsCubit.new);
}
