// NOTIF-1: deciding when a session deserves an alert. A Dart port of
// TR/alerts.rs (`Tracker`), one per computer. Pure: it only looks at the
// `sessions` / `workspaces` events the computer sends, so it is tested
// without sockets.
//
//  - The first `sessions` list is a baseline and never alerts (a session
//    that was already waiting before the phone looked is old news). Also
//    after [AlertTracker.reset] (Playdown quit).
//  - After a lost connection ([AlertTracker.dropped]) the first list is
//    compared with the last one before it, so what began to wait or finished
//    meanwhile still alerts (`catchUp`).
//  - Off screen the companion leaves out lists that change no alert (proto
//    12); `was` in a list says what a session did just before.
//  - After that: any → `blocked` is "needs you"; only `working` → `done` is
//    "finished". A session that still waits, but for another request (`pv.r`:
//    the first of several was answered), is "needs you" again.
//  - The same session does not alert twice within [AlertTracker.cooldown]
//    (30 s), unless it is for another request.
//  - Muted projects (computer + root) and muted sessions are skipped; the
//    Needs you / Finished toggles apply.
//
// Flutter additions (FEATURE_MAP NOTIF-1):
//  - a "needs you" alert is withdrawn when its session leaves `blocked` (or
//    is gone), also across a reconnect: the first list after it withdraws
//    what was answered meanwhile;
//  - the display name is the lists' (custom || title || label).
//
// Owner: W6-A (alerts + banners).

import 'alert_models.dart';

class AlertTracker {
  AlertTracker({required this.computer, this.cooldown = const Duration(seconds: 30)});

  /// TR/alerts.rs `COOLDOWN`.
  static const defaultCooldown = Duration(seconds: 30);

  final String computer;
  final Duration cooldown;

  // Status of every listed row in the last list.
  Map<String, String> _seen = {};
  // The request each waiting row waits for ('' = not said).
  Map<String, String> _reqs = {};
  // The request each row last alerted for.
  final Map<String, String> _alertReq = {};
  // When each row last alerted.
  final Map<String, DateTime> _lastAlert = {};
  // Row ids with a "needs you" alert out (to withdraw).
  final Set<String> _alerted = {};
  bool _baseline = false;
  // The connection was lost: [_seen] is from before.
  bool _gap = false;
  // ws → (root, name)
  Map<String, (String, String)> _roots = {};

  /// A list was read on this connection (the next one can alert).
  bool get baselined => _baseline;

  /// Row ids with a "needs you" alert out.
  Set<String> get alerted => Set.unmodifiable(_alerted);

  /// The status of [id] in the last list (null when not listed).
  String? statusOf(String id) => _seen[id];

  /// The folder (root, name) of window [ws]; null when not listed.
  (String, String)? folderOf(String ws) => _roots[ws];

  /// The connection was lost: the next list says what happened meanwhile.
  void dropped() {
    if (_baseline) _gap = true;
    _baseline = false;
  }

  /// Playdown quit: the next list is a baseline.
  /// Alerts already out are kept, so that list can withdraw them.
  void reset() {
    _seen = {};
    _reqs = {};
    _alertReq.clear();
    _lastAlert.clear();
    _baseline = false;
    _gap = false;
  }

  /// Forget everything, alerts out included (the computer was forgotten).
  void clear() {
    reset();
    _alerted.clear();
    _roots = {};
  }

  /// A "needs you" alert for [id] was taken back elsewhere (closed by hand);
  /// it is no longer withdrawn by the tracker.
  void dropAlerted(String id) => _alerted.remove(id);

  /// `{ev:"workspaces", workspaces:[{ws, root, name, …}]}` → remember the
  /// folder of every window.
  void workspaces(Map<String, Object?> ev) {
    final list = ev['workspaces'];
    if (list is! List) return;
    _roots = {
      for (final w in list)
        if (w is Map) _s(w, 'ws'): (_s(w, 'root'), _s(w, 'name')),
    };
  }

  /// `{ev:"sessions", sessions:[{id, label, title?, custom?, status, kind?,
  /// ws?, pv?}]}` at [now]. [catchUp]: the first list after a lost connection
  /// alerts for what happened meanwhile (else it is a baseline).
  AlertBatch sessions(Map<String, Object?> ev, DateTime now, AlertPrefs p, {bool catchUp = true}) {
    final list = ev['sessions'];
    if (list is! List) return AlertBatch.empty;
    final gap = _gap && catchUp;
    final was = ev['was'];
    final out = <Alert>[];
    final next = <String, String>{};
    final reqs = <String, String>{};
    final rows = <String, Map<String, Object?>>{};
    for (final x in list) {
      if (x is! Map) continue;
      final row = Map<String, Object?>.from(x);
      final id = _s(row, 'id');
      if (id.isEmpty || next.containsKey(id)) continue;
      final st = _s(row, 'status');
      final before = was is Map && was[id] is String ? was[id] as String : _seen[id];
      next[id] = st;
      rows[id] = row;
      final pv = row['pv'];
      final req = st == 'blocked' && pv is Map ? _s(pv, 'r') : '';
      if (st == 'blocked') reqs[id] = req;
      final reqBefore = _reqs[id] ?? '';
      final another = before == 'blocked' && req.isNotEmpty && reqBefore.isNotEmpty && req != reqBefore;
      if (!_baseline && !gap) continue;
      final AlertKind kind;
      if (st == 'blocked' && (before != 'blocked' || another)) {
        kind = AlertKind.needsYou;
      } else if (st == 'done' && (before == 'working' || gap && before != null && before != 'done')) {
        // Across a gap: the work itself may have gone by unseen.
        kind = AlertKind.finished;
      } else {
        continue;
      }
      if (!p.wants(kind)) continue;
      final w = _s(row, 'ws');
      final ws = w.isEmpty ? 'main' : w;
      final (root, project) = _roots[ws] ?? ('', '');
      if (root.isNotEmpty && p.projectMuted(root)) continue;
      if (p.sessionMuted(id)) continue;
      final last = _lastAlert[id];
      final lastReq = _alertReq[id] ?? '';
      final newReq = req.isNotEmpty && lastReq.isNotEmpty && req != lastReq;
      if (!gap && !newReq && last != null && now.difference(last) < cooldown) continue;
      _lastAlert[id] = now;
      if (kind == AlertKind.needsYou) _alertReq[id] = req;
      out.add(
        Alert(
          kind: kind,
          computer: computer,
          session: id,
          name: _nameOf(row, id),
          chat: row['kind'] == 'claude-ui',
          ws: ws,
          project: project,
          root: root,
          row: row,
          again: another,
        ),
      );
    }
    // Withdraw: alerts out whose session no longer waits.
    final withdrawn = <String>[
      for (final id in _alerted)
        if (next[id] != 'blocked') id,
    ];
    _alerted.removeAll(withdrawn);
    for (final a in out) {
      if (a.kind == AlertKind.needsYou) _alerted.add(a.session);
    }
    _seen = next;
    _reqs = reqs;
    _baseline = true;
    _gap = false;
    _lastAlert.removeWhere((k, _) => !_seen.containsKey(k));
    _alertReq.removeWhere((k, _) => !_seen.containsKey(k));
    return AlertBatch(alerts: List.unmodifiable(out), withdrawn: List.unmodifiable(withdrawn));
  }

  static String _s(Map<dynamic, dynamic> v, String k) {
    final x = v[k];
    return x is String ? x : '';
  }

  static String _nameOf(Map<String, Object?> row, String id) {
    for (final k in const ['custom', 'title', 'label']) {
      final v = row[k];
      if (v is String && v.isNotEmpty) return v;
    }
    return id;
  }
}
