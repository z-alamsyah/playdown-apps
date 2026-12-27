// The design's fixtures (lib/data/mock) as sessions data, for goldens, the
// gallery and widget tests: the providers return these while the app is not
// wired to the saved computers (see providers.dart), and tests can override
// the providers with them.
//
// Folder roots are the fixtures' `Folder.path` (the route identity of the
// mock folders), and every string is the fixture's own.
//
// Owner: W2-A (sessions data).

import '../../../data/link/link.dart' show LinkState;
import '../../../data/mock/fixtures.dart';
import '../../../data/models.dart';
import 'history.dart';
import 'models.dart';

/// The time the mockup shows (14:02 on Thu Dec 24, 2026).
final mockNow = DateTime(2026, 12, 24, 14, 2);

/// Mock requests behind the fixtures' previews.
PendingRequest? _mockPending(Session s) => switch (s.id) {
  'project-module-revamp' => const PendingRequest(req: 'mock-p1', name: 'Bash', verb: 'Run', detail: 'pnpm test', cmd: 'pnpm test'),
  'release-notes' => const PendingRequest(req: 'mock-q1', questions: [PendingQuestion(question: 'Ship 1.0.1 to the store?')]),
  _ => null,
};

String _raw(SessionStatus s) => switch (s) {
  SessionStatus.needsYou => 'blocked',
  SessionStatus.working => 'working',
  SessionStatus.idle => 'idle',
  SessionStatus.finished => 'done',
};

LiveFolder _folder(Folder f, Computer c) => LiveFolder(
  key: FolderKey(f.computerId, f.path),
  ws: f.open ? f.id : null,
  name: f.name,
  path: f.path,
  computerName: c.name,
  open: f.open,
  sessions: f.sessionCount,
  blocked: f.needsYouCount,
  branch: f.branch,
  cached: !c.online,
  mockId: f.id,
);

LiveSession mockLiveSession(Session s) {
  final c = Mock.computers.firstWhere((c) => c.id == s.computerId);
  Folder? f;
  for (final x in Mock.folders) {
    if (x.id == s.folderId) f = x;
  }
  return LiveSession(
    key: SessionKey(s.computerId, s.id),
    label: s.title,
    rawStatus: _raw(s.status),
    chat: s.badge == 'UI',
    agent: s.kind == SessionKind.agent && s.badge != 'UI',
    ws: s.folderId,
    computerName: c.name,
    root: f?.path,
    folderName: f?.name ?? '',
    folderPath: f?.path,
    pending: _mockPending(s),
    fixedPreview: s.preview,
    fixedPreviewMuted: s.previewMuted,
    fixedProgress: s.progress,
    fixedTime: s.time,
    shortTitle: s.shortTitle,
    mockFolderId: s.folderId,
  );
}

/// Every fixture computer with its folders and sessions.
SessionsSnapshot mockSessionsSnapshot() => SessionsSnapshot(
  computers: [
    for (final c in Mock.computers)
      ComputerSessions(
        id: c.id,
        name: c.name,
        state: c.online ? LinkState.up : LinkState.down,
        viewOnly: c.access == 'View only',
        playdown: c.online ? true : null,
        kind: switch (c.link) {
          'Tailscale' => 'tailscale',
          'Wi-Fi' => 'lan',
          _ => null,
        },
        sessions: [
          for (final s in Mock.sessions)
            if (s.computerId == c.id) mockLiveSession(s),
        ],
        folders: [
          for (final f in Mock.folders)
            if (f.computerId == c.id) _folder(f, c),
        ],
        foldersCached: !c.online,
      ),
  ],
);

/// The P3c fixtures as a history page, seen at [mockNow] (their times and
/// counts give back the fixtures' lines through [HistoryEntry.detail]).
HistoryPage mockHistoryPage() {
  DateTime at(int y, int mo, int d, int h, int mi) => DateTime(y, mo, d, h, mi);
  return HistoryPage(
    cwd: Mock.webApp.path,
    entries: [
      HistoryEntry(
        id: '11111111-0000-4000-8000-000000000001',
        title: 'Project module revamp',
        firstPrompt: 'bikin modul project baru sesuai PRD…',
        modified: at(2026, 12, 23, 21, 40),
        count: 142,
        branch: 'feat/projects',
      ),
      HistoryEntry(
        id: '11111111-0000-4000-8000-000000000002',
        title: 'Fix pagination on chats list',
        firstPrompt: 'page 2 kosong padahal ada 40 chat',
        modified: at(2026, 12, 21, 10, 5),
        count: 38,
        branch: 'fix/chats-page',
      ),
      HistoryEntry(
        id: '11111111-0000-4000-8000-000000000003',
        title: 'Wave 2 build',
        firstPrompt: 'jalankan dg-wave untuk wave 2',
        modified: at(2026, 12, 20, 16, 30),
        count: 410,
        branch: 'feat/chats',
        rowId: 'wave-2-build',
      ),
      HistoryEntry(
        id: '11111111-0000-4000-8000-000000000004',
        title: 'Wave 1 release notes',
        firstPrompt: 'rangkum perubahan wave 1',
        modified: at(2026, 12, 19, 18, 0),
        count: 12,
        branch: 'main',
      ),
      HistoryEntry(
        id: '11111111-0000-4000-8000-000000000005',
        title: 'Set up Playwright',
        firstPrompt: 'pasang playwright dan 1 test login',
        modified: at(2026, 12, 12, 11, 20),
        count: 64,
        branch: 'main',
      ),
    ],
  );
}
