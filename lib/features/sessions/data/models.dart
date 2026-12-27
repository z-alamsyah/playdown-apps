// What the sessions data hands to the screens: every session and folder of
// every paired computer, keyed by computer + id (folders by computer + root,
// since `ws` labels are not stable).
//
// Owner: W2-A (sessions data).

import 'package:flutter/foundation.dart';

import '../../../data/link/link.dart' show LinkState;
import '../../../data/models.dart';
import '../../../data/sync/models.dart' show Json;
import 'format.dart';

export '../../../data/models.dart' show SessionKind, SessionStatus;

/// One session: the computer and the desktop's row id.
@immutable
class SessionKey {
  const SessionKey(this.computer, this.id);

  final String computer;
  final String id;

  @override
  bool operator ==(Object other) => other is SessionKey && other.computer == computer && other.id == id;

  @override
  int get hashCode => Object.hash(computer, id);

  @override
  String toString() => '$computer/$id';
}

/// One folder: the computer and the folder's absolute path (`workspaces.root`).
/// In mock mode the root is the fixture's `Folder.path`.
@immutable
class FolderKey {
  const FolderKey(this.computer, this.root);

  final String computer;
  final String root;

  @override
  bool operator ==(Object other) => other is FolderKey && other.computer == computer && other.root == root;

  @override
  int get hashCode => Object.hash(computer, root);

  @override
  String toString() => '$computer:$root';
}

/// `sessions[].status` as the lists show it: blocked → Needs you, working →
/// Working, idle / done / anything else → Idle.
SessionStatus statusOfRaw(String raw) => switch (raw) {
  'blocked' => SessionStatus.needsYou,
  'working' => SessionStatus.working,
  _ => SessionStatus.idle,
};

/// One question of an AskUserQuestion request.
@immutable
class PendingQuestion {
  const PendingQuestion({required this.question, this.header = '', this.multi = false, this.options = const []});

  static PendingQuestion? fromJson(Object? j) {
    if (j is! Map || j['q'] is! String) return null;
    return PendingQuestion(
      question: j['q'] as String,
      header: j['h'] is String ? j['h'] as String : '',
      multi: j['m'] == true,
      options: [
        for (final o in (j['o'] is List ? j['o'] as List : const []))
          if (o is Map && o['l'] is String) (label: o['l'] as String, description: o['d'] is String ? o['d'] as String : ''),
      ],
    );
  }

  final String question;
  final String header;
  final bool multi;
  final List<({String label, String description})> options;
}

/// What a blocked chat waits for: the first entry of `pending[]` (from a
/// `ui` event) or the session row's `pv` (S-D1, same fields; `q` holds only
/// the first question and `plan` is a flag).
@immutable
class PendingRequest {
  const PendingRequest({
    required this.req,
    this.name = '',
    this.verb = '',
    this.detail = '',
    this.cmd,
    this.always,
    this.questions = const [],
    this.plan = false,
    this.planText,
  });

  /// Null when [j] is not a request object.
  static PendingRequest? fromJson(Object? j) {
    if (j is! Map) return null;
    String str(String k) => j[k] is String ? j[k] as String : '';
    final q = j['q'];
    final plan = j['plan'];
    return PendingRequest(
      req: str('r'),
      name: str('n'),
      verb: str('v'),
      detail: str('d'),
      cmd: j['cmd'] is String && (j['cmd'] as String).isNotEmpty ? j['cmd'] as String : null,
      always: j['always'] is String && (j['always'] as String).isNotEmpty ? j['always'] as String : null,
      questions: [
        if (q is List)
          for (final x in q) ?PendingQuestion.fromJson(x)
        else if (q is Map)
          ?PendingQuestion.fromJson(q),
      ],
      plan: plan != null && plan != false,
      planText: plan is String ? plan : null,
    );
  }

  /// The first request of a `pending` list; null when it is empty.
  static PendingRequest? firstOf(Object? pending) => pending is List && pending.isNotEmpty ? fromJson(pending.first) : null;

  /// `pending[].r`: what `ui_allow` / `ui_deny` answer.
  final String req;

  /// Tool name ("Bash").
  final String name;

  /// What it does ("Run").
  final String verb;

  /// Short detail ("cargo test").
  final String detail;

  /// The command line of a Bash request.
  final String? cmd;

  /// "Always allow `cargo test`" when the request offers it.
  final String? always;
  final List<PendingQuestion> questions;
  final bool plan;
  final String? planText;

  /// A plain tool request that a card button can answer: it has a request id
  /// and is not a question or a plan (TR/monitor.rs `simple_request`).
  bool get simple => req.isNotEmpty && questions.isEmpty && !plan;

  /// The card preview line (P1, P1b): `Allow Bash: \`pnpm test\`?`,
  /// `Asks: "Ship 1.0.1 to the store?"`, or the plan card's title.
  String get preview {
    if (questions.isNotEmpty) return 'Asks: "${oneLine(questions.first.question)}"';
    if (plan) return "Ready to code? Claude's plan";
    final who = name.isNotEmpty ? name : verb;
    final what = cmd ?? detail;
    if (what.trim().isEmpty) return 'Allow ${who.isEmpty ? 'this' : who}?';
    return 'Allow $who: `${oneLine(what).replaceAll('`', "'")}`?';
  }
}

/// The running workflow of a chat (`wf` on the session row, S-D1).
@immutable
class WorkflowProgress {
  const WorkflowProgress({required this.name, required this.current, required this.of, required this.elapsed, this.asOf});

  /// [asOf]: when the row arrived (the running time counts on from there).
  static WorkflowProgress? fromJson(Object? j, {DateTime? asOf}) {
    if (j is! Map) return null;
    final cur = j['cur'], of = j['of'], el = j['el'];
    return WorkflowProgress(
      name: j['nm'] is String ? j['nm'] as String : '',
      current: cur is num ? cur.toInt() : 0,
      of: of is num ? of.toInt() : 0,
      elapsed: Duration(milliseconds: el is num ? el.toInt() : 0),
      asOf: asOf,
    );
  }

  final String name;
  final int current;
  final int of;

  /// How long it has run (`el`, ms) when the row was sent.
  final Duration elapsed;

  /// When this phone got [elapsed] (null: not counted on).
  final DateTime? asOf;

  /// The running time at [now], counted on from [asOf].
  Duration elapsedAt(DateTime? now) {
    if (now == null || asOf == null) return elapsed;
    final d = now.difference(asOf!);
    return d.isNegative ? elapsed : elapsed + d;
  }

  /// 0..1 for the card's progress bar; null when the phase count is unknown.
  double? get fraction => of > 0 ? (current / of).clamp(0, 1).toDouble() : null;

  /// "Workflow dg-wave · phase 3 of 7 · 1h 2m".
  String get preview => previewAt(null);

  /// [preview] with the running time at [now].
  String previewAt(DateTime? now) {
    final el = elapsedAt(now);
    return [
      name.isEmpty ? 'Workflow' : 'Workflow $name',
      if (of > 0) 'phase $current of $of',
      if (el > Duration.zero) formatElapsed(el),
    ].join(' · ');
  }
}

/// One session of one computer.
@immutable
class LiveSession {
  const LiveSession({
    required this.key,
    required this.label,
    this.title,
    this.custom,
    required this.rawStatus,
    required this.chat,
    this.agent = false,
    required this.ws,
    required this.computerName,
    this.root,
    this.folderName = '',
    this.folderPath,
    this.since,
    this.pending,
    this.workflow,
    this.raw = const {},
    this.fixedPreview,
    this.fixedPreviewMuted = false,
    this.fixedProgress,
    this.fixedTime,
    this.shortTitle,
    this.mockFolderId,
    this.cached = false,
  });

  final SessionKey key;
  String get computer => key.computer;
  String get id => key.id;

  /// Row fields as sent (`label`, `title?`, `custom?`).
  final String label;
  final String? title;
  final String? custom;

  /// `status` as sent: idle | working | blocked | done.
  final String rawStatus;

  /// A Claude chat (`kind == "claude-ui"`); otherwise a terminal.
  final bool chat;

  /// A terminal started with the agent command (`agent: true`, S-D1).
  final bool agent;

  /// The Playdown window (`ws`) on the computer.
  final String ws;
  final String computerName;

  /// The folder's absolute path, null when its window is not listed.
  final String? root;

  /// The folder's name ("web-app"); '' when unknown.
  final String folderName;

  /// The folder for display (`~/work/web-app`).
  final String? folderPath;

  /// When the status was entered (`since` of S-D1, else the time this phone
  /// saw it change; null when unknown).
  final DateTime? since;

  /// The request it waits for (S-D1 `pv`), null without it; see
  /// [pendingPeekProvider] for the attach fallback.
  final PendingRequest? pending;

  /// The running workflow (S-D1 `wf`).
  final WorkflowProgress? workflow;

  /// The row as sent.
  final Json raw;

  // Mock mode only: the fixture's own strings.
  final String? fixedPreview;
  final bool fixedPreviewMuted;
  final double? fixedProgress;
  final String? fixedTime;

  /// Truncated title for narrow tablet tabs (mock only).
  final String? shortTitle;

  /// The fixture's folder id (mock only).
  final String? mockFolderId;

  /// From this device's copy: the computer is offline. What it does now is
  /// not known, so it reads as idle and waits for nothing.
  final bool cached;

  /// Display name: custom || title || label (|| id).
  String get name {
    for (final s in [custom, title, label]) {
      if (s != null && s.isNotEmpty) return s;
    }
    return id;
  }

  SessionStatus get status => statusOfRaw(rawStatus);

  SessionKind get kind => chat ? SessionKind.agent : SessionKind.terminal;

  /// "UI" for a chat.
  String? get badge => chat ? 'UI' : null;

  FolderKey? get folderKey => root == null ? null : FolderKey(computer, root!);

  /// "MacBook Kerja · web-app" (the computer alone when the folder is unknown).
  String get where => folderName.isEmpty ? computerName : '$computerName · $folderName';

  /// The card preview: the pending request (blocked), else the workflow.
  String? get preview => previewAt(null);

  /// [preview] with a workflow's running time at [now].
  String? previewAt(DateTime? now) {
    if (fixedPreview != null) return fixedPreview;
    if (status == SessionStatus.needsYou && pending != null) return pending!.preview;
    if (workflow != null) return workflow!.previewAt(now);
    return null;
  }

  /// The preview is drawn muted (a workflow line, not a question).
  bool get previewMuted {
    if (fixedPreview != null) return fixedPreviewMuted;
    return !(status == SessionStatus.needsYou && pending != null) && workflow != null;
  }

  /// 0..1 progress bar (working chats with a workflow).
  double? get progress => fixedProgress ?? (status == SessionStatus.working ? workflow?.fraction : null);

  /// The card time ("now", "2m"); null when unknown.
  String? timeAt(DateTime now) => fixedTime ?? (since == null ? null : relativeAge(since!, now));

  /// The P1 card's Allow / Deny buttons may answer from the row's `pv`.
  bool get quickAnswer => status == SessionStatus.needsYou && chat && (pending?.simple ?? false);

  /// The phase-1 list model, for widgets that take a [Session]. `folderId`
  /// is the fixture's folder id in mock mode, else the folder root (or `ws`).
  Session toSession({DateTime? now}) => Session(
    id: id,
    title: name,
    kind: kind,
    status: status,
    computerId: computer,
    folderId: mockFolderId ?? root ?? ws,
    badge: badge,
    preview: previewAt(now),
    previewMuted: previewMuted,
    progress: progress,
    time: now == null ? fixedTime : timeAt(now),
    shortTitle: shortTitle,
  );

  LiveSession copyWith({PendingRequest? pending, DateTime? since}) => LiveSession(
    key: key,
    label: label,
    title: title,
    custom: custom,
    rawStatus: rawStatus,
    chat: chat,
    agent: agent,
    ws: ws,
    computerName: computerName,
    root: root,
    folderName: folderName,
    folderPath: folderPath,
    since: since ?? this.since,
    pending: pending ?? this.pending,
    workflow: workflow,
    raw: raw,
    fixedPreview: fixedPreview,
    fixedPreviewMuted: fixedPreviewMuted,
    fixedProgress: fixedProgress,
    fixedTime: fixedTime,
    shortTitle: shortTitle,
    mockFolderId: mockFolderId,
    cached: cached,
  );

  @override
  String toString() => 'LiveSession($key, $name, $rawStatus)';
}

/// One folder (a Playdown window, or one seen open before) of one computer.
@immutable
class LiveFolder {
  const LiveFolder({
    required this.key,
    this.ws,
    required this.name,
    required this.path,
    required this.computerName,
    this.open = true,
    this.sessions = 0,
    this.blocked = 0,
    this.branch,
    this.cached = false,
    this.mockId,
  });

  final FolderKey key;
  String get computer => key.computer;

  /// Absolute path on the computer (`workspaces.root`).
  String get root => key.root;

  /// The window label; null for a folder known only from the cache.
  final String? ws;
  final String name;

  /// Display path (`~/work/web-app`).
  final String path;
  final String computerName;
  final bool open;
  final int sessions;

  /// Sessions waiting for an answer (`workspaces.blocked`).
  final int blocked;

  /// Git branch (S-D2), null when the desktop does not send it.
  final String? branch;

  /// From the phone's copy: the computer is offline or Playdown is closed.
  final bool cached;

  /// The fixture's folder id (mock only).
  final String? mockId;

  /// The phase-1 model (`id` is the mock id, else the root).
  Folder toFolder() => Folder(
    id: mockId ?? root,
    name: name,
    path: path,
    computerId: computer,
    branch: branch,
    sessionCount: sessions,
    needsYouCount: blocked,
    open: open,
    recent: !open,
  );

  Json toJson() => {
    'ws': ?ws,
    'root': root,
    'name': name,
    'open': open,
    'sessions': sessions,
    'blocked': blocked,
    'branch': ?branch,
  };

  @override
  String toString() => 'LiveFolder($key, ws=$ws${cached ? ', cached' : ''})';
}

/// Everything known about one computer's sessions.
@immutable
class ComputerSessions {
  const ComputerSessions({
    required this.id,
    required this.name,
    this.state = LinkState.idle,
    this.failed = false,
    this.viewOnly = false,
    this.playdown,
    this.home,
    this.kind,
    this.sessions = const [],
    this.folders = const [],
    this.foldersCached = false,
  });

  final String id;

  /// Display name (alias or the computer's own name).
  final String name;
  final LinkState state;

  /// A connect attempt failed since the link was last up (the link's error
  /// is set): the computer is offline, not just connecting for the first time.
  final bool failed;

  /// This device may only look (hello `view_only`, else the stored access).
  final bool viewOnly;

  /// Playdown is running on the computer (S-C4); null when the companion
  /// does not say.
  final bool? playdown;

  /// The computer user's home folder (S-C7, cached), null when unknown.
  final String? home;

  /// 'tailscale' | 'lan' | 'https' of the address that answered.
  final String? kind;

  /// Live sessions; the last ones seen ([LiveSession.cached]) while the
  /// computer is away; empty while Playdown is closed.
  final List<LiveSession> sessions;

  /// Open folders (live), or the last ones seen (cached).
  final List<LiveFolder> folders;
  final bool foldersCached;

  bool get online => state == LinkState.up;

  /// The computer removed this device.
  bool get removed => state == LinkState.refused;

  /// Not reached, and not merely connecting for the first time (P6 "Offline").
  bool get offline => !online && !removed && failed;

  /// Connected, but Playdown is not running there (S-C4).
  bool get playdownClosed => state == LinkState.up && playdown == false;

  int get needsYou => sessions.where((s) => s.status == SessionStatus.needsYou).length;
}

/// Every computer's sessions at one moment.
@immutable
class SessionsSnapshot {
  const SessionsSnapshot({this.computers = const []});

  static const empty = SessionsSnapshot();

  /// In the saved order.
  final List<ComputerSessions> computers;

  /// Every live session, computer by computer, each in the desktop's order.
  List<LiveSession> get sessions => [for (final c in computers) ...c.sessions];

  /// Every folder, computer by computer.
  List<LiveFolder> get folders => [for (final c in computers) ...c.folders];

  int get needsYou => computers.fold(0, (n, c) => n + c.needsYou);

  ComputerSessions? computer(String id) {
    for (final c in computers) {
      if (c.id == id) return c;
    }
    return null;
  }

  LiveSession? session(SessionKey key) {
    final c = computer(key.computer);
    if (c == null) return null;
    for (final s in c.sessions) {
      if (s.id == key.id) return s;
    }
    return null;
  }

  LiveFolder? folder(FolderKey key) {
    final c = computer(key.computer);
    if (c == null) return null;
    for (final f in c.folders) {
      if (f.root == key.root) return f;
    }
    return null;
  }

  /// The sessions in one folder.
  List<LiveSession> sessionsIn(FolderKey key) => [
    for (final s in computer(key.computer)?.sessions ?? const <LiveSession>[])
      if (s.root == key.root) s,
  ];
}
