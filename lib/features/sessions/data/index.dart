// SESS-1: one live index of every session and folder across every paired
// computer (the Tauri app shows one computer at a time; there is no
// cross-computer index to port).
//
//  - Rows: `sessions [{id, label, title?, custom?, status, kind?, ws, pv?,
//    wf?, since?, agent?}]`, replayed after `hello` and resent on every
//    change. Display name = custom || title || label. blocked → Needs you,
//    working → Working, idle / done → Idle.
//  - Folders: `workspaces [{ws, root, name, open, sessions, blocked,
//    branch?}]`, keyed by computer + root. The last list of every computer
//    is kept on the phone, so an offline computer (or one with Playdown
//    closed) still shows its folders, marked cached.
//  - Offline: the last sessions this device saw, marked cached (idle, waiting
//    for nothing), also until the first list after a connect. Playdown closed
//    (S-C4 `hello.playdown` / `{ev:"playdown", up}`): no sessions.
//  - `~/…` paths from `hello.home` (S-C7, kept per computer), else the
//    `/Users/<x>`, `/home/<x>` rewrite.
//  - `since`: S-D1's value, else the moment this phone saw the status change
//    (unknown for rows seen in the first list after a connect).
//
// Owner: W2-A (sessions data).

import 'dart:async';

import '../../../data/link/link.dart';
import '../../../data/sync/clock.dart';
import '../../../data/sync/models.dart' show Json;
import 'format.dart';
import 'link_port.dart';
import 'local_store.dart';
import 'models.dart';

/// A saved computer as the index needs it.
class IndexComputer {
  const IndexComputer({required this.id, required this.name, this.viewOnly = false});

  final String id;

  /// Display name (alias or the computer's own name).
  final String name;

  /// The stored access is view-only (until the link's hello says).
  final bool viewOnly;
}

class SessionsIndex {
  SessionsIndex({required this.linkOf, required this.local, this.clock = const SyncClock()});

  final SessionLink Function(String computer) linkOf;
  final SessionsLocal local;
  final SyncClock clock;

  final _ctl = StreamController<SessionsSnapshot>.broadcast(sync: true);
  final Map<String, _Watch> _watch = {};
  List<IndexComputer> _computers = const [];
  SessionsSnapshot _current = SessionsSnapshot.empty;
  bool _disposed = false;

  SessionsSnapshot get current => _current;

  /// A new snapshot after every change (not replayed on listen: read
  /// [current] first).
  Stream<SessionsSnapshot> get snapshots => _ctl.stream;

  /// The saved computers, in their order. Links are watched for these only.
  void setComputers(List<IndexComputer> list) {
    if (_disposed) return;
    _computers = List.unmodifiable(list);
    final ids = {for (final c in list) c.id};
    for (final id in _watch.keys.where((k) => !ids.contains(k)).toList()) {
      _watch.remove(id)!.cancel();
    }
    for (final c in list) {
      final link = linkOf(c.id);
      final w = _watch[c.id];
      if (w != null && w.link == link) continue;
      w?.cancel();
      _watch[c.id] = _Watch(c.id, link, this);
    }
    _rebuild();
  }

  void dispose() {
    _disposed = true;
    for (final w in _watch.values) {
      w.cancel();
    }
    _watch.clear();
    unawaited(_ctl.close());
  }

  void _rebuild() {
    if (_disposed) return;
    _current = SessionsSnapshot(computers: [for (final c in _computers) _build(c)]);
    _ctl.add(_current);
  }

  ComputerSessions _build(IndexComputer c) {
    final w = _watch[c.id];
    if (w == null) return ComputerSessions(id: c.id, name: c.name, viewOnly: c.viewOnly);
    final st = w.link.status;
    final up = st.state == LinkState.up;
    final home = w.home ?? local.home(c.id);
    final live = up && w.playdown != false;

    // Folders: what this connection listed, else the phone's copy.
    final List<Map<String, Object?>> rows;
    final bool cached;
    if (live && w.wsRows != null) {
      rows = w.wsRows!;
      cached = false;
    } else if (live && st.workspaces.isNotEmpty) {
      rows = [for (final x in st.workspaces) _wsJson(x)];
      cached = false;
    } else {
      rows = local.cachedWorkspaces(c.id);
      cached = true;
    }
    final folders = <LiveFolder>[];
    final byWs = <String, LiveFolder>{};
    final seenRoots = <String>{};
    for (final r in rows) {
      final root = r['root'] is String ? r['root'] as String : '';
      if (root.isEmpty || !seenRoots.add(root)) continue;
      final ws = r['ws'] is String && (r['ws'] as String).isNotEmpty ? r['ws'] as String : null;
      final name = r['name'] is String && (r['name'] as String).isNotEmpty ? r['name'] as String : folderNameOf(root);
      final f = LiveFolder(
        key: FolderKey(c.id, root),
        ws: cached ? null : ws,
        name: name,
        path: homeRewrite(root, home: home),
        computerName: c.name,
        open: !cached && r['open'] != false,
        sessions: cached ? 0 : _int(r['sessions']),
        blocked: cached ? 0 : _int(r['blocked']),
        branch: r['branch'] is String && (r['branch'] as String).isNotEmpty ? r['branch'] as String : null,
        cached: cached,
      );
      folders.add(f);
      if (ws != null) byWs[ws] = f;
    }

    final sessions = <LiveSession>[];
    final away = !up && st.state != LinkState.refused;
    if (away || (live && st.sessions.isEmpty && !w._afterSessions)) {
      for (final r in local.cachedSessions(c.id)) {
        final ws = r['ws'] is String ? r['ws'] as String : '';
        final f = byWs[ws];
        sessions.add(
          LiveSession(
            key: SessionKey(c.id, r['id'] as String),
            label: r['label'] is String ? r['label'] as String : '',
            title: r['title'] is String ? r['title'] as String : null,
            custom: r['custom'] is String ? r['custom'] as String : null,
            rawStatus: 'idle',
            chat: r['kind'] == 'claude-ui',
            agent: r['agent'] == true,
            ws: ws,
            computerName: c.name,
            root: f?.root,
            folderName: f?.name ?? '',
            folderPath: f?.path,
            raw: r,
            cached: true,
          ),
        );
      }
    } else if (live) {
      final now = clock.now();
      final rowsNow = st.sessions;
      final seenIds = <String>{};
      for (final r in rowsNow) {
        final id = r['id'] is String ? r['id'] as String : '';
        if (id.isEmpty || !seenIds.add(id)) continue;
        final raw = r['status'] is String ? r['status'] as String : 'idle';
        final ws = r['ws'] is String ? r['ws'] as String : '';
        final f = byWs[ws];
        sessions.add(
          LiveSession(
            key: SessionKey(c.id, id),
            label: r['label'] is String ? r['label'] as String : '',
            title: r['title'] is String ? r['title'] as String : null,
            custom: r['custom'] is String ? r['custom'] as String : null,
            rawStatus: raw,
            chat: r['kind'] == 'claude-ui',
            agent: r['agent'] == true,
            ws: ws,
            computerName: c.name,
            root: f?.root,
            folderName: f?.name ?? '',
            folderPath: f?.path,
            since: _since(r['since']) ?? w.sinceOf(id, raw, now),
            pending: PendingRequest.fromJson(r['pv']),
            workflow: WorkflowProgress.fromJson(r['wf'], asOf: w.wfAsOf(id, r['wf'], now)),
            raw: r,
          ),
        );
      }
      w.forgetGone(seenIds);
    }

    return ComputerSessions(
      id: c.id,
      name: c.name,
      state: st.state,
      failed: !up && st.error.isNotEmpty,
      viewOnly: up ? st.viewOnly : c.viewOnly,
      playdown: w.playdown,
      home: home,
      kind: up ? st.kind : null,
      sessions: List.unmodifiable(sessions),
      folders: List.unmodifiable(folders),
      foldersCached: cached,
    );
  }

  static Map<String, Object?> _wsJson(Workspace w) => {
    'ws': w.ws,
    'root': w.root,
    'name': w.name,
    'open': w.open,
    'sessions': w.sessions,
    'blocked': w.blocked,
    if (w.branch != null) 'branch': w.branch,
  };

  static int _int(Object? v) => v is num ? v.toInt() : 0;

  static DateTime? _since(Object? v) => v is num && v > 0 ? DateTime.fromMillisecondsSinceEpoch(v.toInt()) : null;

  void _onWorkspaces(_Watch w, List<Map<String, Object?>> rows) {
    // The phone's copy: what P2 / P3b show while the computer is away.
    final keep = [
      for (final r in rows)
        if (r['root'] is String && (r['root'] as String).isNotEmpty)
          {
            'root': r['root'],
            'name': r['name'] is String ? r['name'] : '',
            'branch': ?(r['branch'] is String ? r['branch'] : null),
            // Which kept sessions are in it.
            'ws': ?(r['ws'] is String ? r['ws'] : null),
          },
    ];
    unawaited(local.cacheWorkspaces(w.id, keep).catchError((Object _) {}));
    unawaited(
      local
          .rememberSeen(w.id, [
            for (final r in keep) SeenFolder(r['root'] as String, r['name'] as String),
          ])
          .catchError((Object _) {}),
    );
  }
}

/// The subscriptions and per-connection state of one computer.
class _Watch {
  _Watch(this.id, this.link, this.index) {
    _subs.add(
      link.statusChanges.listen((s) {
        if (s.state != LinkState.up && _wasUp) _down();
        _wasUp = s.state == LinkState.up;
        index._rebuild();
      }),
    );
    _offs.add(link.on('hello', _onHello));
    _offs.add(
      link.on('playdown', (ev) {
        if (ev['up'] is bool) {
          playdown = ev['up'] as bool;
          if (playdown == false) _down();
          index._rebuild();
        }
      }),
    );
    _offs.add(
      link.on('workspaces', (ev) {
        final l = ev['workspaces'];
        if (l is! List) return;
        wsRows = List.unmodifiable([for (final x in l) if (x is Map) Map<String, Object?>.from(x)]);
        if (playdown != false) index._onWorkspaces(this, wsRows!);
        index._rebuild();
      }),
    );
    _offs.add(
      link.on('sessions', (ev) {
        _afterSessions = true;
        final l = ev['sessions'];
        if (l is! List || playdown == false) return;
        unawaited(index.local.cacheSessions(id, l).catchError((Object _) {}));
        // Tabs closed with "Keep running" are forgotten once their session is.
        final ids = {for (final r in l) if (r is Map && r['id'] is String) r['id'] as String};
        unawaited(index.local.pruneHidden(id, ids).catchError((Object _) {}));
      }),
    );
    final st = link.status;
    _wasUp = st.state == LinkState.up;
    // Watched late: this connection's hello already went by.
    final hello = st.hello;
    if (_wasUp && hello != null) _readHello(hello);
    if (_wasUp && st.sessions.isNotEmpty) {
      // Watched late (the link was already up): what it lists now is the
      // baseline, and the next change is seen as a change.
      for (final r in st.sessions) {
        if (r['id'] is String) _status[r['id'] as String] = ('${r['status'] ?? 'idle'}', null);
      }
      _baseline = false;
    }
  }

  final String id;
  final SessionLink link;
  final SessionsIndex index;
  final List<StreamSubscription<Object?>> _subs = [];
  final List<void Function()> _offs = [];
  bool _wasUp = false;

  /// S-C4: null until the companion says.
  bool? playdown;

  /// S-C7, from this run's hello.
  String? home;

  /// The `workspaces` of this connection (null until one arrives).
  List<Map<String, Object?>>? wsRows;

  // Status seen per session id, and when it changed.
  final Map<String, (String, DateTime?)> _status = {};

  // The `wf` of each session as last received, and when it arrived (its
  // `el` is as of then; the list is not resent as time passes).
  final Map<String, (String, DateTime)> _wf = {};

  /// When the current `wf` value of [sid] arrived; null without one.
  DateTime? wfAsOf(String sid, Object? wf, DateTime now) {
    if (wf is! Map) {
      _wf.remove(sid);
      return null;
    }
    final sig = '${wf['nm']}|${wf['cur']}|${wf['of']}|${wf['el']}';
    final old = _wf[sid];
    if (old != null && old.$1 == sig) return old.$2;
    _wf[sid] = (sig, now);
    return now;
  }
  bool _baseline = true; // the next list is the first after a connect
  bool _afterSessions = false;

  void _onHello(Json ev) {
    _readHello(ev);
    index._rebuild();
  }

  void _readHello(Json ev) {
    playdown = ev['playdown'] is bool ? ev['playdown'] as bool : null;
    final h = ev['home'];
    if (h is String && h.isNotEmpty) {
      home = h;
      unawaited(index.local.setHome(id, h).catchError((Object _) {}));
    }
  }

  void _down() {
    wsRows = null;
    _status.clear();
    _wf.clear();
    _baseline = true;
    _afterSessions = false;
  }

  /// When [sid] entered [raw]: kept while unchanged, now on a change (or a
  /// new row), unknown for rows of the first list after a connect.
  DateTime? sinceOf(String sid, String raw, DateTime now) {
    final old = _status[sid];
    if (old != null && old.$1 == raw) return old.$2;
    final at = _baseline ? null : now;
    _status[sid] = (raw, at);
    return at;
  }

  /// Drops ids no longer listed, and ends the baseline once this
  /// connection's first `sessions` list was read.
  void forgetGone(Set<String> ids) {
    _status.removeWhere((k, _) => !ids.contains(k));
    _wf.removeWhere((k, _) => !ids.contains(k));
    if (_afterSessions) _baseline = false;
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
