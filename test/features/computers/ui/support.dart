// Fakes of the other Wave 1 units for the W1-D (pairing + computers UI)
// tests: a computer store (W1-B), the links (W1-C) and a pairing session
// (W1-A), plus a small app harness with a router that prints locations.
//
// Owner: W1-D.

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/di/di.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/features/computers/data/computer.dart';
import 'package:playdown_mobile/features/computers/data/computer_color.dart';
import 'package:playdown_mobile/features/computers/ui/wiring.dart';
import 'package:playdown_mobile/features/pairing/data/pairing.dart';

/// In-memory [ComputerStore] that records what it was asked.
class FakeStore implements ComputerStore {
  FakeStore([List<SavedComputer> computers = const [], Map<String, String> tokens = const {}])
    : _list = List.of(computers),
      tokens = Map.of(tokens);

  final List<SavedComputer> _list;
  final Map<String, String> tokens;
  final _ctl = StreamController<List<SavedComputer>>.broadcast();
  final List<String> forgotten = [];
  final List<(String, String?, bool?)> updates = [];

  @override
  List<SavedComputer> get all => List.unmodifiable(_list);

  @override
  Stream<List<SavedComputer>> changes() async* {
    yield all;
    yield* _ctl.stream;
  }

  void _emit() => _ctl.add(all);

  @override
  Future<void> add(SavedComputer c, String token) async {
    _list.removeWhere((o) => o.id == c.id || (o.name == c.name && o.addrs.any(c.addrs.contains)));
    _list.add(c);
    tokens[c.id] = token;
    _emit();
  }

  @override
  Future<String?> token(String id) async => tokens[id];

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
  }) async {
    updates.add((id, alias, keepConnected));
    final i = _list.indexWhere((c) => c.id == id);
    if (i < 0) return;
    final c = _list[i];
    final a = alias == null ? c.alias : (alias.trim().isEmpty ? null : alias.trim());
    _list[i] = SavedComputer(
      id: c.id,
      name: c.name,
      alias: a,
      color: color ?? c.color,
      addrs: addrs ?? c.addrs,
      access: access ?? c.access,
      added: c.added,
      keepConnected: keepConnected ?? c.keepConnected,
      wifiToo: wifiToo ?? c.wifiToo,
      lastOnline: lastOnline ?? c.lastOnline,
      lastAddr: lastAddr ?? c.lastAddr,
      version: version ?? c.version,
      proto: proto ?? c.proto,
    );
    _emit();
  }

  @override
  Future<void> setMembers(String master, List<Member> members) async {}

  @override
  Future<void> forget(String id) async {
    forgotten.add(id);
    _list.removeWhere((c) => c.id == id);
    tokens.remove(id);
    _emit();
  }
}

/// Scriptable [ComputerLinks].
class FakeLinks implements ComputerLinks {
  final Map<String, LinkStatus> _status = {};
  final Map<String, StreamController<LinkStatus>> _ctl = {};
  final List<String> retried = [];
  final List<String> removed = [];
  final List<(String, String, Map<String, Object?>)> rpcs = [];

  /// Answers `rpc`; default: `{ws: 'win-3', existing: false}`.
  Future<Object?> Function(String id, String cmd, Map<String, Object?> args)? onRpc;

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
  void retry(String id) => retried.add(id);

  @override
  Future<Object?> rpc(String id, String cmd, Map<String, Object?> args, {Duration timeout = const Duration(seconds: 30)}) {
    rpcs.add((id, cmd, args));
    final f = onRpc;
    if (f != null) return f(id, cmd, args);
    return Future.value(<String, Object?>{'ws': 'win-3', 'existing': false});
  }

  @override
  void remove(String id) => removed.add(id);
}

/// A [PairSession] driven by the test.
class FakeSession implements PairSession {
  final _progress = StreamController<PairProgress>.broadcast();
  final _result = Completer<PairResult>();
  int cancels = 0;

  void reaching(List<String> addrs) => _progress.add(PairReaching(addrs));

  void waiting({String confirm = '129724', String addr = '10.0.2.2:7499', String kind = 'lan', String name = 'Mac mini'}) =>
      _progress.add(PairWaiting(confirm: confirm, addr: addr, kind: kind, computerName: name));

  void succeed(PairResult r) {
    if (!_result.isCompleted) _result.complete(r);
  }

  void fail(String code) {
    if (!_result.isCompleted) _result.completeError(PairError(code));
  }

  @override
  Stream<PairProgress> get progress => _progress.stream;

  @override
  Future<PairResult> get result => _result.future;

  @override
  void cancel() {
    cancels++;
    fail(PairError.userCancelled);
  }
}

/// Records the starts and hands out [FakeSession]s.
class FakeStarter {
  final List<({List<String> addrs, String code, String deviceName, String platform})> starts = [];
  final List<FakeSession> sessions = [];

  FakeSession get last => sessions.last;

  PairSession call({
    required List<String> addrs,
    required String code,
    required String deviceName,
    required String platform,
  }) {
    starts.add((addrs: addrs, code: code, deviceName: deviceName, platform: platform));
    final s = FakeSession();
    sessions.add(s);
    return s;
  }
}

PairResult pairResult({
  String deviceId = 'dev-1',
  String name = 'Mac mini',
  String access = 'full',
  String addr = '10.0.2.2:7499',
  String kind = 'lan',
}) => PairResult(
  token: 'secret-token',
  access: access,
  deviceId: deviceId,
  computerName: name,
  addr: addr,
  kind: kind,
  addrs: [SavedAddr(addr: addr, kind: kind)],
  version: '0.7.0',
  proto: 3,
);

SavedComputer saved({
  String id = 'mb',
  String name = 'MacBook Kerja',
  String? alias,
  String access = 'full',
  List<SavedAddr> addrs = const [SavedAddr(addr: '100.88.14.7:7423', kind: 'tailscale'), SavedAddr(addr: '192.168.1.20:7423', kind: 'lan')],
  bool keepConnected = true,
  DateTime? lastOnline,
  String? lastAddr,
  String? version,
}) => SavedComputer(
  id: id,
  name: name,
  alias: alias,
  addrs: addrs,
  access: access,
  added: DateTime(2026, 12, 25, 9),
  keepConnected: keepConnected,
  lastOnline: lastOnline,
  lastAddr: lastAddr,
  version: version,
);

LinkStatus up({
  String addr = '100.88.14.7:7423',
  String? kind = 'tailscale',
  bool viewOnly = false,
  String version = '0.7.0',
  List<Map<String, dynamic>> sessions = const [],
  List<Workspace> workspaces = const [],
}) => LinkStatus(
  state: LinkState.up,
  proto: 3,
  viewOnly: viewOnly,
  version: version,
  addr: addr,
  kind: kind,
  sessions: sessions,
  workspaces: workspaces,
);

Workspace ws(String id, String root, {int sessions = 0, int blocked = 0}) => Workspace(
  ws: id,
  root: root,
  name: root.split('/').last,
  open: true,
  sessions: sessions,
  blocked: blocked,
);

/// Overrides that turn the live data on with the given fakes.
List<Setup> liveOverrides(FakeStore store, FakeLinks links, {Unpairer? unpair}) => [
  put(ComputerStoreSeam(store)),
  put<ComputerLinks>(links),
  put(Unpair(unpair ?? (c, t) async => true)),
];

/// Router whose other routes print their location; [screens] maps paths.
GoRouter testRouter(String initial, Map<String, Widget Function(GoRouterState s)> screens) => GoRouter(
  initialLocation: initial,
  routes: [
    for (final e in screens.entries) GoRoute(path: e.key, builder: (_, s) => e.value(s)),
    GoRoute(
      path: '/:a',
      builder: (_, s) => Scaffold(body: Center(child: Text('at ${s.uri}'))),
      routes: [
        GoRoute(
          path: ':b',
          builder: (_, s) => Scaffold(body: Center(child: Text('at ${s.uri}'))),
          routes: [GoRoute(path: ':c', builder: (_, s) => Scaffold(body: Center(child: Text('at ${s.uri}'))))],
        ),
      ],
    ),
  ],
);

Future<void> pumpRouter(
  WidgetTester tester,
  GoRouter router, {
  List<Setup> overrides = const [],
  Size size = const Size(344, 744),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    AppScope(
      setups: overrides,
      child: MaterialApp.router(theme: buildPdTheme(), routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}
