// NOTIF-3: a tap on an alert notification opens that session (phone: P4;
// tablet: its folder with the session's tab active), from a cold start
// (Android keeps the tap until Dart takes it) or a warm one.
//
// The request is held until the computer's link is up and its sessions are
// listed, at most 15 s (Tauri `TabletApp.svelte` `handleOpen` / `want`):
// right after a cold start the link is still connecting, and P4 / T3 of a
// session the phone does not know yet would show nothing. The newest tap
// wins; a computer that is not paired (forgotten) is ignored. When the
// session is gone by then, the computer's place opens without it (phone
// home, tablet folder or home). When the link is still down after 15 s the
// request is dropped (as Tauri).
//
// The integrator gives the place to the router:
//
//   holder.consumer = (t) => openAlertTarget(router, t, tablet: layoutClass.isTablet);
//
// A target that is ready before the consumer is set waits for it.
//
// On the phone, P4 is pushed over Sessions (P1), so Android Back from a
// session opened by a notification returns to Sessions instead of closing
// the app (W6D-2). The tablet replaces the stack (go), as before.
//
// Owner: W6-B (Android notifications).

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart' show Routes;
import '../../../data/link/link.dart' show LinkState, LinkStatus;
import '../../../data/sync/clock.dart';
import '../../sessions/data/link_port.dart' show SessionLink;
import '../data/compose.dart' show alertLocation;
import 'alerts_channel.dart' show AlertOpenRequest;

/// Where a notification tap goes, once the link is ready.
@immutable
class AlertOpenTarget {
  const AlertOpenTarget({required this.computer, this.session = '', this.ws = '', this.root = ''});

  final String computer;

  /// '' when the session is gone: the computer's place opens without it.
  final String session;
  final String ws;

  /// The folder's absolute path ('' when unknown: on the tablet the router
  /// finds it from the session, `sessionRoot`).
  final String root;

  /// The router location: phone P4 `/session/:cid/:sid`, tablet T3
  /// `/t/folder/:cid/:root?session=`; without a session the phone's home,
  /// or on the tablet the folder (or home).
  String location({required bool tablet}) {
    if (session.isNotEmpty) return alertLocation(computer: computer, session: session, root: root, tablet: tablet);
    if (!tablet) return Routes.sessions;
    return root.isNotEmpty ? Routes.tFolderOf(computer, root) : Routes.tHome;
  }

  @override
  bool operator ==(Object other) =>
      other is AlertOpenTarget &&
      other.computer == computer &&
      other.session == session &&
      other.ws == ws &&
      other.root == root;

  @override
  int get hashCode => Object.hash(computer, session, ws, root);

  @override
  String toString() => 'AlertOpenTarget($computer/$session, ws=$ws, root=$root)';
}

/// Opens [t] on [router]. Tablet: the place replaces the stack. Phone: the
/// stack becomes Sessions with the session pushed on top, so Back (the
/// in-app arrow or Android Back) returns to Sessions (W6D-2).
void openAlertTarget(GoRouter router, AlertOpenTarget t, {required bool tablet}) {
  final location = t.location(tablet: tablet);
  if (tablet || location == Routes.sessions) {
    router.go(location);
    return;
  }
  router.go(Routes.sessions);
  unawaited(router.push<void>(location));
}

class AlertOpenHolder {
  AlertOpenHolder({
    required this.linkOf,
    required this.isPaired,
    this.retry,
    this.clock = const SyncClock(),
    this.hold = const Duration(seconds: 15),
  });

  /// The computer's link (status and its changes).
  final SessionLink Function(String computer) linkOf;

  /// The computer is saved on this phone.
  final bool Function(String computer) isPaired;

  /// Try the computer's link now (it may be waiting out a backoff).
  final void Function(String computer)? retry;
  final SyncClock clock;

  /// TabletApp.svelte: 15 s.
  final Duration hold;

  void Function(AlertOpenTarget t)? _consumer;
  AlertOpenTarget? _unclaimed;
  AlertOpenRequest? _waiting;
  StreamSubscription<LinkStatus>? _sub;
  Timer? _timer;
  final List<String> _seen = [];
  bool _disposed = false;

  /// The request being held (null when none).
  AlertOpenRequest? get waiting => _waiting;

  /// Who opens the place (the router). A target that was ready before gets
  /// to it now.
  set consumer(void Function(AlertOpenTarget t)? fn) {
    _consumer = fn;
    final t = _unclaimed;
    if (fn != null && t != null) {
      _unclaimed = null;
      fn(t);
    }
  }

  /// A tap (from `open` or `takeOpen`). The same tap twice counts once.
  void request(AlertOpenRequest r) {
    if (_disposed) return;
    if (r.id.isNotEmpty) {
      if (_seen.contains(r.id)) return;
      _seen.add(r.id);
      if (_seen.length > 20) _seen.removeAt(0);
    }
    if (!isPaired(r.computer)) return;
    _stopWaiting();
    _waiting = r;
    final link = linkOf(r.computer);
    if (_resolve(r, link.status, last: false)) return;
    final st = link.status.state;
    if (st == LinkState.down || st == LinkState.idle) retry?.call(r.computer);
    _sub = link.statusChanges.listen((s) {
      if (identical(_waiting, r)) _resolve(r, s, last: false);
    });
    _timer = clock.timer(hold, () {
      if (identical(_waiting, r)) _resolve(r, linkOf(r.computer).status, last: true);
    });
  }

  /// True when [r] was settled (opened or dropped).
  bool _resolve(AlertOpenRequest r, LinkStatus s, {required bool last}) {
    if (!s.online) {
      if (last) _stopWaiting();
      return last;
    }
    final listed = r.session.isNotEmpty && s.sessions.any((j) => '${j['id']}' == r.session);
    // The list has not come yet (or the computer has no sessions at all):
    // wait for it, up to [hold].
    final known = s.sessions.isNotEmpty || s.playdownClosed;
    if (!listed && r.session.isNotEmpty && !known && !last) return false;
    var root = r.root;
    if (root.isEmpty && r.ws.isNotEmpty) {
      for (final w in s.workspaces) {
        if (w.ws == r.ws && w.root.isNotEmpty) {
          root = w.root;
          break;
        }
      }
    }
    _stopWaiting();
    _deliver(AlertOpenTarget(computer: r.computer, session: listed ? r.session : '', ws: r.ws, root: root));
    return true;
  }

  void _deliver(AlertOpenTarget t) {
    final fn = _consumer;
    if (fn == null) {
      _unclaimed = t;
    } else {
      fn(t);
    }
  }

  void _stopWaiting() {
    _waiting = null;
    _timer?.cancel();
    _timer = null;
    final s = _sub;
    _sub = null;
    if (s != null) unawaited(s.cancel());
  }

  void dispose() {
    _disposed = true;
    _stopWaiting();
    _consumer = null;
    _unclaimed = null;
  }
}
