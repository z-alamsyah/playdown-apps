// SESS-3 (data): what a blocked chat waits for, so its P1 card can show the
// preview line and answer a simple request with Allow / Deny.
//
//  1. The row's `pv` (S-D1): no round trip.
//  2. A chat open on this phone: its engine already holds `pending`
//     ([PendingPeeker.openPending]).
//  3. Interim (old desktop): `ui_attach {id, v:2, have}`, read `pending` from
//     the `ui` answer, then `ui_detach` (TR/monitor.rs attaches the same way,
//     with a 3 s wait). `have` comes from the phone's chat copy so only
//     missing turns travel. Not detached when a screen opened the chat
//     meanwhile: that would stop its updates.
//
// Concurrent peeks of one session share one request; a result is kept while
// the session stays blocked on the same request.
//
// Owner: W2-A (sessions data).

import 'dart:async';

import '../../../data/sync/clock.dart';
import '../../../data/sync/models.dart' show Json;
import 'link_port.dart';
import 'models.dart';

/// `[ix, h]` pairs of the newest turns the phone holds for a chat row.
typedef HaveOf = Future<List<List<Object>>> Function(SessionKey key);

class PendingPeeker {
  PendingPeeker({
    required this.linkOf,
    this.openPending,
    this.isOpen,
    this.haveOf,
    this.clock = const SyncClock(),
    this.timeout = const Duration(seconds: 3),
  });

  final SessionLink Function(String computer) linkOf;

  /// The `pending` list of a chat whose engine is open on this phone; null
  /// when it is not open.
  final List<Json>? Function(SessionKey key)? openPending;

  /// A screen holds the chat's engine (attached): never detach it.
  final bool Function(SessionKey key)? isOpen;
  final HaveOf? haveOf;
  final SyncClock clock;
  final Duration timeout;

  final Map<SessionKey, Future<PendingRequest?>> _inflight = {};
  final Map<SessionKey, (String, PendingRequest?)> _kept = {};

  /// What [s] waits for; null when it waits for nothing that can be read
  /// (not blocked, a terminal, offline, no answer in time).
  Future<PendingRequest?> peek(LiveSession s) async {
    if (s.pending != null) return s.pending;
    if (!s.chat || s.status != SessionStatus.needsYou) {
      _kept.remove(s.key);
      return null;
    }
    final open = openPending?.call(s.key);
    if (open != null) return PendingRequest.firstOf(open);
    final sig = '${s.rawStatus}@${s.since?.millisecondsSinceEpoch}';
    final kept = _kept[s.key];
    if (kept != null && kept.$1 == sig) return kept.$2;
    final running = _inflight[s.key];
    if (running != null) return running;
    // (A block body: whenComplete waits for a returned future, and the
    // removed entry is this very future.)
    final f = _attachPeek(s.key).whenComplete(() {
      _inflight.remove(s.key);
    });
    _inflight[s.key] = f;
    final r = await f;
    if (r != null) _kept[s.key] = (sig, r);
    return r;
  }

  /// Forgets what was kept for [key] (it left Needs you).
  void forget(SessionKey key) => _kept.remove(key);

  Future<PendingRequest?> _attachPeek(SessionKey key) async {
    final link = linkOf(key.computer);
    if (!link.status.online) return null;
    List<List<Object>> have = const [];
    try {
      have = await (haveOf?.call(key) ?? Future.value(const <List<Object>>[]));
    } catch (_) {}
    final c = Completer<PendingRequest?>();
    final off = link.on('ui', (Json ev) {
      if (ev['id'] != key.id || c.isCompleted) return;
      c.complete(PendingRequest.firstOf(ev['pending']));
    });
    final offClose = link.on('close', (_) {
      if (!c.isCompleted) c.complete(null);
    });
    final timer = clock.timer(timeout, () {
      if (!c.isCompleted) c.complete(null);
    });
    if (!link.send({'op': 'ui_attach', 'id': key.id, 'v': 2, 'have': have})) {
      timer.cancel();
      off();
      offClose();
      return null;
    }
    final r = await c.future;
    timer.cancel();
    off();
    offClose();
    if (!(isOpen?.call(key) ?? false)) link.send({'op': 'ui_detach', 'id': key.id});
    return r;
  }
}
