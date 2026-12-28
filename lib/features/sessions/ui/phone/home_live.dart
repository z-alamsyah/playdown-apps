// The live side of the phone home seam: maps the sessions data (W2-A,
// `features/sessions/data`) onto the cubits P1 / P2 / P3 / P3b / P3c read
// (home_port.dart). Each falls back to the design fixtures while the
// sessions data is not live ([SessionsLive] false: goldens, gallery).
//
// Owner: W2-B (phone home + new session).

import 'dart:async';

import '../../../../app/di/di.dart';
import '../../../../data/mock/cubits.dart';
import '../../data/actions.dart' as data show DirEntry, SessionActionError, SessionActions;
import '../../data/actions.dart' show SessionActions;
import '../../data/cubits.dart';
import '../../data/history.dart' as data show HistoryEntry, HistoryError, fetchHistory;
import '../../data/link_port.dart' show SessionLink;
import '../../data/local_store.dart';
import '../../data/models.dart' as data;
import 'home_mock.dart';
import 'home_models.dart';
import 'home_port.dart';

// ------------------------------------------------------------------ mapping

/// 'tailscale' | 'https' | 'lan' (link kind) → the label of the design.
String linkLabelOf(String? kind) => switch (kind) {
  'tailscale' || 'https' => 'Tailscale',
  'lan' => 'Wi-Fi',
  _ => '',
};

HomeComputer homeComputerOf(data.ComputerSessions c) => HomeComputer(
  id: c.id,
  name: c.name,
  online: c.online,
  viewOnly: c.viewOnly,
  linkLabel: linkLabelOf(c.kind),
  playdownClosed: c.playdownClosed,
  offline: c.offline,
);

/// A folder: open (with its window) unless it is only known from the cache.
HomeFolder homeFolderOf(data.LiveFolder f) {
  final open = f.open && !f.cached && (f.ws?.isNotEmpty ?? false);
  return HomeFolder(
    computerId: f.computer,
    root: f.root,
    name: f.name,
    displayPath: f.path.isEmpty ? null : f.path,
    ws: open ? f.ws : null,
    sessions: f.sessions,
    needsYou: f.blocked,
    recent: !open,
  );
}

PendingAsk pendingAskOf(data.PendingRequest p) => PendingAsk(
  req: p.req,
  tool: p.name,
  verb: p.verb,
  cmd: p.cmd ?? '',
  detail: p.detail,
  question: p.questions.isEmpty ? null : p.questions.first.question,
  plan: p.plan,
);

WorkflowProgress workflowOf(data.WorkflowProgress w) =>
    WorkflowProgress(name: w.name, current: w.current, total: w.of, elapsed: w.elapsed, asOf: w.asOf);

/// [pending]: the peeked request (PendingPeekCubit), else the row's own.
HomeSession homeSessionOf(data.LiveSession s, {data.PendingRequest? pending}) {
  final p = pending ?? s.pending;
  return HomeSession(
    computerId: s.computer,
    id: s.id,
    title: s.name,
    kind: s.kind,
    status: s.status,
    chat: s.chat,
    root: s.root,
    ws: s.ws.isEmpty ? null : s.ws,
    pending: p == null ? null : pendingAskOf(p),
    workflow: s.workflow == null ? null : workflowOf(s.workflow!),
    since: s.since,
    previewText: s.fixedPreview,
    previewMuted: s.fixedPreviewMuted,
    progressValue: s.fixedProgress,
    timeText: s.fixedTime,
    cached: s.cached,
  );
}

HistoryEntry historyEntryOf(data.HistoryEntry e) => HistoryEntry(
  id: e.id,
  title: e.title,
  lastPrompt: e.lastPrompt,
  firstPrompt: e.firstPrompt,
  modified: e.modified.millisecondsSinceEpoch == 0 ? null : e.modified,
  count: e.count,
  branch: e.branch,
  openId: e.rowId,
);

// ---------------------------------------------------------------- cubits

List<HomeComputer> liveHomeComputers(Watching deps) {
  if (!deps.read<SessionsLive>().it) return mockHomeComputers(deps.read<MockComputers>().it);
  return [
    for (final c in deps.watch<SessionsSnapshotCubit>().state.computers)
      if (!c.removed) homeComputerOf(c),
  ];
}

/// Per computer: its open windows, then the folders used or seen before
/// (FolderChoicesCubit: recent list, seen list, cached windows).
List<HomeFolder> liveHomeFolders(Watching deps) {
  if (!deps.read<SessionsLive>().it) return mockHomeFolders(deps.read<MockFolders>().it);
  final out = <HomeFolder>[];
  for (final c in deps.watch<SessionsSnapshotCubit>().state.computers) {
    if (c.removed) continue;
    final choices = deps.watch<FolderChoicesCubit>(c.id).state;
    for (final f in [...choices.open, ...choices.recent]) {
      out.add(homeFolderOf(f));
    }
  }
  return out;
}

/// Every session; a Needs-you chat carries what it waits for (peeked when the
/// row does not say), for the card preview and Allow / Deny.
List<HomeSession> liveHomeSessions(Watching deps) {
  if (!deps.read<SessionsLive>().it) {
    return mockHomeSessions(deps.read<MockSessions>().it, deps.read<MockFolders>().it);
  }
  final out = <HomeSession>[];
  for (final c in deps.watch<SessionsSnapshotCubit>().state.computers) {
    if (c.removed) continue;
    for (final s in c.sessions) {
      data.PendingRequest? peeked;
      if (s.chat && s.status == data.SessionStatus.needsYou) {
        peeked = deps.watch<PendingPeekCubit>(s.key).state.value;
      }
      out.add(homeSessionOf(s, pending: peeked));
    }
  }
  return out;
}

PhoneSessionsPort livePhoneSessionsPort(Deps deps) {
  if (!deps.read<SessionsLive>().it) return MockPhoneSessions();
  return LivePhoneSessions(
    actions: () => deps.read<SessionActions>(),
    linkOf: (cid) => deps.read<SessionLinkOf>().it(cid),
    snapshot: () => deps.read<SessionsSnapshotCubit>().state,
    remember: (cid, root) => deps.read<SessionsLocal>().rememberFolder(cid, root),
  );
}

// --------------------------------------------------------------------- port

/// [PhoneSessionsPort] over the sessions data.
class LivePhoneSessions implements PhoneSessionsPort {
  LivePhoneSessions({required this.actions, required this.linkOf, required this.snapshot, required this.remember});

  final data.SessionActions Function() actions;
  final SessionLink Function(String computer) linkOf;
  final data.SessionsSnapshot Function() snapshot;
  final Future<void> Function(String cid, String root) remember;

  @override
  bool get live => true;

  Future<T> _guard<T>(FutureOr<T> Function() run) async {
    try {
      return await run();
    } on data.SessionActionError catch (e) {
      throw SessionsActionError(e.text);
    }
  }

  @override
  Future<void> allow(String computerId, String sessionId, String req) =>
      _guard(() => actions().allow(data.SessionKey(computerId, sessionId), req));

  @override
  Future<void> deny(String computerId, String sessionId, String req) =>
      _guard(() => actions().deny(data.SessionKey(computerId, sessionId), req));

  @override
  Future<String?> newChat(String computerId, String ws) =>
      _guard(() async => (await actions().newChat(computerId, ws: ws))?.id);

  @override
  Future<String?> newTerminal(String computerId, String ws) =>
      _guard(() async => (await actions().newTerminal(computerId, ws))?.id);

  @override
  Future<String?> resume(String computerId, String ws, String historyId) => _guard(
    () async =>
        (await actions().resume(
          computerId,
          data.HistoryEntry(id: historyId, modified: DateTime.fromMillisecondsSinceEpoch(0)),
          ws: ws,
        ))?.id,
  );

  /// By window for an open folder, else by root (S-D3 `cwd`). An older desktop
  /// ignores `find`: its answer is then filtered here.
  @override
  Future<HistoryPage> history(HomeFolder folder, {String? find, DateTime? before}) async {
    try {
      final page = await data.fetchHistory(
        linkOf(folder.computerId),
        ws: folder.ws,
        cwd: folder.ws == null ? folder.root : null,
        root: folder.root,
        find: find,
        before: before == null ? null : before.millisecondsSinceEpoch ~/ 1000,
      );
      final q = find?.trim() ?? '';
      final rows = (q.isEmpty || page.echoed) ? page.entries : page.entries.where((e) => e.matches(q));
      return HistoryPage([for (final e in rows) historyEntryOf(e)], more: page.more);
    } on data.HistoryError catch (e) {
      if (e.code == 'timeout') throw const HistoryTimeout();
      throw SessionsActionError(e.text);
    }
  }

  /// Asked of every computer; the answer of an older one is filtered locally.
  @override
  bool canSearchHistory(String computerId) => true;

  @override
  Future<String> openFolder(String computerId, String root) => _guard(() => actions().ensureWindow(computerId, root));

  @override
  Future<List<DirEntry>?> listDir(String computerId, String path) => _guard(() async {
    final rows = await actions().listDir(computerId, path);
    if (rows == null) return null;
    return [
      for (final data.DirEntry r in rows)
        if (r.dir) DirEntry(name: r.name, path: r.path),
    ];
  });

  @override
  String? home(String computerId) => snapshot().computer(computerId)?.home;

  @override
  void rememberFolder(String computerId, String root) {
    unawaited(remember(computerId, root).catchError((Object _) {}));
  }
}
