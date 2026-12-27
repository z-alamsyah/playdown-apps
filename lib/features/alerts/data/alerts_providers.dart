// Riverpod access to the alerts (NOTIF-1, NOTIF-2).
//
// Live or mock, like the other features: while the app is not wired to the
// saved computers (`sessionsLiveProvider` false: goldens, the gallery, other
// units' tests) the alert center watches nothing and no banner shows, so no
// golden needs an override. main.dart should read [alertCenterProvider] once
// at start (like `sessionsIndexProvider`) so the trackers see every list.
//
// Overrides for the integrator / tests:
//   alertPosterProvider.overrideWithValue(W6-B's poster)   // system notifications
//   alertForegroundProvider.overrideWith(() => FixedForeground(true))
//   alertActiveProvider.overrideWith(() => FixedActive(false))
//
// Owner: W6-A (alerts + banners).

import 'dart:io' show Platform;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/mock/fixtures.dart' show Mock;
import '../../../data/providers.dart' show chatStoreProvider;
import '../../prefs/prefs_store.dart';
import '../../sessions/data/local_store.dart' show muteIdOf;
import '../../sessions/data/models.dart' show LiveSession, SessionsSnapshot;
import '../../sessions/data/providers.dart'
    show
        needsYouCountProvider,
        pendingPeekerProvider,
        sessionLinkOfProvider,
        sessionsLiveProvider,
        sessionsLocalProvider,
        sessionsSnapshotProvider;
import '../../settings/data/muted_projects.dart' show MutedProjects;
import '../../settings/data/settings_prefs.dart' show SettingsPrefs;
import 'alert_center.dart';
import 'alert_models.dart';
import 'poster.dart';

/// True when alerts come from the paired computers; false = mock (nothing).
final alertsLiveProvider = Provider<bool>((ref) => ref.watch(sessionsLiveProvider));

/// Where background alerts are posted. Default: W6-B's `pd/alerts` channel
/// on Android when live (`postAlert` / `cancelAlert`), nothing otherwise
/// (iOS: in-app only, D-15). The integrator may point it at W6-B's
/// `alertsPlatformProvider` (same channel, same arguments).
final alertPosterProvider = Provider<AlertPoster>((ref) {
  if (!ref.watch(alertsLiveProvider)) return const NoopAlertPoster();
  return Platform.isAndroid ? ChannelAlertPoster() : const NoopAlertPoster();
});

/// The app is on screen (resumed / inactive) rather than in the background
/// (hidden / paused / detached).
final alertForegroundProvider = NotifierProvider<AlertForeground, bool>(AlertForeground.new);

class AlertForeground extends Notifier<bool> {
  @override
  bool build() {
    final life = AppLifecycleListener(
      onStateChange: (s) => state = s == AppLifecycleState.resumed || s == AppLifecycleState.inactive,
    );
    ref.onDispose(life.dispose);
    final now = WidgetsBinding.instance.lifecycleState;
    return now == null || now == AppLifecycleState.resumed || now == AppLifecycleState.inactive;
  }

  /// Tests.
  void set(bool v) => state = v;
}

/// A fixed foreground state (tests).
class FixedForeground extends AlertForeground {
  FixedForeground(this.value);

  final bool value;

  @override
  bool build() => value;
}

/// The app is active (resumed). False while `inactive`: still on screen,
/// but maybe leaving it (Android keeps the activity STOPPING for 1-3 s after
/// Home, W6V-2); alerts that arrive then are posted if the app does leave.
final alertActiveProvider = NotifierProvider<AlertActive, bool>(AlertActive.new);

class AlertActive extends Notifier<bool> {
  @override
  bool build() {
    final life = AppLifecycleListener(onStateChange: (s) => state = s == AppLifecycleState.resumed);
    ref.onDispose(life.dispose);
    final now = WidgetsBinding.instance.lifecycleState;
    return now == null || now == AppLifecycleState.resumed;
  }

  /// Tests.
  void set(bool v) => state = v;
}

/// A fixed active state (tests).
class FixedActive extends AlertActive {
  FixedActive(this.value);

  final bool value;

  @override
  bool build() => value;
}

/// The alert center: one tracker per saved computer, banners, posts.
final alertCenterProvider = Provider<AlertCenter>((ref) {
  final live = ref.watch(alertsLiveProvider);
  final prefs = ref.watch(prefsStoreProvider);
  final local = ref.watch(sessionsLocalProvider);
  final muted = MutedProjects(prefs);
  final center = AlertCenter(
    linkOf: ref.watch(sessionLinkOfProvider),
    poster: ref.watch(alertPosterProvider),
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
      final store = await ref.read(chatStoreProvider);
      final c = await store.findChat(key.computer, key.id);
      final sid = c?.meta?['sid'];
      return sid is String && sid.isNotEmpty && mutes.contains(muteIdOf(key.id, sid: sid));
    },
    peek: (a) {
      final peeker = ref.read(pendingPeekerProvider);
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
  ref.onDispose(center.dispose);

  center.setActive(ref.read(alertActiveProvider));
  center.setForeground(ref.read(alertForegroundProvider));
  ref.listen<bool>(alertActiveProvider, (_, v) => center.setActive(v));
  ref.listen<bool>(alertForegroundProvider, (_, v) => center.setForeground(v));

  if (live) {
    List<AlertComputer> fed = const [];
    void feed(SessionsSnapshot s) {
      final list = [for (final c in s.computers) AlertComputer(id: c.id, name: c.name)];
      if (list.length == fed.length && Iterable.generate(list.length).every((i) => list[i] == fed[i])) return;
      fed = list;
      center.setComputers(list);
    }

    feed(ref.read(sessionsSnapshotProvider));
    ref.listen<SessionsSnapshot>(sessionsSnapshotProvider, (_, s) => feed(s));
  }
  return center;
});

/// The in-app banners / toasts, newest first.
final inAppAlertsProvider = NotifierProvider<InAppAlerts, List<InAppAlert>>(InAppAlerts.new);

class InAppAlerts extends Notifier<List<InAppAlert>> {
  @override
  List<InAppAlert> build() {
    final center = ref.watch(alertCenterProvider);
    final sub = center.bannerChanges.listen((b) => state = b);
    ref.onDispose(sub.cancel);
    return center.banners;
  }

  @override
  bool updateShouldNotify(List<InAppAlert> previous, List<InAppAlert> next) => !identical(previous, next);
}

/// The Home badge (tablet rail Home, phone Sessions tab): sessions that need
/// you across every computer; rises as "needs you" alerts arrive. Mock: the
/// design's number.
final alertsHomeBadgeProvider = Provider<int>((ref) {
  if (!ref.watch(alertsLiveProvider)) return Mock.needsYouBadge;
  return ref.watch(needsYouCountProvider);
});
