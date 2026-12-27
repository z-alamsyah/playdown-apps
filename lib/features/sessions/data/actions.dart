// What the session screens can ask a computer to do (SESS-3, SESS-5,
// SESS-7). None of these ops is answered: success shows in the next
// `sessions` list.
//
//   new chat        {op:"ui_open", ws?, title?}            (D-4: "Agent")
//   new terminal    {op:"open", ws, agent:false}
//   resume          rid set → that row; else {op:"ui_open", ws, resume:id}
//   rename          {op:"rename", id, name}   (≤ 80 chars; "" = automatic name)
//   close           {op:"close", id}          (kills the PTY or the chat)
//   stop            chat {op:"ui_interrupt", id}; terminal: Ctrl-C as input
//                   (S-D5 `interrupt` is optional and dropped by companions
//                   that do not know it)
//   allow / deny    {op:"ui_allow", id, req, always?, mode?, answers?},
//                   {op:"ui_deny", id, req, message?}
//
// A new chat / terminal has no id in any answer: [SessionActions.expectNew]
// waits up to 8 s for an id that was not listed in that folder before
// (Tauri `Dock.svelte` `expectNew`). Without one the start failed: null, or
// a [SessionActionError] when the reason is known (connection lost, or the
// computer sent an `error` meanwhile). Callers must show either.
//
// View-only devices: every write is refused here ([SessionActionError.readonly])
// rather than sent and dropped by the companion.
//
// Owner: W2-A (sessions data).

import 'dart:async';
import 'dart:convert';

import '../../../data/link/link.dart' show LinkError;
import '../../../data/sync/chat_sync.dart' show newCid;
import '../../../data/sync/models.dart' show Json;
import 'format.dart';
import 'history.dart';
import 'link_port.dart';
import 'local_store.dart';
import 'models.dart';

class SessionActionError implements Exception {
  const SessionActionError(this.code, this.text);

  static const readonly = SessionActionError('readonly', 'This device is view-only.');
  static const offline = SessionActionError('offline', 'Not connected to the computer.');
  static const unknown = SessionActionError('unknown', 'That computer is not paired.');

  /// 'readonly' | 'offline' | 'unknown' | 'open' (workspace_open failed) |
  /// 'start' (the computer sent an error instead of a new session).
  final String code;
  final String text;

  @override
  String toString() => text;
}

/// One entry of `list_dir` (S-D6a).
class DirEntry {
  const DirEntry({required this.name, required this.path, required this.dir, this.size, this.modified, this.items});

  static DirEntry? fromJson(Object? j) {
    if (j is! Map || j['name'] is! String || j['path'] is! String) return null;
    final mt = j['mtime'];
    return DirEntry(
      name: j['name'] as String,
      path: j['path'] as String,
      dir: j['is_dir'] == true,
      size: j['size'] is num ? (j['size'] as num).toInt() : null,
      modified: mt is num ? DateTime.fromMillisecondsSinceEpoch(mt > 1e11 ? mt.toInt() : (mt * 1000).toInt()) : null,
      items: j['items'] is num ? (j['items'] as num).toInt() : null,
    );
  }

  final String name;

  /// Absolute path on the computer.
  final String path;
  final bool dir;
  final int? size;
  final DateTime? modified;

  /// Entries inside a folder, when the desktop counts them.
  final int? items;
}

/// Why Playdown did not fork (`ui_ack.why`).
String noForkText(Object? why) => switch (why) {
  'unloaded' => "What came before this message isn't loaded on the computer. Fork from a later message.",
  'empty' => 'Nothing was sent in this session yet, so there is nothing to fork.',
  'gone' => 'This chat or message is no longer open on the computer.',
  _ => "Couldn't fork from this message.",
};

/// The longest deny reason the desktop takes.
const maxDenyMessage = 2000;

class SessionActions {
  SessionActions({
    required this.linkOf,
    required this.snapshot,
    required this.snapshots,
    this.local,
    this.expectWait = const Duration(seconds: 8),
    this.openWait = const Duration(seconds: 15),
  });

  final SessionLink Function(String computer) linkOf;

  /// The index now, and its changes.
  final SessionsSnapshot Function() snapshot;
  final Stream<SessionsSnapshot> snapshots;

  /// Where an opened folder is remembered (recent list); optional.
  final SessionsLocal? local;
  final Duration expectWait;
  final Duration openWait;

  ComputerSessions _computer(String cid) {
    final c = snapshot().computer(cid);
    if (c == null) throw SessionActionError.unknown;
    return c;
  }

  SessionLink _writable(String cid) {
    final c = _computer(cid);
    if (c.viewOnly) throw SessionActionError.readonly;
    return linkOf(cid);
  }

  void _send(SessionLink link, Json op) {
    if (!link.send(op)) throw SessionActionError.offline;
  }

  // -------------------------------------------------------------- start

  /// D-4 "Agent": a new Claude chat in window [ws] (the focused window when
  /// null). The new session's key, or null when none showed within 8 s.
  Future<SessionKey?> newChat(String computer, {String? ws, String? title}) {
    final link = _writable(computer);
    return expectNew(computer, ws, () => _send(link, {'op': 'ui_open', 'ws': ?ws, if (title != null && title.trim().isNotEmpty) 'title': title.trim()}));
  }

  /// A new terminal in window [ws]; [agent] = with the agent started in it.
  Future<SessionKey?> newTerminal(String computer, String ws, {bool agent = false}) {
    final link = _writable(computer);
    return expectNew(computer, ws, () => _send(link, {'op': 'open', 'ws': ws, 'agent': agent}));
  }

  /// Resumes a past session: the open row when it is open already (`rid`),
  /// else `ui_open {ws, resume}` and the new row.
  Future<SessionKey?> resume(String computer, HistoryEntry e, {String? ws}) {
    if (e.rowId != null) return Future.value(SessionKey(computer, e.rowId!));
    final link = _writable(computer);
    return expectNew(computer, ws, () => _send(link, {'op': 'ui_open', 'ws': ?ws, 'resume': e.id}));
  }

  /// A new chat that keeps what chat [row] had before the message of turn
  /// [turnKey] (desktop "Fork session from here"). Only when the chat's
  /// `meta.fork` is true: an older Playdown would open an empty chat. Throws
  /// 'fork' with the reason when Playdown says that it does not.
  Future<SessionKey?> fork(String computer, {String? ws, required String row, required String turnKey}) {
    final link = _writable(computer);
    final cid = newCid();
    return expectNew(
      computer,
      ws,
      () => _send(link, {'op': 'ui_open', 'ws': ?ws, 'cid': cid, 'fork': {'id': row, 'k': turnKey}}),
      cid: cid,
    );
  }

  /// Runs [send], then waits for a session id of [computer] (in window [ws]
  /// when given) that was not listed before. After [expectWait]: throws
  /// [SessionActionError.offline] when the connection is gone, 'start' with
  /// the computer's own words when it sent an `error` meanwhile, else null.
  ///
  /// An `error` does not end the wait: it names no op, so it can belong to
  /// something else while the session still opens. A `ui_ack` with [cid] does:
  /// the computer says there will be none.
  Future<SessionKey?> expectNew(String computer, String? ws, void Function() send, {String? cid}) async {
    bool inWs(LiveSession s) => ws == null || s.ws == ws;
    Set<String> ids(SessionsSnapshot snap) => {
      for (final s in snap.computer(computer)?.sessions ?? const <LiveSession>[])
        if (inWs(s)) s.id,
    };
    final before = ids(snapshot());
    SessionKey? fresh(SessionsSnapshot snap) {
      for (final s in snap.computer(computer)?.sessions ?? const <LiveSession>[]) {
        if (inWs(s) && !before.contains(s.id)) return s.key;
      }
      return null;
    }

    final c = Completer<SessionKey?>();
    final sub = snapshots.listen((snap) {
      final k = fresh(snap);
      if (k != null && !c.isCompleted) c.complete(k);
    });
    final link = linkOf(computer);
    var said = '';
    final offError = link.on('error', (ev) {
      final m = ev['msg'];
      if (m is String && m.trim().isNotEmpty) said = m.trim();
    });
    final offAck = link.on('ui_ack', (ev) {
      if (cid == null || ev['cid'] != cid || ev['ok'] != false || c.isCompleted) return;
      c.completeError(SessionActionError('fork', noForkText(ev['why'])));
    });
    try {
      send();
      final now = fresh(snapshot());
      if (now != null) return now;
      final key = await c.future.timeout(expectWait, onTimeout: () => null);
      if (key != null) return key;
      if (!link.status.online) throw SessionActionError.offline;
      if (said.isNotEmpty) {
        final name = snapshot().computer(computer)?.name ?? 'the computer';
        throw SessionActionError('start', 'No new session showed up on $name. It said: $said');
      }
      return null;
    } finally {
      offError();
      offAck();
      // Not awaited: the answer is known, and a fake clock in tests must not
      // wait on the stream's cancel.
      unawaited(sub.cancel());
    }
  }

  // ------------------------------------------------------------ folders

  /// The window of folder [root] on [computer]: the open one, else
  /// `workspace_open {path}` (a write) and the window once it is listed
  /// (15 s). The folder goes first in the recent list.
  Future<String> ensureWindow(String computer, String root) async {
    String? open(SessionsSnapshot snap) {
      for (final f in snap.computer(computer)?.folders ?? const <LiveFolder>[]) {
        if (!f.cached && f.ws != null && sameRoot(f.root, root)) return f.ws;
      }
      return null;
    }

    final has = open(snapshot());
    if (has != null) return has;
    final link = _writable(computer);
    final String ws;
    try {
      final r = await link.rpc('workspace_open', {'path': root});
      ws = r is Map && r['ws'] is String ? r['ws'] as String : '';
    } on LinkError catch (e) {
      final name = _computer(computer).name;
      throw SessionActionError('open', e.message == 'no such folder' ? 'There is no folder $root on $name.' : e.message);
    }
    unawaited(local?.rememberFolder(computer, root).catchError((Object _) {}));
    final now = open(snapshot());
    if (now != null) return now;
    try {
      final snap = await snapshots.firstWhere((s) => open(s) != null).timeout(openWait);
      return open(snap)!;
    } on TimeoutException {
      if (ws.isNotEmpty) return ws;
      rethrow;
    }
  }

  /// The folders inside [path] on [computer] (rpc `list_dir`, S-D6a: one
  /// level, a read). Null when the computer cannot list (older desktop:
  /// "not available remotely" or an unknown command): fall back to a typed
  /// path. Throws [SessionActionError] ('offline' | 'list' with the
  /// computer's text).
  Future<List<DirEntry>?> listDir(String computer, String path, {bool foldersOnly = true}) async {
    _computer(computer);
    final link = linkOf(computer);
    if (!link.status.online) throw SessionActionError.offline;
    final Object? r;
    try {
      r = await link.rpc('list_dir', {'path': path});
    } on LinkError catch (e) {
      final m = e.message;
      if (m.contains('not available remotely') || m.contains('unknown') || m.contains('not allowed')) return null;
      throw SessionActionError(m.contains('connect') ? 'offline' : 'list', m);
    }
    final rows = r is List ? r : (r is Map && r['entries'] is List ? r['entries'] as List : const []);
    final out = [
      for (final x in rows)
        ?DirEntry.fromJson(x),
    ];
    return [
      for (final e in out)
        if (!foldersOnly || e.dir) e,
    ]..sort((a, b) => a.dir != b.dir ? (a.dir ? -1 : 1) : a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  // ------------------------------------------------------- session ops

  /// Renames [key] ([cleanSessionName]; empty restores the automatic name).
  void rename(SessionKey key, String name) =>
      _send(_writable(key.computer), {'op': 'rename', 'id': key.id, 'name': cleanSessionName(name)});

  /// Ends [key] on the computer (the process is killed).
  void close(SessionKey key) => _send(_writable(key.computer), {'op': 'close', 'id': key.id});

  /// Stop: a chat's turn is interrupted; a terminal gets Ctrl-C.
  void interrupt(SessionKey key) {
    final link = _writable(key.computer);
    final s = snapshot().session(key);
    if (s != null && !s.chat) {
      _send(link, {'op': 'input', 'id': key.id, 'data': base64.encode(const [3])});
    } else {
      _send(link, {'op': 'ui_interrupt', 'id': key.id});
    }
  }

  /// Answers yes to request [req] of chat [key]. [always] = "Yes, always";
  /// [mode] for a plan ("acceptEdits" | "default"); [answers] for questions
  /// (question → "label1, label2").
  void allow(SessionKey key, String req, {bool always = false, String? mode, Map<String, String>? answers}) => _send(
    _writable(key.computer),
    {
      'op': 'ui_allow',
      'id': key.id,
      'req': req,
      if (always) 'always': true,
      'mode': ?mode,
      'answers': ?answers,
    },
  );

  /// Answers no (with an optional reason, ≤ 2000 characters).
  void deny(SessionKey key, String req, {String? message}) {
    final m = message?.trim() ?? '';
    _send(_writable(key.computer), {
      'op': 'ui_deny',
      'id': key.id,
      'req': req,
      if (m.isNotEmpty) 'message': m.length > maxDenyMessage ? m.substring(0, maxDenyMessage) : m,
    });
  }
}
