// Test support for the W2-D tablet tests (T1 / T2 / T3 live, shell): a
// fake sessions-data link, snapshot builders and an app pump with the
// sessions data in live mode (a fixed snapshot the test replaces).
// Owner: W2-D.

import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:playdown_mobile/app/app.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/di/di.dart';
import 'package:playdown_mobile/data/cubits.dart' show ChatSyncHub;
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/data/sync/chat_sync.dart';
import 'package:playdown_mobile/data/sync/store.dart';
import 'package:playdown_mobile/features/computers/data/cubits.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/sessions/data/sessions.dart';

import '../../data/support.dart';

/// A computer link for the sessions data: records what is sent, delivers
/// events.
class FakeSessionLink implements SessionLink {
  FakeSessionLink({this.online = true});

  bool online;
  final List<Map<String, dynamic>> sent = [];
  final Map<String, Set<void Function(Map<String, dynamic>)>> _h = {};
  final _status = StreamController<LinkStatus>.broadcast();

  @override
  LinkStatus get status => LinkStatus(state: online ? LinkState.up : LinkState.down);

  @override
  Stream<LinkStatus> get statusChanges => _status.stream;

  @override
  bool send(Map<String, dynamic> obj) {
    if (!online) return false;
    sent.add(jsonDecode(jsonEncode(obj)) as Map<String, dynamic>);
    return true;
  }

  @override
  void Function() on(String ev, void Function(Map<String, dynamic> ev) fn) {
    final s = _h.putIfAbsent(ev, () => {});
    s.add(fn);
    return () => s.remove(fn);
  }

  void deliver(Map<String, dynamic> ev) {
    for (final fn in List.of(_h[ev['ev']] ?? const <void Function(Map<String, dynamic>)>{})) {
      fn(ev);
    }
  }

  @override
  Future<Object?> rpc(String cmd, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 30)}) async =>
      null;

  /// The last op named [op].
  Map<String, dynamic>? last(String op) {
    for (final m in sent.reversed) {
      if (m['op'] == op) return m;
    }
    return null;
  }
}

const officeRoot = '/Users/me/work/web';
const apiRoot = '/Users/me/work/api';
const studioRoot = '/home/me/oss/tool';

LiveSession session(
  String id,
  String name, {
  String computer = 'office',
  String computerName = 'Office Mac',
  String status = 'idle',
  bool chat = false,
  bool agent = false,
  String ws = 'win-1',
  String? root = officeRoot,
  String? folder,
}) => LiveSession(
  key: SessionKey(computer, id),
  label: name,
  rawStatus: status,
  chat: chat,
  agent: agent,
  ws: ws,
  computerName: computerName,
  root: root,
  folderName: folder ?? (root == null ? '' : folderNameOf(root)),
  folderPath: root == null ? null : homeRewrite(root),
);

LiveFolder folder(
  String root, {
  String computer = 'office',
  String computerName = 'Office Mac',
  String ws = 'win-1',
  int blocked = 0,
  int sessions = 0,
  bool cached = false,
}) => LiveFolder(
  key: FolderKey(computer, root),
  ws: ws,
  name: folderNameOf(root),
  path: homeRewrite(root),
  computerName: computerName,
  blocked: blocked,
  sessions: sessions,
  cached: cached,
);

/// Two computers: Office Mac (web: t1 terminal working, c1 chat needs you,
/// t2 terminal idle; api: c2 chat working) and Studio (tool: s1 terminal
/// needs you).
SessionsSnapshot twoComputers({bool officeViewOnly = false, bool studioOnline = true, bool? officePlaydown = true}) =>
    SessionsSnapshot(
      computers: [
        ComputerSessions(
          id: 'office',
          name: 'Office Mac',
          state: LinkState.up,
          kind: 'lan',
          viewOnly: officeViewOnly,
          playdown: officePlaydown,
          sessions: officePlaydown == false
              ? const []
              : [
                  session('t1', 'Terminal 1', status: 'working'),
                  session('c1', 'Fix login', status: 'blocked', chat: true),
                  session('t2', 'build', status: 'idle'),
                  session('c2', 'API docs', status: 'working', chat: true, ws: 'win-2', root: apiRoot),
                ],
          folders: [
            folder(officeRoot, blocked: 1, sessions: 3, cached: officePlaydown == false),
            folder(apiRoot, ws: 'win-2', sessions: 1, cached: officePlaydown == false),
          ],
        ),
        ComputerSessions(
          id: 'studio',
          name: 'Studio',
          state: studioOnline ? LinkState.up : LinkState.down,
          kind: 'tailscale',
          playdown: studioOnline ? true : null,
          sessions: studioOnline
              ? [
                  session('s1', 'deploy', computer: 'studio', computerName: 'Studio', status: 'blocked', ws: 'w-a', root: studioRoot),
                ]
              : const [],
          folders: [
            folder(studioRoot, computer: 'studio', computerName: 'Studio', ws: 'w-a', blocked: studioOnline ? 1 : 0, cached: !studioOnline),
          ],
          foldersCached: !studioOnline,
        ),
      ],
    );

Future<ChatStore> _noStore() => Future<ChatStore>.error(StateError('no store in this test'))..ignore();

/// Overrides that put the sessions data in live mode on [snapshot].
List<Setup> liveOverrides(
  SessionsSnapshot snapshot, {
  Map<String, FakeSessionLink> links = const {},
  PrefsStore? prefs,
  Future<HistoryPage> Function(HistoryQuery q)? history,
}) {
  final fallback = FakeSessionLink();
  return [
    put(SessionsLive(true)),
    put<ComputerStore>(JsonComputerStore.memory()),
    make<SessionsSnapshotCubit>((deps) => SessionsSnapshotCubit(deps, snapshot)),
    put(SessionLinkOf((cid) => links[cid] ?? fallback)),
    if (prefs != null) put<PrefsStore>(prefs),
    if (history != null) stubWith<SessionHistoryCubit>((deps, q) => history(q! as HistoryQuery)),
    make<ChatSyncHub>((deps) {
      final hub = ChatSyncHub(store: _noStore(), linkOf: (_) => FakeLink(), clock: FakeClock());
      deps.onClose(hub.dispose);
      return hub;
    }),
  ];
}

const tabletSize = Size(1180, 720);

/// Pumps the whole app (real router) at [location] on a tablet.
Future<void> pumpTabletApp(WidgetTester t, String location, List<Setup> overrides, {Size size = tabletSize}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(AppScope(setups: overrides, child: PlaydownApp(initialLocation: location)));
  await t.pumpAndSettle();
}

/// The router's current location.
String locationOf(WidgetTester t) {
  final ctx = t.element(find.byType(Navigator).first);
  return GoRouter.of(ctx).routerDelegate.currentConfiguration.uri.toString();
}

/// The router of the pumped app.
GoRouter routerOf(WidgetTester t) => GoRouter.of(t.element(find.byType(Navigator).first));

/// The container of the pumped app.
Deps containerOf(WidgetTester t) => t.element(find.byType(PlaydownApp)).deps;

/// Replaces the live snapshot.
Future<void> setSnapshot(WidgetTester t, SessionsSnapshot s) async {
  containerOf(t).read<SessionsSnapshotCubit>().set(s);
  await t.pumpAndSettle();
}
