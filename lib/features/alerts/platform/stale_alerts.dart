// "Needs you" notifications left over from an earlier run of the app (the
// process ended, the user answered on the computer, the app started again):
// the alert tracker only takes back what it posted in this run, so these
// would stay with Allow / Deny buttons that nothing answers. At start each
// one is checked against its computer's first sessions list: a session that
// no longer waits (or is gone) loses its notification; a forgotten
// computer's go at once. "Finished" notifications stay (still true).
// A computer that does not answer within [wait] is left alone.
//
// Owner: W6-B (Android notifications).

import 'dart:async';

import '../../../data/link/link.dart' show LinkStatus;
import '../../sessions/data/link_port.dart' show SessionLink;
import 'alerts_channel.dart';

class StaleAlertSweeper {
  StaleAlertSweeper({
    required this.platform,
    required this.linkOf,
    required this.isPaired,
    this.wait = const Duration(seconds: 30),
  });

  final AlertsPlatform platform;
  final SessionLink Function(String computer) linkOf;
  final bool Function(String computer) isPaired;
  final Duration wait;

  /// Takes back the stale notifications; the keys taken back.
  Future<List<String>> sweep() async {
    final shown = await platform.active();
    final byComputer = <String, List<ShownAlert>>{};
    for (final a in shown) {
      if (a.finished || a.session.isEmpty) continue;
      byComputer.putIfAbsent(a.computer, () => []).add(a);
    }
    final gone = <String>[];
    await Future.wait([
      for (final e in byComputer.entries) _sweepComputer(e.key, e.value, gone),
    ]);
    return gone;
  }

  Future<void> _sweepComputer(String computer, List<ShownAlert> alerts, List<String> gone) async {
    if (!isPaired(computer)) {
      for (final a in alerts) {
        await platform.cancel(a.key);
        gone.add(a.key);
      }
      return;
    }
    final s = await _listed(linkOf(computer));
    if (s == null) return;
    for (final a in alerts) {
      final waiting = s.sessions.any((j) => '${j['id']}' == a.session && j['status'] == 'blocked');
      if (!waiting) {
        await platform.cancel(a.key);
        gone.add(a.key);
      }
    }
  }

  /// The link's first status with a sessions list (or Playdown closed:
  /// nothing waits then). After [wait]: the status when the link is up (it
  /// lists no session at all), else null.
  Future<LinkStatus?> _listed(SessionLink link) async {
    bool ready(LinkStatus s) => s.online && (s.sessions.isNotEmpty || s.playdownClosed);
    if (ready(link.status)) return link.status;
    try {
      return await link.statusChanges.firstWhere(ready).timeout(wait);
    } on TimeoutException {
      return link.status.online ? link.status : null;
    } on StateError {
      return null;
    }
  }
}
