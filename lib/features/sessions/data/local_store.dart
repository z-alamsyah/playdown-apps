// What the phone keeps about sessions on its own (PrefsStore, sqflite):
//
//  - the last `workspaces` of every computer and its home folder, so P2 / P3b
//    can show an offline computer's folders (SESS-1);
//  - the last `sessions` of every computer (name, kind, window), so they can
//    be opened while it is offline;
//  - recent folders (typed or opened from here, ≤ 8 per computer) and seen
//    folders (seen open, ≤ 12 per computer): port of PD/src/tablet/project.ts
//    (`pd-recent:<computer>`, `pd-seen:<computer>`);
//  - tablet tabs closed with "Keep running" (hidden) and the tab order per
//    folder (SESS-8);
//  - muted sessions (SESS-7 / NOTIF-1: chat by `meta.sid`, terminal by id);
//  - the P1 / P2 filter (SESS-4).
//
// Every value is a JSON object keyed by computer id, so a forgotten computer
// is dropped with [SessionsLocal.forgetComputer].
//
// Owner: W2-A (sessions data).

import 'package:flutter/foundation.dart';

import '../../prefs/prefs_store.dart';
import 'format.dart';
import 'models.dart';

/// The preference keys of the sessions feature.
abstract final class SessionPrefs {
  /// `{cid: [{ws, root, name, open, sessions, blocked, branch?}]}`
  static final workspaces = PrefKeys.json('sessions.workspaces');

  /// `{cid: [{id, label, title?, custom?, kind?, agent?, ws}]}`
  static final sessions = PrefKeys.json('sessions.rows');

  /// `{cid: "/Users/me"}` (S-C7 `hello.home`).
  static final home = PrefKeys.json('sessions.home');

  /// `{cid: ["/abs/root", …]}`, newest first, ≤ 8.
  static final recent = PrefKeys.json('sessions.recent');

  /// `{cid: [{root, name}, …]}`, newest first, ≤ 12.
  static final seen = PrefKeys.json('sessions.seen');

  /// `{cid: [sessionId, …]}`: tabs closed with "Keep running".
  static final hiddenTabs = PrefKeys.json('sessions.hiddenTabs');

  /// `{cid: {root: [tabId, …]}}`: the tablet tab order per folder.
  static final tabOrder = PrefKeys.json('sessions.tabOrder');

  /// `{cid: [muteId, …]}`; see [muteIdOf].
  static final mutes = PrefKeys.json('sessions.mutes');

  /// The P1 / P2 filter ([SessionFilter.toJson]).
  static final filter = PrefKeys.json('sessions.filter');
}

const maxRecentFolders = 8;
const maxSeenFolders = 12;

/// A folder seen open on a computer.
@immutable
class SeenFolder {
  const SeenFolder(this.root, this.name);

  final String root;
  final String name;

  @override
  bool operator ==(Object other) => other is SeenFolder && other.root == root && other.name == name;

  @override
  int get hashCode => Object.hash(root, name);
}

/// The id a mute is kept under: a chat by its Claude session id (`meta.sid`,
/// so the mute survives the row being reopened), else by the row id.
String muteIdOf(String rowId, {String? sid}) => (sid != null && sid.isNotEmpty) ? 's:$sid' : 'r:$rowId';

/// Typed access to the sessions preferences.
class SessionsLocal {
  SessionsLocal(this.prefs);

  final PrefsStore prefs;

  Map<String, Object?> _map(PrefKey<Map<String, Object?>> k) => prefs.get(k);

  Future<void> _put(PrefKey<Map<String, Object?>> k, String cid, Object? v) {
    final m = Map<String, Object?>.of(_map(k));
    if (v == null) {
      m.remove(cid);
    } else {
      m[cid] = v;
    }
    return prefs.set(k, m);
  }

  static List<String> _strings(Object? v) => v is List ? [for (final x in v) if (x is String) x] : const [];

  // ---------------------------------------------------------- workspaces

  /// The last folders computer [cid] listed (as JSON rows).
  List<Map<String, Object?>> cachedWorkspaces(String cid) {
    final v = _map(SessionPrefs.workspaces)[cid];
    return v is List ? [for (final x in v) if (x is Map) Map<String, Object?>.from(x)] : const [];
  }

  /// Keeps [rows] as computer [cid]'s folders; no write when unchanged.
  Future<void> cacheWorkspaces(String cid, List<Map<String, Object?>> rows) {
    if (listEquals(_sig(cachedWorkspaces(cid)), _sig(rows))) return Future.value();
    return _put(SessionPrefs.workspaces, cid, rows);
  }

  static List<String> _sig(List<Map<String, Object?>> rows) => [for (final r in rows) '$r'];

  /// The last sessions computer [cid] listed (as JSON rows, without what they
  /// were doing).
  List<Map<String, Object?>> cachedSessions(String cid) {
    final v = _map(SessionPrefs.sessions)[cid];
    return v is List ? [for (final x in v) if (x is Map) Map<String, Object?>.from(x)] : const [];
  }

  /// Keeps [rows] as computer [cid]'s sessions; no write when only their
  /// status changed.
  Future<void> cacheSessions(String cid, List<Object?> rows) {
    final keep = [
      for (final r in rows)
        if (r is Map && r['id'] is String && (r['id'] as String).isNotEmpty)
          <String, Object?>{
            for (final k in const ['id', 'label', 'title', 'custom', 'kind', 'agent', 'ws'])
              if (r[k] != null) k: r[k],
          },
    ];
    if (listEquals(_sig(cachedSessions(cid)), _sig(keep))) return Future.value();
    return _put(SessionPrefs.sessions, cid, keep.isEmpty ? null : keep);
  }

  String? home(String cid) {
    final v = _map(SessionPrefs.home)[cid];
    return v is String && v.isNotEmpty ? v : null;
  }

  Future<void> setHome(String cid, String home) =>
      this.home(cid) == home ? Future.value() : _put(SessionPrefs.home, cid, home);

  // --------------------------------------------------------- recent / seen

  /// Folders used from this phone on [cid], newest first (≤ 8).
  List<String> recentFolders(String cid) => _strings(_map(SessionPrefs.recent)[cid]).take(maxRecentFolders).toList();

  /// Puts [root] first in the recent list (typed path, "Another folder…").
  Future<void> rememberFolder(String cid, String root) {
    final list = [root, ...recentFolders(cid).where((r) => !sameRoot(r, root))].take(maxRecentFolders).toList();
    return _put(SessionPrefs.recent, cid, list);
  }

  /// Folders seen open on [cid], newest first (≤ 12).
  List<SeenFolder> seenFolders(String cid) {
    final v = _map(SessionPrefs.seen)[cid];
    if (v is! List) return const [];
    return [
      for (final x in v)
        if (x is Map && x['root'] is String && (x['root'] as String).isNotEmpty)
          SeenFolder(x['root'] as String, x['name'] is String ? x['name'] as String : folderNameOf(x['root'] as String)),
    ].take(maxSeenFolders).toList();
  }

  /// The folders open now go first (port of `rememberSeen`); no write when
  /// the list stays the same.
  Future<void> rememberSeen(String cid, List<SeenFolder> open) {
    final fresh = [
      for (final w in open)
        if (w.root.isNotEmpty) SeenFolder(w.root, w.name.isNotEmpty ? w.name : folderNameOf(w.root)),
    ];
    if (fresh.isEmpty) return Future.value();
    final roots = {for (final w in fresh) w.root};
    final old = seenFolders(cid);
    final list = [...fresh, ...old.where((x) => !roots.contains(x.root))].take(maxSeenFolders).toList();
    if (listEquals(list, old)) return Future.value();
    return _put(SessionPrefs.seen, cid, [
      for (final s in list) {'root': s.root, 'name': s.name},
    ]);
  }

  /// Drops [root] from the seen and recent lists (port of `forgetSeen`).
  Future<void> forgetFolder(String cid, String root) async {
    await _put(SessionPrefs.seen, cid, [
      for (final s in seenFolders(cid))
        if (!sameRoot(s.root, root)) {'root': s.root, 'name': s.name},
    ]);
    await _put(SessionPrefs.recent, cid, [
      for (final r in recentFolders(cid))
        if (!sameRoot(r, root)) r,
    ]);
  }

  // ------------------------------------------------------------ tabs

  /// Sessions whose tablet tab was closed with "Keep running".
  Set<SessionKey> hiddenTabs() => {
    for (final e in _map(SessionPrefs.hiddenTabs).entries)
      for (final id in _strings(e.value)) SessionKey(e.key, id),
  };

  bool isHidden(SessionKey k) => _strings(_map(SessionPrefs.hiddenTabs)[k.computer]).contains(k.id);

  Future<void> setHidden(SessionKey k, bool hidden) {
    final ids = _strings(_map(SessionPrefs.hiddenTabs)[k.computer]);
    if (ids.contains(k.id) == hidden) return Future.value();
    final next = hidden ? [...ids, k.id] : [for (final i in ids) if (i != k.id) i];
    return _put(SessionPrefs.hiddenTabs, k.computer, next.isEmpty ? null : next);
  }

  /// Forgets hidden tabs of [cid] whose session is gone ([live] = the ids
  /// listed now). Call only with a list from a connected computer.
  Future<void> pruneHidden(String cid, Set<String> live) {
    final ids = _strings(_map(SessionPrefs.hiddenTabs)[cid]);
    final keep = [for (final i in ids) if (live.contains(i)) i];
    if (keep.length == ids.length) return Future.value();
    return _put(SessionPrefs.hiddenTabs, cid, keep.isEmpty ? null : keep);
  }

  /// The tab order kept for folder [f] (tab ids as the tab list makes them).
  List<String> tabOrder(FolderKey f) {
    final per = _map(SessionPrefs.tabOrder)[f.computer];
    return per is Map ? _strings(per[f.root]) : const [];
  }

  Future<void> setTabOrder(FolderKey f, List<String> ids) {
    final per = _map(SessionPrefs.tabOrder)[f.computer];
    final m = per is Map ? Map<String, Object?>.from(per) : <String, Object?>{};
    if (ids.isEmpty) {
      m.remove(f.root);
    } else {
      m[f.root] = List<String>.of(ids);
    }
    return _put(SessionPrefs.tabOrder, f.computer, m.isEmpty ? null : m);
  }

  // ----------------------------------------------------------- mutes

  /// Mute ids of computer [cid] ([muteIdOf]).
  Set<String> mutes(String cid) => _strings(_map(SessionPrefs.mutes)[cid]).toSet();

  bool isMuted(String cid, String muteId) => mutes(cid).contains(muteId);

  Future<void> setMuted(String cid, String muteId, bool muted) {
    final m = mutes(cid);
    if (m.contains(muteId) == muted) return Future.value();
    muted ? m.add(muteId) : m.remove(muteId);
    return _put(SessionPrefs.mutes, cid, m.isEmpty ? null : (m.toList()..sort()));
  }

  // ------------------------------------------------------------- all

  /// Drops everything kept for a forgotten computer.
  Future<void> forgetComputer(String cid) async {
    for (final k in [
      SessionPrefs.workspaces,
      SessionPrefs.sessions,
      SessionPrefs.home,
      SessionPrefs.recent,
      SessionPrefs.seen,
      SessionPrefs.hiddenTabs,
      SessionPrefs.tabOrder,
      SessionPrefs.mutes,
    ]) {
      if (_map(k).containsKey(cid)) await _put(k, cid, null);
    }
  }
}

/// [items] in the kept [order]: listed ids first in that order, then the
/// rest in their own order (new tabs go last).
List<T> applyTabOrder<T>(List<T> items, String Function(T) idOf, List<String> order) {
  if (order.isEmpty) return items;
  final pos = {for (var i = 0; i < order.length; i++) order[i]: i};
  final known = [for (final x in items) if (pos.containsKey(idOf(x))) x]..sort((a, b) => pos[idOf(a)]!.compareTo(pos[idOf(b)]!));
  return [...known, for (final x in items) if (!pos.containsKey(idOf(x))) x];
}
