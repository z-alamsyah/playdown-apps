// Test doubles for the background policy (W6-C): a hand-moved clock, a fake
// companion socket opener and a fake foreground service. Self-contained so
// the folder can move to test/features/background/ as it is.

import 'dart:async';
import 'dart:convert';

import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/data/sync/clock.dart';
import 'package:playdown_mobile/features/background/background_service.dart';
import 'package:playdown_mobile/features/computers/data/computer.dart';

class FakeTimer implements Timer {
  FakeTimer(this.due, this.fn, {this.period});

  DateTime due;
  final void Function() fn;
  final Duration? period;
  bool _active = true;
  int _tick = 0;

  @override
  void cancel() => _active = false;

  @override
  bool get isActive => _active;

  @override
  int get tick => _tick;
}

class FakeClock extends SyncClock {
  FakeClock([DateTime? start]) : _now = start ?? DateTime(2026, 12, 25, 9);

  DateTime _now;
  final List<FakeTimer> timers = [];

  @override
  DateTime now() => _now;

  @override
  Timer timer(Duration d, void Function() fn) {
    final t = FakeTimer(_now.add(d), fn);
    timers.add(t);
    return t;
  }

  @override
  Timer periodic(Duration d, void Function() fn) {
    final t = FakeTimer(_now.add(d), fn, period: d);
    timers.add(t);
    return t;
  }

  /// Moves time on, firing every timer that falls due, in order.
  void advance(Duration d) {
    final end = _now.add(d);
    while (true) {
      final due = timers.where((t) => t.isActive && !t.due.isAfter(end)).toList()..sort((a, b) => a.due.compareTo(b.due));
      if (due.isEmpty) break;
      final t = due.first;
      _now = t.due;
      if (t.period != null) {
        t.due = t.due.add(t.period!);
        t._tick++;
      } else {
        t._active = false;
      }
      t.fn();
    }
    _now = end;
    timers.removeWhere((t) => !t.isActive);
  }
}

class FakeSock implements LinkSocket {
  FakeSock(this.computer, this.onText, this.onClosed);

  /// The device token the socket was opened with (one per computer here).
  final String computer;
  final void Function(String) onText;
  final void Function() onClosed;
  final List<String> sent = [];
  bool closed = false;

  /// Answer every ping with a pong (a healthy companion).
  bool autoPong = true;

  @override
  void send(String text) {
    sent.add(text);
    if (autoPong && !closed && text.contains('"ping"')) say({'ev': 'pong'});
  }

  @override
  void close() => closed = true;

  void say(Map<String, Object?> ev) => onText(jsonEncode(ev));

  int get pings => sent.where((s) => s.contains('"ping"')).length;
}

/// Opens sockets at once (or, per computer, refuses with 401 / fails / waits
/// for [release]).
class FakeServer {
  final List<FakeSock> socks = [];
  final Set<String> revoked = {};
  final Set<String> dead = {};
  final Map<String, Completer<void>> hold = {};
  int attempts = 0;
  Map<String, Object?>? greeting;

  Future<LinkSocket> open(
    LinkTarget t,
    LinkAddr a, {
    required Duration timeout,
    required void Function(String) onText,
    required void Function() onClosed,
  }) async {
    attempts++;
    final key = t.token;
    final h = hold[key];
    if (h != null) await h.future;
    if (revoked.contains(key)) throw const LinkRevoked();
    if (dead.contains(key)) throw const LinkError('could not connect');
    final s = FakeSock(key, onText, onClosed);
    socks.add(s);
    // A real computer's hello can be here before the socket is handed over.
    final hello = greeting;
    if (hello != null) s.say(hello);
    return s;
  }

  /// The newest socket of [computer] (opened with token [computer]).
  FakeSock? of(String computer) {
    for (final s in socks.reversed) {
      if (s.computer == computer) return s;
    }
    return null;
  }

  int opened(String computer) => socks.where((s) => s.computer == computer).length;
}

/// Records every call; answers [answer] (false = Android refused).
class FakeService implements BackgroundService {
  final List<(bool, String, int)> calls = [];
  bool answer = true;
  bool? running;

  @override
  Future<bool> set({required bool on, required String text, required int count}) async {
    calls.add((on, text, count));
    if (answer) running = on;
    return answer;
  }

  (bool, String, int)? get last => calls.isEmpty ? null : calls.last;
}

/// A saved computer `id` (token = id) on one LAN address.
SavedComputer computer(String id, {bool keep = true}) => SavedComputer(
  id: id,
  name: 'Mac $id',
  addrs: [SavedAddr(addr: '192.168.1.${id.hashCode % 200 + 2}:7423', kind: 'lan')],
  access: 'full',
  added: DateTime(2026, 12, 1),
  keepConnected: keep,
);

LinkTarget targetOf(SavedComputer c) => LinkTarget(
  addrs: [for (final a in c.addrs) LinkAddr(addr: a.addr, kind: a.kind)],
  deviceToken: c.id,
);

/// Lets streams and futures run.
Future<void> settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}
