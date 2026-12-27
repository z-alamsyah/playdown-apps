// Mock data for the phone home screens: the fixtures of design/mockup.html
// (lib/data/mock/fixtures.dart) turned into the home models, and a port
// whose actions answer at once with mock sessions. Goldens, the gallery and
// widget tests of other groups draw from these.
//
// Owner: W2-B (phone home + new session).

import 'package:flutter/foundation.dart';

import '../../../../data/mock/fixtures.dart';
import '../../../../data/models.dart';
import '../../../../screens/phone_a/mock_extra.dart';
import 'home_models.dart';
import 'home_port.dart';
import 'home_texts.dart';

/// The fixture computers.
List<HomeComputer> mockHomeComputers(List<Computer> computers) => [
  for (final c in computers)
    HomeComputer(
      id: c.id,
      name: c.name,
      online: c.online,
      viewOnly: c.access == 'View only',
      linkLabel: c.link,
    ),
];

/// The fixture folders. A mock folder's root is its `path` (as in the
/// router's mockFolderAt); an open one has its id as `ws`.
List<HomeFolder> mockHomeFolders(List<Folder> folders) => [
  for (final f in folders)
    HomeFolder(
      computerId: f.computerId,
      root: f.path,
      name: f.name,
      displayPath: f.path,
      ws: f.open ? f.id : null,
      sessions: f.sessionCount,
      needsYou: f.needsYouCount,
      recent: !f.open,
    ),
];

/// The fixture sessions. Previews, progress and times are the mockup's
/// strings; a blocked chat gets a simple pending request (Allow / Deny), a
/// preview starting "Asks:" a question.
List<HomeSession> mockHomeSessions(List<Session> sessions, List<Folder> folders) {
  String? rootOf(String folderId) {
    for (final f in folders) {
      if (f.id == folderId) return f.path;
    }
    return null;
  }

  return [
    for (final s in sessions)
      HomeSession(
        computerId: s.computerId,
        id: s.id,
        title: s.title,
        kind: s.kind,
        status: s.status,
        chat: s.badge == 'UI',
        root: rootOf(s.folderId),
        ws: s.folderId,
        pending: s.status == SessionStatus.needsYou
            ? ((s.preview ?? '').startsWith('Asks')
                  ? PendingAsk(req: 'mock-${s.id}', question: s.preview)
                  : PendingAsk(req: 'mock-${s.id}', tool: 'Bash', cmd: 'pnpm test'))
            : null,
        previewText: s.preview,
        previewMuted: s.previewMuted,
        progressValue: s.progress,
        timeText: s.time,
      ),
  ];
}

/// The fixture resume lists: web-app has the mockup's P3c list (with the P3
/// lines of its first three closed rows); the other folders have the short
/// made-up lists of [PhoneAMock.resumeByFolder].
List<HistoryEntry> mockHistory(String folderId) {
  if (folderId == Mock.webApp.id) {
    String? p3Line(String title) {
      for (final r in Mock.resumeRecent) {
        if (r.title == title) return r.subtitle;
      }
      return null;
    }

    return [
      for (final e in Mock.resumeAllEntries)
        HistoryEntry(
          id: 'mock:${e.title}',
          title: e.title,
          lastPrompt: _unquote(e.firstMessage ?? ''),
          openId: e.open ? PhoneAMock.sessionIdForTitle(e.title) : null,
          line: p3Line(e.title) ?? e.detail,
          detail: e.detail,
          group: e.group,
          quote: e.firstMessage,
        ),
    ];
  }
  return [
    for (final r in PhoneAMock.resumeByFolder[folderId] ?? const <ResumeEntry>[])
      HistoryEntry(id: 'mock:${r.title}', title: r.title, line: r.subtitle, detail: r.subtitle, group: 'Earlier'),
  ];
}

String _unquote(String s) => s.length >= 2 && s.startsWith('"') && s.endsWith('"') ? s.substring(1, s.length - 1) : s;

/// Actions over the fixtures: new chats open "Wave 2 build", new terminals
/// "pnpm dev", a resumed row the session of the same title.
class MockPhoneSessions implements PhoneSessionsPort {
  /// Calls made, newest last (tests).
  @visibleForTesting
  final List<String> calls = [];

  @override
  bool get live => false;

  Folder? _folderAt(String computerId, String root) {
    for (final f in Mock.folders) {
      if (f.computerId == computerId && f.path == root) return f;
    }
    return null;
  }

  @override
  Future<void> allow(String computerId, String sessionId, String req) async => calls.add('allow $sessionId $req');

  @override
  Future<void> deny(String computerId, String sessionId, String req) async => calls.add('deny $sessionId $req');

  @override
  Future<String?> newChat(String computerId, String ws) async {
    calls.add('newChat $ws');
    return Mock.wave2Build.id;
  }

  @override
  Future<String?> newTerminal(String computerId, String ws) async {
    calls.add('newTerminal $ws');
    return Mock.pnpmDev.id;
  }

  @override
  Future<String?> resume(String computerId, String ws, String historyId) async {
    calls.add('resume $ws $historyId');
    final title = historyId.startsWith('mock:') ? historyId.substring(5) : historyId;
    return PhoneAMock.sessionIdForTitle(title);
  }

  @override
  Future<HistoryPage> history(HomeFolder folder, {String? find, DateTime? before}) async {
    final f = _folderAt(folder.computerId, folder.root);
    final all = f == null ? const <HistoryEntry>[] : mockHistory(f.id);
    return HistoryPage([
      for (final e in all)
        if (find == null || historyMatches(e, find)) e,
    ]);
  }

  @override
  bool canSearchHistory(String computerId) => false;

  @override
  Future<String> openFolder(String computerId, String root) async {
    calls.add('openFolder $root');
    return _folderAt(computerId, root)?.id ?? root;
  }

  @override
  Future<List<DirEntry>?> listDir(String computerId, String path) async => null;

  @override
  String? home(String computerId) => null;

  @override
  void rememberFolder(String computerId, String root) => calls.add('remember $root');
}
