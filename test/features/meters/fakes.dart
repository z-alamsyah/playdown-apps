// Test doubles for the meters: a computer's link (rpc answers by command,
// online flag) and a clock moved by hand.

import 'dart:async';

import 'package:playdown_mobile/data/link/link.dart' show LinkError;
import 'package:playdown_mobile/data/sync/clock.dart';
import 'package:playdown_mobile/features/meters/data/meter_engine.dart';

typedef Answer = Object? Function(Map<String, Object?> args);

class RpcCall {
  RpcCall(this.computer, this.cmd, this.args);

  final String computer;
  final String cmd;
  final Map<String, Object?> args;

  @override
  String toString() => '$computer:$cmd $args';
}

/// Answers each command with [answers][cmd] (a value, or a function of the
/// args; throw a [LinkError] to fail). Unknown commands fail like an older
/// desktop: `not available remotely: CMD`.
class FakeMeterPort implements MeterPort {
  FakeMeterPort({Map<String, Answer>? answers, this.isOnline = true, this.terminals = const []})
    : answers = answers ?? {};

  final Map<String, Answer> answers;
  bool isOnline;
  bool isPlaydownClosed = false;

  /// Computers that are offline whatever [isOnline] says.
  final Set<String> away = {};
  List<String> terminals;
  final List<RpcCall> calls = [];
  final _online = StreamController<bool>.broadcast(sync: true);
  final _closed = StreamController<bool>.broadcast(sync: true);

  /// Hold the answers of these commands until [release] is called.
  final Set<String> hold = {};
  final List<(Completer<Object?>, Object? Function())> _held = [];

  void setOnline(bool v) {
    isOnline = v;
    _online.add(v);
  }

  /// The link's index: Playdown quit (true) or started again (false).
  void setPlaydownClosed(bool v) {
    isPlaydownClosed = v;
    _closed.add(v);
  }

  int count(String cmd) => calls.where((c) => c.cmd == cmd).length;

  List<RpcCall> of(String cmd) => calls.where((c) => c.cmd == cmd).toList();

  void release() {
    final l = [..._held];
    _held.clear();
    for (final (c, f) in l) {
      try {
        c.complete(f());
      } catch (e) {
        c.completeError(e);
      }
    }
  }

  @override
  bool online(String computer) => isOnline && !away.contains(computer);

  @override
  Stream<bool> onlineChanges(String computer) => _online.stream;

  @override
  bool playdownClosed(String computer) => isPlaydownClosed;

  @override
  Stream<bool> playdownClosedChanges(String computer) => _closed.stream;

  @override
  List<String> terminalIds(String computer) => terminals;

  @override
  Future<Object?> rpc(String computer, String cmd, Map<String, Object?> args, {Duration timeout = const Duration(seconds: 30)}) {
    calls.add(RpcCall(computer, cmd, args));
    Object? answer() {
      final a = answers[cmd];
      if (a == null) throw LinkError('not available remotely: $cmd');
      return a(args);
    }

    if (hold.contains(cmd)) {
      final c = Completer<Object?>();
      _held.add((c, answer));
      return c.future;
    }
    try {
      return Future.value(answer());
    } catch (e) {
      return Future.error(e);
    }
  }
}

class _FakeTimer implements Timer {
  _FakeTimer(this.clock, this.due, this.fn, {this.period});

  final FakeMeterClock clock;
  DateTime due;
  final void Function() fn;
  final Duration? period;
  bool _active = true;
  int _tick = 0;

  @override
  bool get isActive => _active;

  @override
  int get tick => _tick;

  @override
  void cancel() => _active = false;
}

/// A [SyncClock] whose time moves only with [advance].
class FakeMeterClock extends SyncClock {
  FakeMeterClock([DateTime? start]) : _now = start ?? DateTime(2026, 12, 25, 14);

  DateTime _now;
  final List<_FakeTimer> _timers = [];

  @override
  DateTime now() => _now;

  @override
  Timer timer(Duration d, void Function() fn) {
    final t = _FakeTimer(this, _now.add(d), fn);
    _timers.add(t);
    return t;
  }

  @override
  Timer periodic(Duration d, void Function() fn) {
    final t = _FakeTimer(this, _now.add(d), fn, period: d);
    _timers.add(t);
    return t;
  }

  int get active => _timers.where((t) => t.isActive).length;

  /// Moves time on, firing each timer that falls due, in order; lets the
  /// microtasks of each run (rpc answers) settle.
  Future<void> advance(Duration d) async {
    final end = _now.add(d);
    while (true) {
      final due = _timers.where((t) => t.isActive && !t.due.isAfter(end)).toList()
        ..sort((a, b) => a.due.compareTo(b.due));
      if (due.isEmpty) break;
      final t = due.first;
      _now = t.due;
      t._tick++;
      if (t.period != null) {
        t.due = t.due.add(t.period!);
      } else {
        t._active = false;
      }
      t.fn();
      await settle();
    }
    _now = end;
    await settle();
  }
}

/// Lets pending futures and microtasks run.
Future<void> settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}
