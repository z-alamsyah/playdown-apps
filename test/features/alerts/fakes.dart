// Test doubles for the alerts: a link that behaves like PdLink as far as the
// alert center can see (status first, then the event to the handlers;
// status changes delivered asynchronously), and a poster that records.

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/data/sync/models.dart' show Json;
import 'package:playdown_mobile/features/alerts/alerts.dart';
import 'package:playdown_mobile/features/sessions/data/link_port.dart';

class FakeLink implements SessionLink {
  LinkStatus _status = const LinkStatus();
  final _ctl = StreamController<LinkStatus>.broadcast();
  final Map<String, Set<void Function(Json)>> _h = {};
  final List<Json> sent = [];

  /// Called after every op sent (the fake desktop's reaction).
  void Function(Json op)? onSend;

  @override
  LinkStatus get status => _status;

  @override
  Stream<LinkStatus> get statusChanges => _ctl.stream;

  set status(LinkStatus s) {
    _status = s;
    _ctl.add(s);
  }

  @override
  bool send(Json obj) {
    if (!_status.online) return false;
    final op = jsonDecode(jsonEncode(obj)) as Json;
    sent.add(op);
    onSend?.call(op);
    return true;
  }

  @override
  void Function() on(String ev, void Function(Json ev) fn) {
    final s = _h.putIfAbsent(ev, () => {});
    s.add(fn);
    return () => s.remove(fn);
  }

  int handlers(String ev) => _h[ev]?.length ?? 0;

  @override
  Future<Object?> rpc(String cmd, Json args, {Duration timeout = const Duration(seconds: 30)}) async =>
      throw LinkError('$cmd: not available remotely');

  void deliver(Json ev) {
    final e = jsonDecode(jsonEncode(ev)) as Json;
    for (final fn in List.of(_h[e['ev']] ?? const <void Function(Json)>{})) {
      fn(e);
    }
  }

  void up({bool viewOnly = false}) {
    status = _status.copyWith(state: LinkState.up, viewOnly: viewOnly);
    deliver({'ev': 'open'});
    deliver({'ev': 'hello', 'proto': 5, 'view_only': viewOnly});
  }

  void down() {
    status = _status.copyWith(state: LinkState.down);
    deliver({'ev': 'close'});
  }

  void sessions(List<Json> rows) {
    status = _status.copyWith(sessions: List.unmodifiable(rows));
    deliver({'ev': 'sessions', 'sessions': rows});
  }

  void workspaces(List<Json> rows) {
    status = _status.copyWith(workspaces: [for (final r in rows) Workspace.fromJson(r)]);
    deliver({'ev': 'workspaces', 'workspaces': rows});
  }

  List<Json> ops(String op) => [for (final s in sent) if (s['op'] == op) s];

  Future<void> close() => _ctl.close();
}

class RecordingPoster implements AlertPoster {
  final List<AlertPost> posts = [];
  final List<String> cancels = [];

  @override
  Future<void> post(AlertPost p) async => posts.add(p);

  @override
  Future<void> cancel(String key) async => cancels.add(key);
}

/// Lets queued stream events and futures run (inside testWidgets: by
/// pumping, since its fake clock holds zero-length timers).
Future<void> settle([WidgetTester? t]) async {
  for (var i = 0; i < 8; i++) {
    if (t != null) {
      await t.pump();
    } else {
      await Future<void>.delayed(Duration.zero);
    }
  }
}

/// A row of `sessions`.
Json row(String id, String status, {String ws = 'win-1', String? label, String? custom, bool chat = false, Json? pv}) => {
  'id': id,
  'label': label ?? (chat ? 'Claude' : 'Terminal ${id.substring(1)}'),
  'custom': ?custom,
  'status': status,
  if (chat) 'kind': 'claude-ui',
  'ws': ws,
  'pv': ?pv,
};

/// A row of `workspaces`.
Json wsRow(String ws, String root) => {'ws': ws, 'root': root, 'name': root.split('/').last, 'open': true};
