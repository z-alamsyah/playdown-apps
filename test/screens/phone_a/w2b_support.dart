// Test support for the W2-B phone home tests: a scriptable fake of the
// sessions port (the live sessions index of W2-A is not used here), live-like
// fixtures for two computers, and an app harness with a small router that
// records where the screens navigate.
//
// Owner: W2-B (phone home + new session).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/data/models.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/sessions/ui/phone/home_models.dart';
import 'package:playdown_mobile/features/sessions/ui/phone/home_port.dart';
import 'package:playdown_mobile/screens/phone_a/p1.dart';
import 'package:playdown_mobile/screens/phone_a/p3c.dart';
import 'package:playdown_mobile/ui/chrome/chrome.dart';

/// A port whose answers the test scripts.
class FakePort implements PhoneSessionsPort {
  final List<String> calls = [];

  /// Session id returned by newChat / newTerminal / resume (null = none showed up).
  String? newId = 'new-1';

  /// History per folder root; a missing root answers an empty page.
  final Map<String, HistoryPage> historyByRoot = {};

  /// History pages for `before` requests (paging), by root.
  final Map<String, HistoryPage> olderByRoot = {};

  /// `find` answers.
  final Map<String, List<HistoryEntry>> found = {};
  bool searchable = false;

  /// Throw this from history (HistoryTimeout / SessionsActionError).
  Object? historyError;

  /// Holds history answers until completed (null = answer at once).
  Completer<void>? historyGate;

  /// openFolder answer (ws) or error.
  String openWs = 'win-new';
  Object? openError;

  /// list_dir: null = not supported; else folders per path.
  Map<String, List<DirEntry>>? dirs;

  String? homeDir;

  @override
  bool live = true;

  @override
  Future<void> allow(String computerId, String sessionId, String req) async =>
      calls.add('allow $computerId $sessionId $req');

  @override
  Future<void> deny(String computerId, String sessionId, String req) async =>
      calls.add('deny $computerId $sessionId $req');

  @override
  Future<String?> newChat(String computerId, String ws) async {
    calls.add('newChat $computerId $ws');
    return newId;
  }

  @override
  Future<String?> newTerminal(String computerId, String ws) async {
    calls.add('newTerminal $computerId $ws');
    return newId;
  }

  @override
  Future<String?> resume(String computerId, String ws, String historyId) async {
    calls.add('resume $computerId $ws $historyId');
    return newId;
  }

  @override
  Future<HistoryPage> history(HomeFolder folder, {String? find, DateTime? before}) async {
    calls.add('history ${folder.computerId} ${folder.root}${find == null ? '' : ' find=$find'}${before == null ? '' : ' before'}');
    final gate = historyGate;
    if (gate != null) await gate.future;
    final err = historyError;
    if (err != null) throw err;
    if (find != null) return HistoryPage(found[find] ?? const []);
    if (before != null) return olderByRoot[folder.root] ?? const HistoryPage([]);
    return historyByRoot[folder.root] ?? const HistoryPage([]);
  }

  @override
  bool canSearchHistory(String computerId) => searchable;

  @override
  Future<String> openFolder(String computerId, String root) async {
    calls.add('openFolder $computerId $root');
    final err = openError;
    if (err != null) throw err;
    return openWs;
  }

  @override
  Future<List<DirEntry>?> listDir(String computerId, String path) async {
    calls.add('listDir $computerId $path');
    final d = dirs;
    if (d == null) return null;
    return d[path] ?? const [];
  }

  @override
  String? home(String computerId) => homeDir;

  @override
  void rememberFolder(String computerId, String root) => calls.add('remember $computerId $root');
}

/// The home data the fake providers serve; tests change it while running.
class HomeData {
  HomeData({required this.computers, required this.folders, required this.sessions});

  List<HomeComputer> computers;
  List<HomeFolder> folders;
  List<HomeSession> sessions;
}

final homeDataProvider = NotifierProvider<HomeDataNotifier, int>(HomeDataNotifier.new);

/// Revision counter: bump to make the data providers re-read [HomeData].
class HomeDataNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

const officeId = 'office';
const studioId = 'studio';

/// Two live-like computers: Office Mac (Wi-Fi, full) with main + win-1 open
/// and a closed recent folder; Studio (Tailscale, full) with one folder.
HomeData twoComputers() => HomeData(
  computers: const [
    HomeComputer(id: officeId, name: 'Office Mac', online: true, linkLabel: 'Wi-Fi'),
    HomeComputer(id: studioId, name: 'Studio', online: true, linkLabel: 'Tailscale'),
  ],
  folders: const [
    HomeFolder(computerId: officeId, root: '/Users/me/proj/main', name: 'main', ws: 'main', sessions: 3, needsYou: 1),
    HomeFolder(computerId: officeId, root: '/Users/me/proj/win-1', name: 'win-1', ws: 'win-1', sessions: 1),
    HomeFolder(computerId: officeId, root: '/Users/me/old', name: 'old', recent: true),
    HomeFolder(computerId: studioId, root: '/home/me/site', name: 'site', ws: 'win-1', sessions: 2, needsYou: 1),
  ],
  sessions: const [
    HomeSession(
      computerId: officeId,
      id: 'c1',
      title: 'Fix login',
      kind: SessionKind.agent,
      status: SessionStatus.needsYou,
      chat: true,
      root: '/Users/me/proj/main',
      ws: 'main',
      pending: PendingAsk(req: 'p1', tool: 'Bash', cmd: 'pnpm test'),
    ),
    HomeSession(
      computerId: officeId,
      id: 'c2',
      title: 'Wave build',
      kind: SessionKind.agent,
      status: SessionStatus.working,
      chat: true,
      root: '/Users/me/proj/main',
      ws: 'main',
      workflow: WorkflowProgress(name: 'dg-wave', current: 3, total: 7, elapsed: Duration(minutes: 62)),
    ),
    HomeSession(
      computerId: officeId,
      id: 't1',
      title: 'Terminal 1',
      kind: SessionKind.terminal,
      status: SessionStatus.idle,
      root: '/Users/me/proj/main',
      ws: 'main',
    ),
    HomeSession(
      computerId: officeId,
      id: 't2',
      title: 'build',
      kind: SessionKind.terminal,
      status: SessionStatus.working,
      root: '/Users/me/proj/win-1',
      ws: 'win-1',
    ),
    HomeSession(
      computerId: studioId,
      id: 'c3',
      title: 'Release',
      kind: SessionKind.agent,
      status: SessionStatus.needsYou,
      chat: true,
      root: '/home/me/site',
      ws: 'win-1',
      pending: PendingAsk(req: 'q1', question: 'Ship it?'),
    ),
    HomeSession(
      computerId: studioId,
      id: 't9',
      title: 'Terminal 9',
      kind: SessionKind.terminal,
      status: SessionStatus.working,
      root: '/home/me/site',
      ws: 'win-1',
    ),
  ],
);

/// Overrides serving [data] (live-like) and [port].
List<Override> homeOverrides(HomeData data, FakePort port, {PrefsStore? prefs}) => [
  phoneSessionsPortProvider.overrideWithValue(port),
  phoneHomeComputersProvider.overrideWith((ref) {
    ref.watch(homeDataProvider);
    return List.of(data.computers);
  }),
  phoneHomeFoldersProvider.overrideWith((ref) {
    ref.watch(homeDataProvider);
    return List.of(data.folders);
  }),
  phoneHomeSessionsProvider.overrideWith((ref) {
    ref.watch(homeDataProvider);
    return List.of(data.sessions);
  }),
  if (prefs != null) prefsStoreProvider.overrideWithValue(prefs),
];

/// The locations the screens went to (push / replace / go), newest last.
class NavLog {
  final List<String> pushed = [];
}

/// An app with P1 at `/`, P3c at `/resume` and a stand-in session page.
Future<NavLog> pumpHome(
  WidgetTester tester, {
  required HomeData data,
  required FakePort port,
  PrefsStore? prefs,
  String initial = '/',
  DateTime Function()? clock,
}) async {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final log = NavLog();
  final router = GoRouter(
    initialLocation: initial,
    routes: [
      GoRoute(path: '/', builder: (_, _) => P1Screen(clock: clock)),
      GoRoute(
        path: '/resume',
        builder: (_, s) => P3cScreen(
          folderId: s.uri.queryParameters['folder'] ?? '',
          computerId: s.uri.queryParameters['cid'],
          clock: clock,
        ),
      ),
      GoRoute(
        path: '/session/:cid/:sid',
        builder: (_, s) {
          log.pushed.add(s.uri.path);
          return Scaffold(body: Text('SESSION ${s.pathParameters['cid']} ${s.pathParameters['sid']}'));
        },
      ),
      GoRoute(path: '/settings', builder: (_, _) => const Scaffold(body: Text('SETTINGS'))),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: homeOverrides(data, port, prefs: prefs),
      child: MaterialApp.router(theme: buildPdTheme(), routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return log;
}

/// Bumps the fake data so the providers re-read it.
void bumpData(WidgetTester tester) {
  final container = ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
  container.read(homeDataProvider.notifier).bump();
}

HistoryEntry hist(String id, String title, {DateTime? m, String? rid, int? c, String? br, String? f, String p = ''}) =>
    HistoryEntry(id: id, title: title, modified: m, openId: rid, count: c, branch: br, firstPrompt: f, lastPrompt: p);

/// A card's where line ("Office Mac · main"; PdWhere draws it in parts).
Finder whereLine(String text) => find.byWidgetPredicate((w) => w is PdWhere && w.text == text);

/// [text] inside the open sheet.
Finder inSheet(String text) => find.descendant(of: find.byType(PdSheet), matching: find.text(text));
