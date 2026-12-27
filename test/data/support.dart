// Test doubles for the data layer: a hand-moved clock, a fake link, and a fake
// desktop that answers like the real hub (bridge.rs `ui_attach_reply`, sync.ts
// `slicePage`): a 50-turn window with ix + h, `n` and `win` on every event.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:playdown_mobile/data/sync/chat_sync.dart';
import 'package:playdown_mobile/data/sync/clock.dart';
import 'package:playdown_mobile/data/sync/models.dart';
import 'package:playdown_mobile/data/sync/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class FakeTimer implements Timer {
  FakeTimer(this.clock, this.due, this.fn, {this.period});

  final FakeClock clock;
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
  FakeClock([DateTime? start]) : _now = start ?? DateTime(2026, 12, 24, 14);

  DateTime _now;
  final List<FakeTimer> timers = [];

  @override
  DateTime now() => _now;

  @override
  Timer timer(Duration d, void Function() fn) {
    final t = FakeTimer(this, _now.add(d), fn);
    timers.add(t);
    return t;
  }

  @override
  Timer periodic(Duration d, void Function() fn) {
    final t = FakeTimer(this, _now.add(d), fn, period: d);
    timers.add(t);
    return t;
  }

  /// Moves time on, firing every timer that falls due, in order.
  void advance(Duration d) {
    final end = _now.add(d);
    while (true) {
      final due = timers.where((t) => t.isActive && !t.due.isAfter(end)).toList()
        ..sort((a, b) => a.due.compareTo(b.due));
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

class FakeLink implements ChatLink {
  FakeLink({this.online = true, this.proto = 3, this.viewOnly = false});

  @override
  bool online;
  @override
  bool offline = false;
  @override
  int proto;
  @override
  bool viewOnly;

  final List<Json> sent = [];
  final Map<String, Set<void Function(Json)>> _h = {};

  @override
  bool send(Json obj) {
    if (!online) return false;
    // Through JSON, as on the wire.
    sent.add(jsonDecode(jsonEncode(obj)) as Json);
    return true;
  }

  @override
  void Function() on(String ev, void Function(Json ev) fn) {
    final s = _h.putIfAbsent(ev, () => {});
    s.add(fn);
    return () => s.remove(fn);
  }

  /// An event from the computer (through JSON, as on the wire).
  void deliver(Json ev) {
    final e = jsonDecode(jsonEncode(ev)) as Json;
    for (final fn in List.of(_h[e['ev']] ?? const <void Function(Json)>{})) {
      fn(e);
    }
  }

  void goOffline() {
    online = false;
    deliver({'ev': 'close'});
  }

  void goOnline() {
    online = true;
    deliver({'ev': 'open'});
  }

  List<Json> ops(String op) => [for (final s in sent) if (s['op'] == op) s];
  Json? last(String op) {
    final l = ops(op);
    return l.isEmpty ? null : l.last;
  }
}

/// One chat as the desktop holds it.
class FakeDesktop {
  FakeDesktop(this.id, int count, {this.sid}) {
    for (var i = 0; i < count; i++) {
      add(i.isEven ? userTurn('message $i') : replyTurn('reply $i'));
    }
  }

  final String id;
  String? sid;
  final List<Json> turns = [];
  int _key = 0;
  int _run = 0;
  static const windowSize = 50;

  Json userTurn(String text, {String? cid}) => {
    'k': 'k${_run}_${_key++}',
    'd': true,
    'u': text,
    'rows': <Json>[],
    'cid': ?cid,
  };

  Json replyTurn(String text) => {
    'k': 'k${_run}_${_key++}',
    'd': true,
    'rows': [
      {'t': 'text', 'x': text},
    ],
  };

  void add(Json t) => turns.add(t);

  int get n => turns.length;
  int get offset => max(0, n - windowSize);

  /// The desktop restarted: every turn gets a new `k`, so every hash changes.
  void restart() {
    _run++;
    for (var i = 0; i < turns.length; i++) {
      turns[i] = {...turns[i], 'k': 'k${_run}_$i'};
    }
  }

  void rewind(int to) => turns.removeRange(to, turns.length);

  /// Streaming: the newest turn's text grows.
  void grow(String more) {
    final t = turns.last;
    final rows = [
      for (final r in (t['rows'] as List)) Map<String, dynamic>.from(r as Map),
    ];
    if (rows.isEmpty) rows.add({'t': 'text', 'x': ''});
    rows.last['x'] = '${rows.last['x']}$more';
    turns[turns.length - 1] = {...t, 'rows': rows, 'd': false};
  }

  String hashOf(int ix) => fnv1a36(jsonEncode(turns[ix]));
  Json stamped(int ix) => {...turns[ix], 'ix': ix, 'h': hashOf(ix)};
  List<List<Object>> get win => [for (var i = offset; i < n; i++) [i, hashOf(i)]];

  Json get meta => {'st': 'idle', 'busy': false, 'mode': 'default', if (sid != null) 'sid': sid};

  /// A `ui` event with the window's turns from absolute index [fromIx] on.
  Json ui({int? fromIx, Json? meta, List<Json> pending = const []}) {
    final f = fromIx ?? offset;
    return {
      'ev': 'ui',
      'id': id,
      'meta': meta ?? this.meta,
      'pending': pending,
      'offset': offset,
      'from': f - offset,
      'n': n,
      'win': win,
      'turns': [for (var i = f; i < n; i++) stamped(i)],
    };
  }

  /// bridge.rs `ui_attach_reply`: the window from the first turn the phone
  /// lacks or holds differently.
  Json attachReply(Json op) {
    final have = <int, String>{
      for (final p in (op['have'] as List? ?? const []))
        if (p is List && p.length == 2) p[0] as int: p[1] as String,
    };
    var f = offset;
    while (f < n && have[f] == hashOf(f)) {
      f++;
    }
    return ui(fromIx: f);
  }

  /// sync.ts `slicePage`.
  Json page(Json op, {int budget = 2000000}) {
    final before = op['before'] as int;
    final count = (op['n'] as int?) ?? 50;
    final have = <int, String>{
      for (final p in (op['have'] as List? ?? const []))
        if (p is List && p.length == 2) p[0] as int: p[1] as String,
    };
    final hi = max(0, min(before, n));
    final lo = max(0, hi - max(1, min(100, count)));
    final out = <Json>[];
    var bytes = 0;
    var from = hi;
    for (var ix = hi - 1; ix >= lo; ix--) {
      if (out.isNotEmpty && bytes >= budget) break;
      final s = jsonEncode(turns[ix]);
      from = ix;
      if (have[ix] == hashOf(ix)) continue;
      bytes += s.length;
      out.add(stamped(ix));
    }
    return {'ev': 'ui_page', 'id': id, 'before': before, 'from': from, 'n': n, 'turns': out.reversed.toList()};
  }

  /// An old desktop's event: no `n`, `win`, `ix` or `h`; at most 40 turns.
  Json v1ui({int? fromIx}) {
    final off = max(0, n - 40);
    final f = fromIx ?? off;
    return {
      'ev': 'ui',
      'id': id,
      'meta': meta,
      'pending': const <Json>[],
      'offset': off,
      'from': f - off,
      'turns': [for (var i = f; i < n; i++) turns[i]],
    };
  }

  Json ack(String cid, {bool ok = false, String why = 'busy'}) => {
    'ev': 'ui_ack',
    'id': id,
    'cid': cid,
    'ok': ok,
    if (!ok) 'why': why,
  };
}

/// A fresh store in its own file (so a test can reopen it).
class StoreFile {
  StoreFile() : dir = Directory.systemTemp.createTempSync('pd_store_');

  final Directory dir;
  String get path => '${dir.path}/chats.db';

  Future<ChatStore> open({SyncClock? clock, int maxChats = 60}) {
    sqfliteFfiInit();
    return ChatStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: path,
      clock: clock ?? const SyncClock(),
      maxChats: maxChats,
    );
  }

  void delete() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  }
}

/// Lets queued microtasks and stream deliveries run.
Future<void> settle() => Future<void>.delayed(Duration.zero);

List<int> ixs(ChatView v) => [for (final t in v.turns) t.ix];

/// True when the view's turns are exactly [lo]..[hi], in order, no gap.
bool isRun(ChatView v, int lo, int hi) {
  final l = ixs(v);
  if (l.length != hi - lo + 1) return false;
  for (var i = 0; i < l.length; i++) {
    if (l[i] != lo + i) return false;
  }
  return true;
}
