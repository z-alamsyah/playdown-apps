// NOTIF-1 / NOTIF-2 at run time: one [AlertTracker] per saved computer over
// its link, and where each alert goes.
//
//  - App on screen: an in-app banner (phone P1b) / toast (tablet T3e), not
//    for the session on screen. "Needs you" stays until answered, opened or
//    closed; "Finished" closes itself after 4 s.
//  - App in the background (D-7: the foreground service keeps this engine
//    and the links alive): a system notification through [AlertPoster]
//    (W6-B). A Claude chat's request is read first (row `pv`, else a peek of
//    at most 3 s, TR/monitor.rs ASK_WAIT) so the text says what it asks and
//    Allow / Deny can answer it.
//  - A "needs you" alert is withdrawn (banner closed, notification
//    cancelled by key) when its session leaves `blocked` or is gone.
//  - App on screen but not active (Flutter `inactive`: e.g. the 1-3 s after
//    Home while Android still stops the activity, or a system sheet over
//    it): a banner, kept as "unseen". If the app then goes to the
//    background, every unseen banner still showing becomes a system
//    notification (the banner closes); back to active, the user sees them
//    (W6V-2).
//
// The first `sessions` list is a baseline (no alerts), and again after
// Playdown quit. After a lost connection the first list alerts for what
// happened meanwhile, unless the app was opened since: the lists on screen
// show it then.
//
// Owner: W6-A (alerts + banners).

import 'dart:async';

import '../../../data/link/link.dart' show LinkState, LinkStatus;
import '../../../data/sync/clock.dart';
import '../../sessions/data/link_port.dart';
import '../../sessions/data/models.dart' show PendingRequest, SessionKey;
import 'alert_models.dart';
import 'compose.dart';
import 'on_screen.dart';
import 'poster.dart';
import 'tracker.dart';

/// What a chat waits for (row `pv`, else attach + read + detach); null when
/// unknown in time.
typedef AlertPeek = Future<PendingRequest?> Function(Alert a);

/// The session is muted under an id only known asynchronously (a chat's
/// Claude session id from the phone's chat copy).
typedef AlertSessionMuted = Future<bool> Function(SessionKey key, bool chat);

class AlertCenter {
  AlertCenter({
    required this.linkOf,
    required this.prefsOf,
    this.poster = const NoopAlertPoster(),
    this.peek,
    this.sessionMuted,
    this.lockVisible = _no,
    OnScreenSessions? onScreen,
    this.clock = const SyncClock(),
    this.finishedFor = const Duration(seconds: 4),
    this.peekWait = const Duration(seconds: 3),
    this.maxBanners = 20,
    this.cooldown = AlertTracker.defaultCooldown,
  }) : onScreen = onScreen ?? OnScreenSessions();

  static bool _no() => false;

  final SessionLink Function(String computer) linkOf;

  /// The user's choices for one computer (toggles, muted projects, row-id
  /// session mutes), read at every list.
  final AlertPrefs Function(String computer) prefsOf;
  final AlertPoster poster;
  final AlertPeek? peek;
  final AlertSessionMuted? sessionMuted;

  /// Settings ▸ Details on the lock screen.
  final bool Function() lockVisible;
  final OnScreenSessions onScreen;
  final SyncClock clock;

  /// How long a "finished" banner stays (P1b, T3e: 4 s).
  final Duration finishedFor;

  /// The longest wait for a chat's request before posting anyway.
  final Duration peekWait;

  /// Banners kept (oldest dropped).
  final int maxBanners;
  final Duration cooldown;

  final Map<String, _Watch> _watch = {};
  final Map<String, AlertComputer> _computers = {};
  List<InAppAlert> _banners = const [];
  final Map<String, Timer> _timers = {};
  final Map<String, int> _gen = {};
  final _ctl = StreamController<List<InAppAlert>>.broadcast(sync: true);
  final _posts = StreamController<AlertPost>.broadcast(sync: true);
  bool _foreground = true;
  bool _active = true;

  /// Banners added while on screen but not active, not seen yet (always a
  /// subset of [_banners]; insertion order = arrival order).
  final Map<String, _Unseen> _unseen = {};
  bool _disposed = false;

  /// In-app banners, newest first.
  List<InAppAlert> get banners => _banners;

  /// A new list after every change (not replayed: read [banners] first).
  Stream<List<InAppAlert>> get bannerChanges => _ctl.stream;

  /// Every system notification posted (for tests and the debug log).
  Stream<AlertPost> get posted => _posts.stream;

  bool get foreground => _foreground;

  /// On screen and active (Flutter `resumed`).
  bool get active => _active;

  /// The tracker of [computer] (tests); null when not watched.
  AlertTracker? trackerOf(String computer) => _watch[computer]?.tracker;

  // --------------------------------------------------------------- inputs

  /// The saved computers. Links are watched for these only; a forgotten
  /// computer's alerts are taken back.
  void setComputers(List<AlertComputer> list) {
    if (_disposed) return;
    final ids = {for (final c in list) c.id};
    for (final id in _watch.keys.where((k) => !ids.contains(k)).toList()) {
      final w = _watch.remove(id)!;
      for (final sid in w.tracker.alerted) {
        _withdraw(alertKeyOf(id, sid));
      }
      _dropBannersOf(id);
      w.cancel();
    }
    _computers
      ..clear()
      ..addEntries([for (final c in list) MapEntry(c.id, c)]);
    for (final c in list) {
      final link = linkOf(c.id);
      final w = _watch[c.id];
      if (w != null && w.link == link) continue;
      w?.cancel();
      _watch[c.id] = _Watch(c.id, link, this);
    }
  }

  /// The app came to the foreground (true) or went to the background.
  void setForeground(bool v) {
    if (_foreground == v) return;
    _foreground = v;
    if (onScreen.setForeground(v)) _pruneOnScreen();
    if (!v) _postUnseen();
  }

  /// The app is active (true, Flutter `resumed`) or only on screen (false,
  /// `inactive`: maybe leaving). Alerts that arrive while not active still
  /// show as banners, and are posted if the app then goes to the
  /// background ([setForeground] false) before becoming active again.
  void setActive(bool v) {
    if (_active == v) return;
    _active = v;
    if (v && _foreground) _unseen.clear();
  }

  /// The router moved to [location].
  void setLocation(String location) {
    if (onScreen.setLocation(location)) _pruneOnScreen();
  }

  /// [owner] shows [sessions] (tablet active tabs).
  void reportOnScreen(Object owner, Set<SessionKey> sessions) {
    if (onScreen.report(owner, sessions)) _pruneOnScreen();
  }

  void clearOnScreen(Object owner) {
    if (onScreen.clear(owner)) _pruneOnScreen();
  }

  // -------------------------------------------------------------- actions

  /// ✕ or swipe on a banner.
  void dismiss(String key) {
    final b = _find(key);
    if (b == null) return;
    // Closed by hand: nothing left for the tracker to withdraw.
    _watch[b.alert.computer]?.tracker.dropAlerted(b.alert.session);
    _removeBanner(key);
  }

  /// A tap on a banner: it closes (the session opens and is on screen).
  /// Returns the location to open on [tablet].
  String? open(String key, {required bool tablet}) {
    final b = _find(key);
    if (b == null) return null;
    _removeBanner(key);
    unawaited(poster.cancel(key));
    return alertLocation(computer: b.alert.computer, session: b.alert.session, root: b.alert.root, tablet: tablet);
  }

  /// Allow / Deny on a notification (D-12): `ui_allow` / `ui_deny {id, req}`
  /// on the computer's link. False when [act] is unknown or the link is not
  /// up (the notification stays).
  bool answer({required String computer, required String session, required String req, required String act}) {
    final op = switch (act) {
      'allow' => 'ui_allow',
      'deny' => 'ui_deny',
      _ => null,
    };
    if (op == null || req.isEmpty) return false;
    final w = _watch[computer];
    if (w == null || !w.link.send({'op': op, 'id': session, 'req': req})) return false;
    final key = alertKeyOf(computer, session);
    unawaited(poster.cancel(key));
    _removeBanner(key);
    return true;
  }

  void dispose() {
    _disposed = true;
    for (final w in _watch.values) {
      w.cancel();
    }
    _watch.clear();
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
    unawaited(_ctl.close());
    unawaited(_posts.close());
  }

  // ------------------------------------------------------------- internals

  void _onBatch(_Watch w, AlertBatch b) {
    for (final sid in b.withdrawn) {
      _withdraw(alertKeyOf(w.id, sid));
    }
    for (final a in b.alerts) {
      unawaited(_deliver(w, a));
    }
  }

  int _bump(String key) => _gen[key] = (_gen[key] ?? 0) + 1;

  Future<void> _deliver(_Watch w, Alert a) async {
    final key = a.notificationKey;
    final gen = _bump(key);
    bool stale() => _disposed || _gen[key] != gen || _watch[w.id] != w;
    if (sessionMuted != null) {
      bool muted = false;
      try {
        muted = await sessionMuted!(a.key, a.chat);
      } catch (_) {}
      if (stale()) return;
      if (muted) {
        w.tracker.dropAlerted(a.session);
        return;
      }
    }
    final pv = PendingRequest.fromJson(a.row['pv']);
    final wantsRequest = a.kind == AlertKind.needsYou && a.chat && pv == null && peek != null;
    final computerName = _computers[w.id]?.name ?? w.id;
    if (_foreground) {
      if (onScreen.contains(a.key)) return;
      _addBanner(
        InAppAlert(
          alert: a,
          computerName: computerName,
          at: clock.now(),
          preview: bannerPreviewOf(a, pv),
          expiresAt: a.kind == AlertKind.finished ? clock.now().add(finishedFor) : null,
        ),
      );
      // Not active: maybe leaving the screen (W6V-2); posted if it does.
      final u = _active ? null : (_unseen[key] = _Unseen(w, a, computerName, pv));
      if (wantsRequest) {
        final r = await _peek(a);
        if (stale() || r == null) return;
        final b = _find(key);
        if (b != null && b.alert.kind == AlertKind.needsYou) _replaceBanner(b.withPreview(bannerPreviewOf(a, r)));
        if (u != null) {
          u.req = r;
          // Posted while the request was still read: replace it (same key)
          // with the text and Allow / Deny.
          if (u.posted) await _post(w, a, computerName, r, again: false);
        }
      }
      return;
    }
    var req = pv;
    if (wantsRequest) req = await _peek(a);
    if (stale()) return;
    await _post(w, a, computerName, req);
  }

  Future<void> _post(_Watch w, Alert a, String computerName, PendingRequest? req, {bool? again}) async {
    final post = composePost(
      computerName: computerName,
      a: a,
      req: req,
      lockVisible: lockVisible(),
      canAct: !w.link.status.viewOnly,
      again: again,
    );
    _posts.add(post);
    await poster.post(post);
  }

  /// The app went to the background: the unseen banners (still showing,
  /// so not answered, opened, closed, withdrawn or expired) move to the
  /// system shade, as if they had arrived now.
  void _postUnseen() {
    if (_unseen.isEmpty) return;
    final list = _unseen.values.toList();
    _unseen.clear();
    for (final u in list) {
      if (_disposed || _watch[u.watch.id] != u.watch || _find(u.alert.notificationKey) == null) continue;
      // The banner closes (the notification replaces it); the tracker keeps
      // the alert so leaving `blocked` still cancels the notification.
      _removeBanner(u.alert.notificationKey);
      u.posted = true;
      unawaited(_post(u.watch, u.alert, u.computerName, u.req));
    }
  }

  Future<PendingRequest?> _peek(Alert a) async {
    try {
      return await peek!(a).timeout(peekWait, onTimeout: () => null);
    } catch (_) {
      return null;
    }
  }

  void _withdraw(String key) {
    _bump(key);
    _removeBanner(key);
    unawaited(poster.cancel(key));
  }

  InAppAlert? _find(String key) {
    for (final b in _banners) {
      if (b.key == key) return b;
    }
    return null;
  }

  void _addBanner(InAppAlert b) {
    _timers.remove(b.key)?.cancel();
    final next = [b, for (final x in _banners) if (x.key != b.key) x];
    while (next.length > maxBanners) {
      final k = next.removeLast().key;
      _timers.remove(k)?.cancel();
      _unseen.remove(k);
    }
    final end = b.expiresAt;
    if (end != null) {
      _timers[b.key] = clock.timer(end.difference(b.at), () {
        _timers.remove(b.key);
        if (identical(_find(b.key), b)) _removeBanner(b.key);
      });
    }
    _set(next);
  }

  void _replaceBanner(InAppAlert b) {
    _set([for (final x in _banners) x.key == b.key ? b : x]);
  }

  void _removeBanner(String key) {
    _timers.remove(key)?.cancel();
    _unseen.remove(key);
    if (_find(key) == null) return;
    _set([for (final x in _banners) if (x.key != key) x]);
  }

  void _dropBannersOf(String computer) {
    final keep = [for (final x in _banners) if (x.alert.computer != computer) x];
    if (keep.length == _banners.length) return;
    for (final x in _banners) {
      if (x.alert.computer == computer) {
        _timers.remove(x.key)?.cancel();
        _unseen.remove(x.key);
      }
    }
    _set(keep);
  }

  void _pruneOnScreen() {
    final shown = onScreen.current;
    if (shown.isEmpty) return;
    for (final b in List.of(_banners)) {
      if (shown.contains(b.session)) {
        _removeBanner(b.key);
        unawaited(poster.cancel(b.key));
      }
    }
  }

  void _set(List<InAppAlert> next) {
    if (_disposed) return;
    _banners = List.unmodifiable(next);
    _ctl.add(_banners);
  }
}

/// A banner added while the app was not active (see [AlertCenter.setActive]).
class _Unseen {
  _Unseen(this.watch, this.alert, this.computerName, this.req);

  final _Watch watch;
  final Alert alert;
  final String computerName;

  /// The request known so far (row `pv`, then the peek's answer).
  PendingRequest? req;

  /// Moved to the system shade (a later peek answer re-posts it).
  bool posted = false;
}

/// The subscriptions and the tracker of one computer.
class _Watch {
  _Watch(this.id, this.link, this.center) : tracker = AlertTracker(computer: id, cooldown: center.cooldown) {
    _wasUp = link.status.state == LinkState.up;
    _subs.add(
      link.statusChanges.listen((LinkStatus s) {
        final up = s.state == LinkState.up;
        if (_wasUp && !up) _dropped();
        _wasUp = up;
      }),
    );
    _offs.add(
      link.on('hello', (ev) {
        if (ev['app'] is String) return; // Playdown's own greeting relayed
        // A new connection's greeting: its lists follow.
        ev['playdown'] == false ? tracker.reset() : _dropped();
      }),
    );
    _offs.add(
      link.on('playdown', (ev) {
        if (ev['up'] == false) tracker.reset();
      }),
    );
    _offs.add(link.on('workspaces', tracker.workspaces));
    _offs.add(
      link.on('sessions', (ev) {
        final catchUp = !center._foreground || _droppedOnScreen;
        center._onBatch(this, tracker.sessions(ev, center.clock.now(), center.prefsOf(id), catchUp: catchUp));
      }),
    );
    // Watched late (the link was already up with lists): what it lists now
    // is the baseline, so the next change is seen as a change.
    final st = link.status;
    if (_wasUp && st.sessions.isNotEmpty) {
      tracker.workspaces({
        'workspaces': [
          for (final w in st.workspaces) {'ws': w.ws, 'root': w.root, 'name': w.name},
        ],
      });
      tracker.sessions({'sessions': st.sessions}, center.clock.now(), center.prefsOf(id));
    }
  }

  final String id;
  final SessionLink link;
  final AlertCenter center;
  final AlertTracker tracker;
  final List<StreamSubscription<Object?>> _subs = [];
  final List<void Function()> _offs = [];
  bool _wasUp = false;
  bool _droppedOnScreen = false;

  void _dropped() {
    if (tracker.baselined) _droppedOnScreen = center._foreground;
    tracker.dropped();
  }

  void cancel() {
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    for (final off in _offs) {
      off();
    }
    _subs.clear();
    _offs.clear();
  }
}
