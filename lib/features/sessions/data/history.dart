// SESS-5 / SESS-6: the past Claude sessions of one folder ("Resume in …",
// P3c "All").
//
//   → {op:"ui_history", ws?, cwd?, q?, find?, before?, limit?}
//   ← {ev:"ui_history", cwd, sessions:[{id, t, p, m, sz, rid, f?, c?, br?}],
//      ws?, q?, more?}
//
// The answer goes to every phone, and an older desktop echoes neither `ws`
// nor the request id `q` (S-D3): an answer is taken when its `q` or `ws`
// matches, else when its `cwd` is the asked folder's root. A folder on a
// remote file system gets no answer at all, hence the timeout (10 s).
// `cwd` (a folder without a window) and `find` / paging need S-D3; an older
// desktop ignores them (its list is for the focused window: filtered by root).
//
// Owner: W2-A (sessions data).

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../../data/sync/clock.dart';
import '../../../data/sync/models.dart' show Json;
import 'format.dart';
import 'link_port.dart';

/// One past session (`ui_history.sessions[]`).
@immutable
class HistoryEntry {
  const HistoryEntry({
    required this.id,
    this.title = '',
    this.lastPrompt = '',
    this.firstPrompt,
    required this.modified,
    this.size = 0,
    this.rowId,
    this.count,
    this.branch,
  });

  static HistoryEntry? fromJson(Object? j) {
    if (j is! Map || j['id'] is! String || (j['id'] as String).isEmpty) return null;
    final m = j['m'];
    String? opt(String k) => j[k] is String && (j[k] as String).isNotEmpty ? j[k] as String : null;
    return HistoryEntry(
      id: j['id'] as String,
      title: j['t'] is String ? j['t'] as String : '',
      lastPrompt: j['p'] is String ? j['p'] as String : '',
      firstPrompt: opt('f'),
      // Unix seconds (milliseconds accepted from a desktop that sends them).
      modified: DateTime.fromMillisecondsSinceEpoch(m is num ? (m > 1e11 ? m.toInt() : (m * 1000).toInt()) : 0),
      size: j['sz'] is num ? (j['sz'] as num).toInt() : 0,
      rowId: opt('rid'),
      count: j['c'] is num ? (j['c'] as num).toInt() : null,
      branch: opt('br'),
    );
  }

  /// Claude session id (what `ui_open {resume}` takes).
  final String id;

  /// `t`.
  final String title;

  /// `p`: the last prompt.
  final String lastPrompt;

  /// `f`: the first prompt (S-D3).
  final String? firstPrompt;

  /// `m`.
  final DateTime modified;

  /// `sz`, bytes of the transcript.
  final int size;

  /// `rid`: the row id when it is open as a chat now (open that row instead
  /// of starting a second copy).
  final String? rowId;

  /// `c`: user messages (S-D3).
  final int? count;

  /// `br`: git branch (S-D3).
  final String? branch;

  bool get open => rowId != null;

  /// The title, "(untitled)" when empty (Tauri `Dock.svelte`).
  String get displayTitle => title.trim().isEmpty ? '(untitled)' : title;

  /// The P3c quoted line: the first prompt, else the last one; null when none.
  String? get quote {
    final q = firstPrompt ?? lastPrompt;
    return q.trim().isEmpty ? null : '"${oneLine(q, max: 80)}"';
  }

  /// P3 row: "Yesterday 21:40 · 142 messages" (the count when known).
  String line(DateTime now) => [historyWhen(modified, now), if (count != null) messageCount(count!)].join(' · ');

  /// P3c row under its group: "21:40 · 142 messages · feat/projects".
  String detail(DateTime now) =>
      [historyWhenInGroup(modified, now), if (count != null) messageCount(count!), ?branch].join(' · ');

  HistoryGroup groupAt(DateTime now) => historyGroupOf(modified, now);

  /// Client-side search over the title and prompts.
  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return [title, lastPrompt, firstPrompt ?? ''].any((t) => t.toLowerCase().contains(q));
  }
}

/// One answer: the folder it is for and its sessions, newest first.
@immutable
class HistoryPage {
  const HistoryPage({required this.cwd, required this.entries, this.more = false, this.echoed = false});

  final String cwd;
  final List<HistoryEntry> entries;

  /// The answer echoed the request (`q` or `ws`): a desktop with S-D3, which
  /// also honours `cwd`, `find` and paging.
  final bool echoed;

  /// More rows past this page (S-D3 paging).
  final bool more;

  /// Groups for P3c, in order, each non-empty.
  List<(HistoryGroup, List<HistoryEntry>)> grouped(DateTime now, {String query = ''}) {
    final by = <HistoryGroup, List<HistoryEntry>>{};
    for (final e in entries) {
      if (!e.matches(query)) continue;
      by.putIfAbsent(e.groupAt(now), () => []).add(e);
    }
    return [
      for (final g in HistoryGroup.values)
        if (by[g] != null) (g, by[g]!),
    ];
  }
}

/// Why the list did not come.
class HistoryError implements Exception {
  const HistoryError(this.code, this.text);

  static const timeout = HistoryError('timeout', 'The computer did not send the list of past sessions.');
  static const offline = HistoryError('offline', 'Not connected to the computer.');
  static const readonly = HistoryError('readonly', 'This device is view-only: only folders open on the computer.');

  /// 'timeout' | 'offline' | 'readonly'.
  final String code;
  final String text;

  @override
  String toString() => text;
}

final Random _rnd = Random();

/// Asks [link] for the past sessions of a folder: by window [ws], or by
/// folder [cwd] (S-D3, a folder without a window; refused on view-only
/// devices). [root] is the folder's absolute path, used to tell this answer
/// from one meant for another phone (defaults to [cwd]).
Future<HistoryPage> fetchHistory(
  SessionLink link, {
  String? ws,
  String? cwd,
  String? root,
  String? find,
  int? before,
  int? limit,
  Duration timeout = const Duration(seconds: 10),
  SyncClock clock = const SyncClock(),
}) {
  final want = root ?? cwd;
  if (cwd != null && ws == null && link.status.viewOnly) return Future.error(HistoryError.readonly);
  final q = 'h${_rnd.nextInt(1 << 30).toRadixString(36)}';
  final c = Completer<HistoryPage>();
  late void Function() off;
  Timer? timer;
  void finish() {
    off();
    timer?.cancel();
  }

  off = link.on('ui_history', (Json ev) {
    if (c.isCompleted) return;
    final evCwd = ev['cwd'] is String ? ev['cwd'] as String : '';
    final bool ours;
    if (ev['q'] is String) {
      ours = ev['q'] == q;
    } else if (ev['ws'] is String && ws != null) {
      ours = ev['ws'] == ws;
    } else if (want != null && want.isNotEmpty) {
      ours = sameRoot(evCwd, want);
    } else {
      ours = true;
    }
    if (!ours) return;
    finish();
    final rows = ev['sessions'] is List ? ev['sessions'] as List : const [];
    c.complete(
      HistoryPage(
        cwd: evCwd,
        entries: List.unmodifiable([for (final r in rows) ?HistoryEntry.fromJson(r)]),
        more: ev['more'] == true,
        echoed: ev['q'] is String || ev['ws'] is String,
      ),
    );
  });
  final sent = link.send({
    'op': 'ui_history',
    'ws': ?ws,
    if (ws == null) 'cwd': ?cwd,
    'q': q,
    if (find != null && find.trim().isNotEmpty) 'find': find.trim(),
    'before': ?before,
    'limit': ?limit,
  });
  if (!sent) {
    finish();
    return Future.error(HistoryError.offline);
  }
  timer = clock.timer(timeout, () {
    if (c.isCompleted) return;
    finish();
    c.completeError(HistoryError.timeout);
  });
  return c.future;
}
