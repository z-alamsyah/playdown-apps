// Fakes for the W2-C (session screen) tests: the saved computers (W1-B
// store behind W1-D's seam), the computers' links (W1-D's ComputerLinks
// port), the session actions (the computer side) and a router harness.
//
// Owner: W2-C (session screen).

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/di/di.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/features/computers/data/computer.dart';
import 'package:playdown_mobile/features/computers/data/computer_color.dart';
import 'package:playdown_mobile/features/computers/ui/wiring.dart';
import 'package:playdown_mobile/features/session/data/cubits.dart';
import 'package:playdown_mobile/features/session/data/session_actions.dart';
import 'package:playdown_mobile/features/session/data/session_shell.dart';

SavedComputer savedComputer(String id, String name, {String access = 'full', String? alias}) => SavedComputer(
  id: id,
  name: name,
  alias: alias,
  addrs: const [SavedAddr(addr: '10.0.2.2:7499', kind: 'lan')],
  access: access,
  added: DateTime(2026, 12, 25),
);

/// A minimal in-memory [ComputerStore].
class MemStore implements ComputerStore {
  MemStore(List<SavedComputer> list) : _list = List.of(list);

  final List<SavedComputer> _list;
  final _ctl = StreamController<List<SavedComputer>>.broadcast();

  @override
  List<SavedComputer> get all => List.unmodifiable(_list);

  @override
  Stream<List<SavedComputer>> changes() async* {
    yield all;
    yield* _ctl.stream;
  }

  @override
  Future<void> add(SavedComputer c, String token) async {
    _list.add(c);
    _ctl.add(all);
  }

  @override
  Future<String?> token(String id) async => 'tok';

  @override
  Future<void> update(
    String id, {
    String? alias,
    ComputerColor? color,
    String? access,
    bool? keepConnected,
    bool? wifiToo,
    DateTime? lastOnline,
    String? lastAddr,
    String? version,
    int? proto,
    List<SavedAddr>? addrs,
    String? node,
  }) async {}

  @override
  Future<void> setMembers(String master, List<Member> members) async {}

  @override
  Future<void> forget(String id) async {
    _list.removeWhere((c) => c.id == id);
    _ctl.add(all);
  }
}

/// Scriptable [ComputerLinks].
class FakeLinks implements ComputerLinks {
  final Map<String, LinkStatus> _status = {};
  final Map<String, StreamController<LinkStatus>> _ctl = {};

  StreamController<LinkStatus> _c(String id) => _ctl.putIfAbsent(id, StreamController<LinkStatus>.broadcast);

  void set(String id, LinkStatus s) {
    _status[id] = s;
    _c(id).add(s);
  }

  @override
  LinkStatus status(String id) => _status[id] ?? const LinkStatus();

  @override
  Stream<LinkStatus> changes(String id) => _c(id).stream;

  @override
  void retry(String id) {}

  @override
  Future<Object?> rpc(String id, String cmd, Map<String, Object?> args, {Duration timeout = const Duration(seconds: 30)}) =>
      Future.value(null);

  @override
  void remove(String id) {}
}

Map<String, Object?> row(String id, {String label = '', String? title, String? custom, String status = 'idle', bool chat = false, String ws = 'main'}) => {
  'id': id,
  'label': label,
  'title': ?title,
  'custom': ?custom,
  'status': status,
  if (chat) 'kind': 'claude-ui',
  'ws': ws,
};

Workspace workspace(String ws, String root) =>
    Workspace(ws: ws, root: root, name: root.split('/').last, open: true, sessions: 0, blocked: 0);

LinkStatus up({List<Map<String, Object?>> sessions = const [], List<Workspace> workspaces = const [], bool viewOnly = false}) =>
    LinkStatus(state: LinkState.up, proto: 4, viewOnly: viewOnly, sessions: sessions, workspaces: workspaces);

LinkStatus down({List<Map<String, Object?>> sessions = const [], List<Workspace> workspaces = const []}) =>
    LinkStatus(state: LinkState.down, sessions: sessions, workspaces: workspaces);

/// Records what the session screen asked the computer.
class FakeActions implements ShellActions {
  final List<String> log = [];

  @override
  bool rename(SessionKey key, String name) {
    log.add('rename $key "$name"');
    return true;
  }

  @override
  bool stop(SessionKey key, ShellKind kind) {
    log.add('stop $key ${kind.name}');
    return true;
  }

  @override
  bool close(SessionKey key) {
    log.add('close $key');
    return true;
  }
}

/// Overrides that make the computer screens and the session cubits live
/// on [store] + [links].
/// [playdownClosed]: computers where Playdown is not running (S-C4; the
/// sessions index's signal, faked here).
List<Setup> liveSessionOverrides(MemStore store, FakeLinks links, {Set<String> playdownClosed = const {}}) => [
  put(ComputerStoreSeam(store)),
  put<ComputerLinks>(links),
  stubWith<PlaydownClosedCubit>((deps, id) => playdownClosed.contains(id)),
];

/// An app with a router: `/` (home), `/session/:cid/:sid` built by [session],
/// `/session/:cid/:sid/meters` and `/computers/:cid` (both print their path).
class Harness {
  Harness(this.session, {String initial = '/'}) {
    router = GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(path: '/', builder: (_, _) => const _Page('home')),
        GoRoute(
          path: '/session/:cid/:sid',
          builder: (_, s) => session(s.pathParameters['cid']!, s.pathParameters['sid']!),
          routes: [GoRoute(path: 'meters', builder: (_, s) => _Page('meters ${s.pathParameters['cid']}/${s.pathParameters['sid']}'))],
        ),
        GoRoute(path: '/computers/:cid', builder: (_, s) => _Page('computer ${s.pathParameters['cid']}')),
      ],
    );
  }

  final Widget Function(String cid, String sid) session;
  late final GoRouter router;

  String get location => router.routerDelegate.currentConfiguration.uri.toString();

  Widget app(List<Setup> overrides) => AppScope(
    setups: overrides,
    child: MaterialApp.router(theme: buildPdTheme(), routerConfig: router, debugShowCheckedModeBanner: false),
  );
}

class _Page extends StatelessWidget {
  const _Page(this.name);

  final String name;

  @override
  Widget build(BuildContext context) => Scaffold(body: Center(child: Text('page $name')));
}
