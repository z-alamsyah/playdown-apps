// Notes what the app itself uses: CPU time, memory, network. It must cost
// next to nothing:
//
//   - on screen it reads every 30 seconds;
//   - off screen it has no timer: it reads when a connection that is kept
//     is awake anyway (PdLink.onAwake), and once when the app is back. The
//     counters run on in between, so nothing is missed, only less detailed;
//   - it writes every 5 minutes, and when the app leaves the screen.
//
// Pages of the browser run in processes of their own: their CPU and memory
// are not in it, their network traffic is (Android).

import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers.dart' show linkHubProvider;
import '../../../data/sync/clock.dart';
import '../../background/background_providers.dart' show isBackgroundState;
import '../../browser/data/local_proxy.dart' show LocalProxy;
import '../../housekeeping/device.dart';
import 'usage_log.dart';

/// Null in mock mode and tests (main.dart sets it).
final usageRecorderProvider = Provider<UsageRecorder?>((ref) => null);

UsageRecorder? appUsageRecorder(Ref ref, Directory? support) {
  if (support == null) return null;
  final r = UsageRecorder(UsageLog(Directory('${support.path}/${UsageLog.folder}')));
  final hub = ref.watch(linkHubProvider);
  hub.onAwake = r.awake;
  ref.onDispose(() {
    hub.onAwake = null;
    r.stop();
  });
  return r;
}

class UsageRecorder extends ChangeNotifier with WidgetsBindingObserver {
  UsageRecorder(this.log, {this.device = const ChannelHousekeepingDevice(), this.clock = const SyncClock(), this.inside = _proxy});

  static int _proxy() => LocalProxy.passed;

  final UsageLog log;
  final HousekeepingDevice device;
  final SyncClock clock;

  /// Bytes that went from the app to itself, counted as sent and as received.
  final int Function() inside;

  static const every = Duration(seconds: 30);
  static const writeEvery = Duration(minutes: 5);

  /// Off screen, with several computers awake one after the other.
  static const awakeEvery = Duration(seconds: 100);

  /// A process this young began for this run: its start-up counts too.
  static const young = Duration(minutes: 1);

  /// Not worth a line of its own.
  static const _short = 1000;

  Timer? _timer;
  bool _front = true;
  Map<String, int>? _last;
  int _lastAt = 0;
  DateTime? _asked;
  DateTime? _written;
  DateTime? _pruned;
  final _rows = <UsageRow>[];
  Future<void> _work = Future.value();

  void start() {
    WidgetsBinding.instance.addObserver(this);
    _front = !isBackgroundState(WidgetsBinding.instance.lifecycleState);
    _written = clock.now();
    unawaited(read());
    _tick();
  }

  void stop() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    dispose();
  }

  void _tick() {
    _timer?.cancel();
    _timer = _front ? clock.periodic(every, () => unawaited(read())) : null;
  }

  /// The app is off screen and awake for something else.
  void awake() {
    final a = _asked;
    if (_front || (a != null && clock.now().difference(a) < awakeEvery)) return;
    unawaited(read());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final front = state == AppLifecycleState.resumed ? true : (isBackgroundState(state) ? false : _front);
    if (front == _front) return;
    // What was used until now belongs to where the app was.
    unawaited(read(write: !front));
    _front = front;
    _tick();
  }

  /// One reading, after the ones before it.
  Future<void> read({bool write = false}) {
    final front = _front;
    _asked = clock.now();
    return _work = _work.then((_) => _read(front, write)).catchError((Object e) => debugPrint('usage: $e'));
  }

  Future<void> _read(bool front, bool write) async {
    final got = await device.usage();
    final own = inside();
    final u = got == null
        ? null
        : {for (final e in got.entries) e.key: e.key == 'rx' || e.key == 'tx' ? e.value - own : e.value};
    final now = clock.now(), at = now.millisecondsSinceEpoch;
    final cpu = u?['cpu'];
    if (u != null && cpu != null) {
      final up = u['up'];
      if (_last == null && up != null && up < young.inMilliseconds) {
        _last = {...u, 'cpu': 0};
        _lastAt = at - up;
      }
      final was = _last, cpuWas = was?['cpu'];
      final length = at - _lastAt;
      // The clock was set back, or nothing to compare with yet: begin here.
      final usable = cpuWas != null && cpu >= cpuWas && length > 0;
      if (!usable || length >= _short) {
        if (usable) {
          _rows.add(
            UsageRow(
              end: at,
              length: length,
              front: front,
              cpu: cpu - cpuWas,
              mem: u['mem'] ?? 0,
              rx: _more(u['rx'], was?['rx']),
              tx: _more(u['tx'], was?['tx']),
            ),
          );
        }
        _last = u;
        _lastAt = at;
      }
    }
    if (write || now.difference(_written ?? now).abs() >= writeEvery) await _write(now);
    if (hasListeners) notifyListeners();
  }

  static int? _more(int? now, int? was) => now == null ? null : (was == null || now < was ? 0 : now - was);

  Future<void> _write(DateTime now) async {
    final rows = List.of(_rows);
    _rows.clear();
    _written = now;
    await log.add(rows);
    if (_pruned == null || now.difference(_pruned!).abs() > const Duration(days: 1)) {
      _pruned = now;
      await log.prune(now);
    }
  }

  /// Everything since [from], up to a moment ago.
  Future<List<UsageRow>> since(DateTime from) async {
    await _work;
    final ms = from.millisecondsSinceEpoch;
    return [...await log.since(from), for (final r in _rows) if (r.end > ms) r];
  }
}
