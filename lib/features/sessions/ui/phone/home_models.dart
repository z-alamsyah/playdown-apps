// What the phone home screens (P1 Sessions, P2 Filter, P3 New session, P3b
// Where, P3c Resume) draw, independent of where the data comes from: the
// live sessions index (W2-A, wired by the integrator) or the mock fixtures
// (goldens, gallery, widget tests).
//
// Identity (wave 2 route identity): a session is computer id + session id,
// a folder is computer id + folder root (the absolute path; `ws` labels are
// not stable). Mock folders use their `path` as the root.
//
// Owner: W2-B (phone home + new session).

import 'package:flutter/foundation.dart';

import '../../../../data/models.dart' show SessionKind, SessionStatus;

/// A folder on a computer: computer id + root (absolute path).
@immutable
class FolderRef {
  const FolderRef(this.computerId, this.root);

  /// `[cid, root]` (prefs); null when it does not fit.
  static FolderRef? fromJson(Object? j) {
    if (j is List && j.length == 2 && j[0] is String && j[1] is String) {
      return FolderRef(j[0] as String, j[1] as String);
    }
    return null;
  }

  final String computerId;
  final String root;

  List<String> toJson() => [computerId, root];

  @override
  bool operator ==(Object other) => other is FolderRef && other.computerId == computerId && other.root == root;

  @override
  int get hashCode => Object.hash(computerId, root);

  @override
  String toString() => '$computerId:$root';
}

/// A paired computer as the home screens need it.
@immutable
class HomeComputer {
  const HomeComputer({
    required this.id,
    required this.name,
    this.online = false,
    this.viewOnly = false,
    this.linkLabel = '',
    this.playdownClosed = false,
    this.offline = false,
  });

  final String id;

  /// Alias or the computer's own name.
  final String name;

  /// The link is up.
  final bool online;

  /// This device may only look (`hello.view_only`): no write controls.
  final bool viewOnly;

  /// 'Tailscale' / 'Wi-Fi' / '' (offline).
  final String linkLabel;

  /// The companion is up but Playdown is not running there (S-C4): its
  /// sessions are not shown as live rows.
  final bool playdownClosed;

  /// Not reached (a connect attempt failed): P1 says "`name` is offline.".
  final bool offline;

  /// New sessions can be started there.
  bool get canStart => online && !viewOnly && !playdownClosed;
}

/// A folder of a computer: an open Playdown window (`ws` set), or one seen
/// open before / typed before that is closed now ([recent]).
@immutable
class HomeFolder {
  const HomeFolder({
    required this.computerId,
    required this.root,
    required this.name,
    this.displayPath,
    this.ws,
    this.sessions = 0,
    this.needsYou = 0,
    this.recent = false,
  });

  final String computerId;

  /// Absolute path on the computer (the identity).
  final String root;

  /// Last path segment ("web-app").
  final String name;

  /// Display path as given (S-C7 home known, mock); else [shortHomePath].
  final String? displayPath;

  /// The window label on the computer; null when the folder is not open.
  final String? ws;

  /// Sessions in it (`workspaces.sessions`); last known for an offline computer.
  final int sessions;

  /// Sessions waiting for an answer (`workspaces.blocked`).
  final int needsYou;

  /// Closed now: seen open or typed before.
  final bool recent;

  /// Display path: home-relative when it can be (`~/work/web-app`).
  String get path => displayPath ?? shortHomePath(root);

  bool get open => ws != null && ws!.isNotEmpty;

  FolderRef get ref => FolderRef(computerId, root);
}

/// What a blocked chat waits for (`pending[0]`, or S-D1 `pv`).
@immutable
class PendingAsk {
  const PendingAsk({
    required this.req,
    this.tool = '',
    this.verb = '',
    this.cmd = '',
    this.detail = '',
    this.question,
    this.plan = false,
  });

  /// From a `pending[]` item or S-D1 `pv`: `{r, n, v, d, cmd, q?, plan?}`.
  /// `q` is the question list (`[{q, h, m, o}]`, first one used) or a string.
  static PendingAsk? fromJson(Object? j) {
    if (j is! Map) return null;
    String str(String k) => j[k] is String ? j[k] as String : '';
    String? question;
    final q = j['q'];
    if (q is String && q.isNotEmpty) {
      question = q;
    } else if (q is List && q.isNotEmpty) {
      final first = q.first;
      question = first is Map && first['q'] is String ? first['q'] as String : (first is String ? first : '');
    } else if (q is Map && q['q'] is String) {
      question = q['q'] as String;
    }
    final plan = j['plan'] != null && j['plan'] != false;
    return PendingAsk(
      req: str('r'),
      tool: str('n'),
      verb: str('v'),
      cmd: str('cmd'),
      detail: str('d'),
      question: question,
      plan: plan,
    );
  }

  /// Request id (`pending[].r`), sent back with `ui_allow` / `ui_deny`.
  final String req;

  /// Tool name (`n`, e.g. "Bash").
  final String tool;

  /// Label for the tool (`v`), preferred over [tool] when set.
  final String verb;

  /// The command (`cmd`) for shell tools.
  final String cmd;

  /// What the tool does (`d`).
  final String detail;

  /// The first question of an AskUserQuestion request.
  final String? question;

  /// A plan to approve.
  final bool plan;

  /// A plain tool request that Allow / Deny can answer from a card (has `r`,
  /// no question, no plan; `TR/monitor.rs simple_request`).
  bool get simple => req.isNotEmpty && question == null && !plan;
}

/// The running workflow of a session (S-D1 `wf {nm, cur, of, el}`).
@immutable
class WorkflowProgress {
  const WorkflowProgress({required this.name, this.current = 0, this.total = 0, this.elapsed, this.asOf});

  /// `{nm, cur, of, el}` (el in ms); null when it does not fit.
  static WorkflowProgress? fromJson(Object? j) {
    if (j is! Map) return null;
    int n(String k) => j[k] is num ? (j[k] as num).toInt() : 0;
    final el = j['el'];
    return WorkflowProgress(
      name: j['nm'] is String ? j['nm'] as String : '',
      current: n('cur'),
      total: n('of'),
      elapsed: el is num ? Duration(milliseconds: el.toInt()) : null,
    );
  }

  final String name;
  final int current;
  final int total;
  final Duration? elapsed;

  /// When [elapsed] was true (the row arrived): the desktop does not resend
  /// the list as time passes, so the running time counts on from here.
  final DateTime? asOf;

  /// [elapsed] at [now] (counted on from [asOf]); [elapsed] without either.
  Duration? elapsedAt(DateTime? now) {
    final e = elapsed;
    if (e == null || now == null || asOf == null) return e;
    final d = now.difference(asOf!);
    return d.isNegative ? e : e + d;
  }

  /// 0..1, null when the phase count is unknown.
  double? get fraction => total > 0 ? (current / total).clamp(0.0, 1.0) : null;
}

/// One session on the home list (a `sessions` row, keyed computer + id).
@immutable
class HomeSession {
  const HomeSession({
    required this.computerId,
    required this.id,
    required this.title,
    required this.kind,
    required this.status,
    this.chat = false,
    this.root,
    this.ws,
    this.pending,
    this.workflow,
    this.since,
    this.previewText,
    this.previewMuted = false,
    this.progressValue,
    this.timeText,
    this.cached = false,
  });

  final String computerId;
  final String id;

  /// Display name: `custom || title || label`.
  final String title;

  /// Agent (chat UI or agent terminal) or plain terminal.
  final SessionKind kind;

  /// needsYou (blocked) / working / idle (idle and done).
  final SessionStatus status;

  /// A chat UI session (`kind == "claude-ui"`): the "UI" badge, Allow / Deny.
  final bool chat;

  /// Root of the folder it runs in (null when the computer does not say).
  final String? root;

  /// The window label (`ws`).
  final String? ws;

  /// What it waits for while blocked (S-D1 `pv`, or a v2 attach peek).
  final PendingAsk? pending;

  /// Its running workflow (S-D1 `wf`).
  final WorkflowProgress? workflow;

  /// When it entered its status (S-D1 `since`, else the client's first sight
  /// of that status).
  final DateTime? since;

  /// Preview line as given (mock fixtures); else built from [pending] /
  /// [workflow]. May hold `inline code` in backticks.
  final String? previewText;
  final bool previewMuted;

  /// Progress bar as given (mock); else [workflow]'s fraction.
  final double? progressValue;

  /// Card time as given (mock: "now", "2m"); else relative to [since].
  final String? timeText;

  /// Kept by this device: its computer is offline (listed under it).
  final bool cached;

  FolderRef? get folder => root == null ? null : FolderRef(computerId, root!);

  /// Session key across computers.
  String get key => '$computerId/$id';
}

/// A past agent session that can be resumed (`ui_history` row).
@immutable
class HistoryEntry {
  const HistoryEntry({
    required this.id,
    this.title = '',
    this.lastPrompt = '',
    this.firstPrompt,
    this.modified,
    this.count,
    this.branch,
    this.openId,
    this.line,
    this.detail,
    this.group,
    this.quote,
  });

  /// `{id, t, p, m (seconds), sz, rid, f?, c?, br?}`; null without an id.
  static HistoryEntry? fromJson(Object? j) {
    if (j is! Map || j['id'] is! String) return null;
    String? opt(String k) => j[k] is String && (j[k] as String).isNotEmpty ? j[k] as String : null;
    final m = j['m'];
    return HistoryEntry(
      id: j['id'] as String,
      title: opt('t') ?? '',
      lastPrompt: opt('p') ?? '',
      firstPrompt: opt('f'),
      modified: m is num ? DateTime.fromMillisecondsSinceEpoch((m * 1000).round()) : null,
      count: j['c'] is num ? (j['c'] as num).toInt() : null,
      branch: opt('br'),
      openId: opt('rid'),
    );
  }

  /// Claude session id (`resume` value).
  final String id;

  /// Title (`t`); "(untitled)" when empty.
  final String title;

  /// Last prompt (`p`).
  final String lastPrompt;

  /// First prompt (`f`, S-D3).
  final String? firstPrompt;

  /// Last change (`m`).
  final DateTime? modified;

  /// User message count (`c`, S-D3).
  final int? count;

  /// Git branch (`br`, S-D3).
  final String? branch;

  /// Still open as this chat session id (`rid`): opened, not duplicated.
  final String? openId;

  /// Mock overrides (verbatim fixture strings): P3 line, P3c detail line,
  /// P3c group, P3c quoted first message.
  final String? line;
  final String? detail;
  final String? group;
  final String? quote;

  bool get open => openId != null;
}

/// One page of history (at most 60 without S-D3 paging).
@immutable
class HistoryPage {
  const HistoryPage(this.entries, {this.more = false});

  final List<HistoryEntry> entries;

  /// Older entries exist (S-D3 `before` paging).
  final bool more;
}

/// A folder inside a folder (`list_dir`, S-D6a).
@immutable
class DirEntry {
  const DirEntry({required this.name, required this.path});

  final String name;
  final String path;
}

/// The computer did not answer a history request in time.
class HistoryTimeout implements Exception {
  const HistoryTimeout();

  @override
  String toString() => 'history timeout';
}

/// An action failed; [text] is for a person.
class SessionsActionError implements Exception {
  const SessionsActionError(this.text);

  final String text;

  @override
  String toString() => text;
}

/// `/Users/me/work/x` and `/home/me/work/x` → `~/work/x` (S-C7 sends the
/// real home; until then macOS and Linux homes are rewritten). [home], when
/// known, is used instead.
String shortHomePath(String root, {String? home}) {
  if (home != null && home.isNotEmpty) {
    final h = home.endsWith('/') ? home.substring(0, home.length - 1) : home;
    if (root == h) return '~';
    if (root.startsWith('$h/')) return '~${root.substring(h.length)}';
    return root;
  }
  final m = RegExp(r'^/(?:Users|home)/[^/]+(?=/|$)').firstMatch(root);
  if (m == null) return root;
  return '~${root.substring(m.end)}';
}

/// Last path segment of [root] ("web-app" for "~/work/web-app").
String folderNameOf(String root) {
  final parts = root.split(RegExp(r'[/\\]')).where((p) => p.isNotEmpty);
  return parts.isEmpty ? root : parts.last;
}
