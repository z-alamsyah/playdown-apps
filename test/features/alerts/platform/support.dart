// Test doubles for W6-B: a hand-moved clock and a scriptable SessionLink.

import 'dart:async';
import 'dart:convert';

import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/data/sync/clock.dart';
import 'package:playdown_mobile/data/sync/models.dart' show Json;
import 'package:playdown_mobile/features/sessions/data/link_port.dart';

class TestTimer implements Timer {
  TestTimer(this.due, this.fn);

  final DateTime due;
  final void Function() fn;
  bool _active = true;

  @override
  void cancel() => _active = false;

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;
}

class TestClock extends SyncClock {
  DateTime _now = DateTime(2026, 12, 25, 10);
  final List<TestTimer> timers = [];

  @override
  DateTime now() => _now;

  @override
  Timer timer(Duration d, void Function() fn) {
    final t = TestTimer(_now.add(d), fn);
    timers.add(t);
    return t;
  }

  /// Moves time on, firing the timers that fall due, in order.
  void advance(Duration d) {
    final end = _now.add(d);
    while (true) {
      final due = timers.where((t) => t.isActive && !t.due.isAfter(end)).toList()
        ..sort((a, b) => a.due.compareTo(b.due));
      if (due.isEmpty) break;
      final t = due.first;
      _now = t.due;
      t._active = false;
      t.fn();
    }
    _now = end;
    timers.removeWhere((t) => !t.isActive);
  }
}

class TestLink implements SessionLink {
  TestLink([LinkStatus? s]) : _status = s ?? const LinkStatus();

  LinkStatus _status;
  final _ctl = StreamController<LinkStatus>.broadcast(sync: true);
  final List<Json> sent = [];

  @override
  LinkStatus get status => _status;

  @override
  Stream<LinkStatus> get statusChanges => _ctl.stream;

  /// A new status, told to listeners.
  void set(LinkStatus s) {
    _status = s;
    _ctl.add(s);
  }

  @override
  bool send(Json obj) {
    if (!_status.online) return false;
    sent.add(jsonDecode(jsonEncode(obj)) as Json);
    return true;
  }

  @override
  void Function() on(String ev, void Function(Json ev) fn) => () {};

  @override
  Future<Object?> rpc(String cmd, Json args, {Duration timeout = const Duration(seconds: 30)}) async => null;

  bool get hasListeners => _ctl.hasListener;
}

/// An up link listing [sessions].
LinkStatus up({List<Json> sessions = const [], List<Workspace> workspaces = const [], bool viewOnly = false, Json? hello}) =>
    LinkStatus(state: LinkState.up, sessions: sessions, workspaces: workspaces, viewOnly: viewOnly, hello: hello);

const connecting = LinkStatus(state: LinkState.connecting);
const down = LinkStatus(state: LinkState.down);

Json row(String id, String status, {Json? pv, String ws = 'main'}) => {
  'id': id,
  'label': id,
  'status': status,
  'ws': ws,
  'pv': ?pv,
};

Workspace ws(String ws, String root, String name) =>
    Workspace(ws: ws, root: root, name: name, open: true, sessions: 1, blocked: 0);
