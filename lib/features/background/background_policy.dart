// Background policy (NOTIF-4, SET-2; D-7): which computers stay connected
// while the app is in the background, and whether the Android foreground
// service runs.
//
//  - Kept in the background = every saved computer with its own
//    `keepConnected` on, while the global "Keep connected in the background"
//    (`settings.keepConnected`) is on, on a platform that can run in the
//    background (Android; iOS is in-app only, D-15). A computer that removed
//    this device (401) is not kept.
//  - In the background the hub keeps those links open and pinging
//    (`LinkHub.paused(keep:)`); every other link stops pinging and closes
//    after the 30 s grace period (`PdLink.backgroundGrace`). Back in front,
//    every link is checked and reopened (`LinkHub.resumed`).
//  - The foreground service ("Watching N computers") runs whenever at least
//    one computer is kept, in front too: Android 12+ refuses to start a
//    foreground service from the background, so it is started while the app
//    is visible (as the Tauri app did, `monitor.rs` `reconcile`). When the
//    system refuses anyway, it is asked again on the next resume.
//  - Re-applied on every change of the saved computers, of the global
//    switch, of a link being removed / coming back, and of the app's
//    lifecycle. Changing a computer's switch while in the background takes
//    effect at once (kept → its link reopens; no longer kept → it closes
//    after the grace period).
//  - iOS (W7-B request 1): the app holds one background task while it is
//    off screen. The policy ends it (`BackgroundGrace.end`, `pd/platform
//    endBackgroundGrace`) when its grace ends ([BackgroundPolicy.iosGrace],
//    under iOS's ~30 s limit, so iOS never ends the task itself) or when the
//    app is back in front, whichever comes first. A no-op on Android.
//
// [BackgroundPolicy] is plain Dart (tests drive [appPaused] / [appResumed]);
// background_providers.dart connects it to the app's lifecycle.
//
// Owner: W6-C (background policy).

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/link/link.dart';
import '../computers/data/computer.dart';
import '../prefs/prefs_store.dart';
import '../settings/data/settings_prefs.dart';
import 'background_grace.dart';
import 'background_service.dart';

/// What the app does in the background: the computers kept connected.
@immutable
class BackgroundPlan {
  const BackgroundPlan([this.keep = const {}]);

  static const none = BackgroundPlan();

  /// Ids of the computers whose links stay open in the background.
  final Set<String> keep;

  /// How many computers are watched ("Watching N computers").
  int get count => keep.length;

  /// Whether the foreground service runs.
  bool get service => keep.isNotEmpty;

  /// The service notification's text.
  String get text => watchingText(count);

  bool kept(String computer) => keep.contains(computer);

  @override
  bool operator ==(Object other) => other is BackgroundPlan && setEquals(other.keep, keep);

  @override
  int get hashCode => Object.hashAllUnordered(keep);

  @override
  String toString() => 'BackgroundPlan(${keep.join(', ')})';
}

/// The plan for [computers]: see the top of this file.
BackgroundPlan planBackground({
  required bool supported,
  required bool keepConnected,
  required Iterable<SavedComputer> computers,
  Set<String> removed = const {},
}) {
  if (!supported || !keepConnected) return BackgroundPlan.none;
  final keep = <String>{
    for (final c in computers)
      if (c.keepConnected && !removed.contains(c.id)) c.id,
  };
  return keep.isEmpty ? BackgroundPlan.none : BackgroundPlan(Set.unmodifiable(keep));
}

/// Applies [planBackground] to the [hub] and the [service], live.
class BackgroundPolicy {
  BackgroundPolicy({
    required this.hub,
    required this.store,
    required this.prefs,
    this.service = const NoBackgroundService(),
    this.supported = true,
    this.grace = const NoBackgroundGrace(),
    this.graceTime = iosGrace,
    bool background = false,
  }) : _background = background {
    _computers = store.all;
    _keepOn = prefs.get(SettingsPrefs.keepConnected);
    _plan = _compute();
    _subs.add(store.changes().listen((list) {
      _computers = list;
      _update();
    }));
    _subs.add(prefs.changes().where((c) => c.name == SettingsPrefs.keepConnected.name).listen((_) {
      _keepOn = prefs.get(SettingsPrefs.keepConnected);
      _update();
    }));
    // A computer that removed this device stops counting; after a new
    // pairing (a new key) it comes back online and counts again.
    _subs.add(hub.notices.listen((n) {
      if (n is LinkRemoved || n is LinkOnline) _update();
    }));
    if (_background) {
      _applyHub();
      _startGrace();
    }
    _syncService();
  }

  /// How long the iOS background task is held: under iOS's limit (about
  /// 30 s), so the task is ended by the app, not by iOS (W7-B request 1).
  static const iosGrace = Duration(seconds: 25);

  final LinkHub hub;
  final ComputerStore store;
  final PrefsStore prefs;
  final BackgroundService service;

  /// False on iOS (D-15): nothing is kept, no service.
  final bool supported;

  /// Ends the iOS background task ([NoBackgroundGrace] on Android).
  final BackgroundGrace grace;

  /// When [grace] is ended after the app went to the background.
  final Duration graceTime;

  Timer? _graceTimer;

  final List<StreamSubscription<Object?>> _subs = [];
  final _plans = StreamController<BackgroundPlan>.broadcast();
  List<SavedComputer> _computers = const [];
  bool _keepOn = true;
  late BackgroundPlan _plan;
  bool _background;
  bool _disposed = false;

  // The service: what was last applied ((on, text); null = not yet), and a
  // call in flight (one at a time; [_again] = the plan changed meanwhile).
  (bool, String)? _applied;
  bool _busy = false;
  bool _again = false;

  /// The current plan.
  BackgroundPlan get plan => _plan;

  /// Every new plan.
  Stream<BackgroundPlan> get plans => _plans.stream;

  /// The app is in the background (as last told).
  bool get background => _background;

  /// Whether the service is believed to run (last applied state).
  bool get serviceRunning => _applied?.$1 ?? false;

  /// The app went to the background (paused, or the activity is gone while
  /// the engine lives on).
  void appPaused() {
    if (_disposed) return;
    _background = true;
    _applyHub();
    // Run again after every other lifecycle listener of this frame: an
    // older listener that pauses the whole hub (`hub.paused()` with nothing
    // kept) must not win over the plan.
    scheduleMicrotask(() {
      if (!_disposed && _background) _applyHub();
    });
    _startGrace();
    _syncService();
  }

  /// The app is in front again: every link is checked and reopened, and a
  /// service start the system refused in the background is asked again.
  void appResumed() {
    if (_disposed) return;
    final was = _background;
    _background = false;
    if (was) _endGrace();
    hub.resumed();
    _syncService();
  }

  /// Stops listening and stops the service (nothing left to keep alive).
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _graceTimer?.cancel();
    _graceTimer = null;
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    _subs.clear();
    unawaited(_plans.close());
    if (_applied?.$1 ?? true) {
      unawaited(service.set(on: false, text: '', count: 0).catchError((Object _) => false));
    }
  }

  // ---- internals ----

  Set<String> _removed() => {
    for (final c in _computers)
      if (hub.computers.contains(c.id) && hub.link(c.id).status.removed) c.id,
  };

  BackgroundPlan _compute() =>
      planBackground(supported: supported, keepConnected: _keepOn, computers: _computers, removed: _removed());

  void _update() {
    if (_disposed) return;
    final next = _compute();
    if (next == _plan) return;
    _plan = next;
    _plans.add(next);
    if (_background) _applyHub();
    _syncService();
  }

  void _applyHub() => hub.paused(keep: _plan.keep);

  // iOS grace: one timer per stay in the background (a `detached` after
  // `paused` keeps the first one); ended at [graceTime] or on resume.
  void _startGrace() {
    if (_graceTimer != null) return;
    _graceTimer = hub.clock.timer(graceTime, () {
      _graceTimer = null;
      if (!_disposed && _background) _callGrace();
    });
  }

  void _endGrace() {
    _graceTimer?.cancel();
    _graceTimer = null;
    _callGrace();
  }

  void _callGrace() => unawaited(grace.end().catchError((Object _) {}));

  void _syncService() {
    if (_disposed) return;
    if (_busy) {
      _again = true;
      return;
    }
    final want = (_plan.service, _plan.service ? _plan.text : '');
    if (_applied == want) return;
    _busy = true;
    final count = _plan.count;
    service
        .set(on: want.$1, text: want.$2, count: count)
        .catchError((Object _) => false)
        .then((ok) {
          _busy = false;
          if (ok) _applied = want;
          // Refused (Android will not start it from the background): left
          // for the next resume, or the next change of the plan.
          if (_again) {
            _again = false;
            _syncService();
          }
        });
  }
}
