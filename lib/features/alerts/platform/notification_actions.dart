// Allow / Deny on a "needs you" notification (D-12, NOTIF-3): Android hands
// the press over `pd/alerts` `action`; this sends `ui_allow` / `ui_deny
// {id, req}` on the computer's link and answers whether it went out
// (Android then removes the notification; on false it stays, and a tap
// opens the session).
//
// The buttons only exist for a simple request on a full-access computer
// (W6-A `composePost` leaves `req` empty otherwise) and Android 12+ asks to
// unlock first. Here:
//  - a link that is reconnecting (Doze, a network change) gets up to 7 s
//    (Android gives a receiver about 10 s);
//  - a view-only device sends nothing;
//  - a session that no longer waits (answered on the computer meanwhile)
//    needs no answer: true, so the stale notification goes;
//  - a session that now waits on another request is not answered with the
//    old one: false.
//
// Owner: W6-B (Android notifications).

import 'dart:async';

import '../../../data/link/link.dart' show LinkStatus;
import '../../sessions/data/link_port.dart' show SessionLink;
import 'alerts_channel.dart' show AlertActionRequest;

class AlertActionAnswerer {
  AlertActionAnswerer({required this.linkOf, this.send, this.wait = const Duration(seconds: 7)});

  final SessionLink Function(String computer) linkOf;

  /// Sends the answer; true when it went out. Default: the op on the link.
  /// The integrator may pass W6-A's `AlertCenter.answer`, which also closes
  /// the banner.
  final bool Function(AlertActionRequest r)? send;

  /// The longest wait for the link to come up.
  final Duration wait;

  Future<bool> answer(AlertActionRequest r) async {
    final link = linkOf(r.computer);
    var s = link.status;
    if (!s.online) {
      final up = await _online(link);
      if (up == null) return false;
      s = up;
    }
    if (s.viewOnly) return false;
    if (s.sessions.isNotEmpty) {
      Map<String, dynamic>? row;
      for (final j in s.sessions) {
        if ('${j['id']}' == r.session) {
          row = j;
          break;
        }
      }
      if (row == null || row['status'] != 'blocked') return true;
      final pv = row['pv'];
      if (pv is Map && pv['r'] is String && (pv['r'] as String).isNotEmpty && pv['r'] != r.req) return false;
    }
    final f = send;
    if (f != null) return f(r);
    return link.send({'op': r.allow ? 'ui_allow' : 'ui_deny', 'id': r.session, 'req': r.req});
  }

  Future<LinkStatus?> _online(SessionLink link) async {
    try {
      return await link.statusChanges.firstWhere((s) => s.online).timeout(wait);
    } on TimeoutException {
      return null;
    } on StateError {
      return null; // the link went away
    }
  }
}
