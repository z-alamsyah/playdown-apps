// The alerts (NOTIF-1, NOTIF-2).
//
// Live or mock, like the other features: while the app is not wired to the
// saved computers (`SessionsLive` false: goldens, the gallery, other
// units' tests) the alert center watches nothing and no banner shows, so no
// golden needs a fake. main.dart should read [AlertCenter] once
// at start (like `SessionsIndex`) so the trackers see every list.
//
// To put in, by main.dart / tests:
//   put<AlertPoster>(W6-B's poster)   // system notifications
//   make<AlertForegroundCubit>((deps) => AlertForegroundCubit(deps, true))
//   make<AlertActiveCubit>((deps) => AlertActiveCubit(deps, false))
//
// Owner: W6-A (alerts + banners).

import 'dart:io' show Platform;

import 'package:flutter/widgets.dart';

import '../../../app/di/di.dart';
import '../../../data/cubits.dart';
import '../../../data/mock/fixtures.dart' show Mock;
import '../../prefs/prefs_store.dart';
import '../../sessions/data/cubits.dart';
import '../../sessions/data/local_store.dart';
import '../../sessions/data/models.dart' show LiveSession, SessionsSnapshot;
import '../../sessions/data/peek.dart';
import '../../settings/data/muted_projects.dart' show MutedProjects;
import '../../settings/data/settings_prefs.dart' show SettingsPrefs;
import 'alert_center.dart';
import 'alert_models.dart';
import 'poster.dart';

/// True when alerts come from the paired computers; false = mock (nothing).
class AlertsLive extends Held<bool> {
  const AlertsLive(super.it);
}

/// The app is on screen (resumed / inactive) rather than in the background
/// (hidden / paused / detached).
class AlertForegroundCubit extends AppCubit<bool> {
  /// [fixed]: a test's answer, whatever the app does.
  AlertForegroundCubit(Deps deps, [bool? fixed]) : super(fixed ?? _front(WidgetsBinding.instance.lifecycleState)) {
    if (fixed != null) return;
    final life = AppLifecycleListener(onStateChange: (s) => emit(_front(s)));
    onClose(life.dispose);
  }

  static bool _front(AppLifecycleState? s) =>
      s == null || s == AppLifecycleState.resumed || s == AppLifecycleState.inactive;

  /// Tests.
  void set(bool v) => emit(v);
}

/// The app is active (resumed). False while `inactive`: still on screen,
/// but maybe leaving it (Android keeps the activity STOPPING for 1-3 s after
/// Home, W6V-2); alerts that arrive then are posted if the app does leave.
class AlertActiveCubit extends AppCubit<bool> {
  /// [fixed]: a test's answer, whatever the app does.
  AlertActiveCubit(Deps deps, [bool? fixed]) : super(fixed ?? _active(WidgetsBinding.instance.lifecycleState)) {
    if (fixed != null) return;
    final life = AppLifecycleListener(onStateChange: (s) => emit(_active(s)));
    onClose(life.dispose);
  }

  static bool _active(AppLifecycleState? s) => s == null || s == AppLifecycleState.resumed;

  /// Tests.
  void set(bool v) => emit(v);
}

/// The in-app banners / toasts, newest first.
class InAppAlertsCubit extends AppCubit<List<InAppAlert>> {
  InAppAlertsCubit(Deps deps) : super(deps.read<AlertCenter>().banners) {
    follow(deps.read<AlertCenter>().bannerChanges, emit);
  }
}

/// The Home badge (tablet rail Home, phone Sessions tab): sessions that need
/// you across every computer; rises as "needs you" alerts arrive. Mock: the
/// design's number.
class AlertsHomeBadgeCubit extends ComputedCubit<int> {
  AlertsHomeBadgeCubit(Deps deps)
    : super(deps, (deps) {
        if (!deps.read<AlertsLive>().it) return Mock.needsYouBadge;
        return deps.watch<NeedsYouCountCubit>().state;
      });
}

void registerAlertsDataAlerts(Deps deps) {
  deps.lazy<AlertsLive>((deps) => AlertsLive(deps.read<SessionsLive>().it));
  // Where background alerts are posted. Default: W6-B's `pd/alerts` channel
  // on Android when live (`postAlert` / `cancelAlert`), nothing otherwise
  // (iOS: in-app only, D-15). The integrator may point it at W6-B's
  // `AlertsPlatform` (same channel, same arguments).
  deps.lazy<AlertPoster>((deps) {
    if (!deps.read<AlertsLive>().it) return const NoopAlertPoster();
    return Platform.isAndroid ? ChannelAlertPoster() : const NoopAlertPoster();
  });
  deps.lazy<AlertForegroundCubit>(AlertForegroundCubit.new);
  deps.lazy<AlertActiveCubit>(AlertActiveCubit.new);
  // The alert center: one tracker per saved computer, banners, posts.
  deps.lazy<AlertCenter>((deps) {
    final live = deps.read<AlertsLive>().it;
    final prefs = deps.read<PrefsStore>();
    final local = deps.read<SessionsLocal>();
    final muted = MutedProjects(prefs);
    final center = AlertCenter(
      linkOf: deps.read<SessionLinkOf>().it,
      poster: deps.read<AlertPoster>(),
      prefsOf: (cid) {
        final rowMutes = local.mutes(cid);
        return AlertPrefs(
          needsYou: prefs.get(SettingsPrefs.notifyNeedsYou),
          finished: prefs.get(SettingsPrefs.notifyFinished),
          projectMuted: (root) => muted.isMuted(cid, root),
          sessionMuted: (id) => rowMutes.contains(muteIdOf(id)),
        );
      },
      lockVisible: () => prefs.get(SettingsPrefs.lockScreenDetails),
      sessionMuted: (key, chat) async {
        // A chat muted from P5 is kept under its Claude session id (`meta.sid`),
        // which the phone's chat copy knows.
        if (!chat) return false;
        final mutes = local.mutes(key.computer);
        if (!mutes.any((m) => m.startsWith('s:'))) return false;
        final store = await deps.read<AppChatStore>().it;
        final c = await store.findChat(key.computer, key.id);
        final sid = c?.meta?['sid'];
        return sid is String && sid.isNotEmpty && mutes.contains(muteIdOf(key.id, sid: sid));
      },
      peek: (a) {
        final peeker = deps.read<PendingPeeker>();
        return peeker.peek(
          LiveSession(
            key: a.key,
            label: a.name,
            rawStatus: 'blocked',
            chat: a.chat,
            ws: a.ws,
            computerName: '',
            // A fresh signature per alert: the peeker keeps an answer per
            // (status, since), and this is a new request.
            since: DateTime.now(),
            raw: a.row,
          ),
        );
      },
    );
    deps.onClose(center.dispose);
  
    center.setActive(deps.read<AlertActiveCubit>().state);
    center.setForeground(deps.read<AlertForegroundCubit>().state);
    deps.onClose(deps.listen((AlertActiveCubit c) => c.state, (_, v) => center.setActive(v)).close);
    deps.onClose(deps.listen((AlertForegroundCubit c) => c.state, (_, v) => center.setForeground(v)).close);
  
    if (live) {
      List<AlertComputer> fed = const [];
      void feed(SessionsSnapshot s) {
        final list = [for (final c in s.computers) AlertComputer(id: c.id, name: c.name)];
        if (list.length == fed.length && Iterable.generate(list.length).every((i) => list[i] == fed[i])) return;
        fed = list;
        center.setComputers(list);
      }
  
      final index = deps.read<SessionsSnapshotCubit>();
      feed(index.state);
      deps.onClose(index.stream.listen(feed).cancel);
    }
    return center;
  });
  deps.lazy<InAppAlertsCubit>(InAppAlertsCubit.new);
  deps.lazy<AlertsHomeBadgeCubit>(AlertsHomeBadgeCubit.new);
}
