// Test doubles for the sessions data: a link that behaves like PdLink as
// far as the sessions data can see (status first, then the event to the
// handlers; status changes delivered asynchronously).

import 'dart:async';
import 'dart:convert';

import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/data/sync/models.dart' show Json;
import 'package:playdown_mobile/features/sessions/data/link_port.dart';

class FakeSessionLink implements SessionLink {
  FakeSessionLink();

  LinkStatus _status = const LinkStatus();
  final _ctl = StreamController<LinkStatus>.broadcast();
  final Map<String, Set<void Function(Json)>> _h = {};
  final List<Json> sent = [];
  final List<(String, Json)> rpcs = [];

  /// Answers an rpc (throw a LinkError to fail it).
  Future<Object?> Function(String cmd, Json args)? onRpc;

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
  Future<Object?> rpc(String cmd, Json args, {Duration timeout = const Duration(seconds: 30)}) async {
    rpcs.add((cmd, args));
    if (!_status.online) throw const LinkError('not connected to the computer');
    final f = onRpc;
    if (f == null) throw LinkError('$cmd: not available remotely');
    return f(cmd, args);
  }

  /// An event from the computer (through JSON, as on the wire).
  void deliver(Json ev) {
    final e = jsonDecode(jsonEncode(ev)) as Json;
    for (final fn in List.of(_h[e['ev']] ?? const <void Function(Json)>{})) {
      fn(e);
    }
  }

  // ---- PdLink-like helpers ----

  void up({bool viewOnly = false, String kind = 'lan', Json? hello}) {
    status = _status.copyWith(state: LinkState.up, viewOnly: viewOnly, kind: kind, addr: '10.0.2.2:7499');
    deliver({'ev': 'open'});
    if (hello != null) deliver({'ev': 'hello', ...hello});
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

/// Lets queued stream events run.
Future<void> settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// A row of `sessions`.
Json row(String id, String status, String ws, {String? label, String? title, String? custom, bool chat = false, Json extra = const {}}) => {
  'id': id,
  'label': label ?? (chat ? 'Claude' : 'Terminal ${id.substring(1)}'),
  'title': ?title,
  'custom': ?custom,
  'status': status,
  if (chat) 'kind': 'claude-ui',
  'ws': ws,
  ...extra,
};

/// A row of `workspaces`.
Json wsRow(String ws, String root, {int sessions = 0, int blocked = 0, String? branch}) => {
  'ws': ws,
  'root': root,
  'name': root.split('/').last,
  'open': true,
  'sessions': sessions,
  'blocked': blocked,
  'branch': ?branch,
};
