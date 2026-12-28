// The meters of one computer, read only while something on screen shows
// them (desktop src/lib/stores/meters.svelte.ts):
//
//   * each view holds a lease (acquireSys / acquireProcs / acquireAgents
//     return the release); with no lease, with the app in the background or
//     with the computer offline, no timer runs and nothing is read;
//   * sys_sample every 2 s, plus a warm-up read 400 ms after the first (CPU
//     needs two readings, the first answer has cpu_busy null);
//   * top_processes {by, limit 10} every 3 s;
//   * agent_meters {ids: the computer's terminals} every 5 s (session
//     meters of terminals, and Claude's limits when the desktop has no
//     `limits` rpc), `limits` (S-D11) every 60 s, `agent_providers` once;
//     reopening the view reads `limits` again unless the last reading is
//     younger than 10 s; after an `agent_login` `limits` is read again at
//     8, 20 and 40 s so the new login shows without waiting for the period;
//   * kill_process {pid, started, force}: the list is read again 700 ms
//     later; a process still listed 2.5 s after it was asked to quit is
//     offered a Force quit.
//
// A command an older desktop or companion does not know ("not available
// remotely: …") is marked unsupported and not asked again; the views fall
// back (FEATURE_MAP compatibility rule).
//
// Playdown closed on a connected computer (the companion answers "Playdown
// is not running", or the link's index says so, S-C4): CPU / RAM and the
// processes are dropped, [ComputerMeters.playdownClosed] turns true and the
// views say so; the next good answer brings them back. Two failed
// `sys_sample` in a row (timeouts) drop the CPU / RAM reading too (W5V-1).
//
// Every good answer is also kept on this device ([MeterMemory], as the
// computer sent it, at most every [ComputerMeters.keepEvery] and when it goes
// offline or the view closes), so an offline computer still shows its last
// readings ([ComputerMeters.last]) with their time.
//
// Owner: W5-A (meters).

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../data/link/link.dart' show LinkError;
import '../../../data/offline/offline_store.dart';
import '../../../data/sync/clock.dart';
import 'meter_wire.dart';

/// What the meters need from a computer's link (a port, so tests drive it
/// without sockets). [MetersLinkPort] (meter_providers.dart) adapts the
/// app's links.
abstract class MeterPort {
  bool online(String computer);

  Stream<bool> onlineChanges(String computer);

  /// Runs an allowlisted command (`rpc` op); throws with the computer's
  /// error text.
  Future<Object?> rpc(String computer, String cmd, Map<String, Object?> args, {Duration timeout});

  /// Ids of the computer's terminal sessions (rows whose kind is not
  /// `claude-ui`), for `agent_meters`.
  List<String> terminalIds(String computer);

  /// Connected, but the companion says Playdown is not running there (S-C4,
  /// `hello.playdown` / the `playdown` event).
  bool playdownClosed(String computer);

  Stream<bool> playdownClosedChanges(String computer);
}

/// A meter command failed; [text] is the computer's own words.
class MeterError implements Exception {
  const MeterError(this.text);

  final String text;

  @override
  String toString() => text;
}

/// The error text of anything an rpc threw.
String meterErrorText(Object e) => switch (e) {
  LinkError(:final message) => message,
  MeterError(:final text) => text,
  _ => '$e',
};

/// The desktop or companion does not offer this command (older version, or
/// a connection without rpc).
bool isNotAvailable(String text) {
  final t = text.toLowerCase();
  return t.contains('not available') || t.contains('not allowed') || t.contains('unknown command');
}

/// The companion answered for Playdown, which is not running (companion
/// web.rs: "Playdown is not running").
bool isPlaydownClosed(String text) => text.toLowerCase().contains('playdown is not running');

/// 'cpu' or 'mem'.
String normalizeBy(String by) => by == 'mem' ? 'mem' : 'cpu';

/// The rows with the most CPU ('cpu') or memory ('mem') first.
List<ProcRow> sortProcs(List<ProcRow> rows, String by) =>
    [...rows]..sort((a, b) => by == 'mem' ? b.mem.compareTo(a.mem) : (b.cpu ?? -1).compareTo(a.cpu ?? -1));

/// The last good answers of a computer.
class MeterMemory {
  MeterMemory();

  factory MeterMemory.fromJson(Object? j) {
    final m = MeterMemory();
    if (j is Map) {
      for (final e in j.entries) {
        final v = e.value;
        if (v is List && v.length == 2 && v[1] is int) {
          m._raw['${e.key}'] = (v[0], DateTime.fromMillisecondsSinceEpoch(v[1] as int));
        }
      }
    }
    return m;
  }

  final Map<String, (Object?, DateTime)> _raw = {};

  Object toJson() => {
    for (final e in _raw.entries) e.key: [e.value.$1, e.value.$2.millisecondsSinceEpoch],
  };

  bool get isEmpty => _raw.isEmpty;
  void _set(String what, Object? answer, DateTime at) => _raw[what] = (answer, at);

  /// Takes what [old] has and this has not.
  void _fill(MeterMemory old) => old._raw.forEach((k, v) => _raw.putIfAbsent(k, () => v));

  SysSample? get sys => SysSample.fromJson(_raw['sys']?.$1);
  TopProcs? get procs => TopProcs.fromJson(_raw['procs']?.$1);
  LimitsReading? get limits => LimitsReading.fromJson(_raw['limits']?.$1);
  List<TermMeter> get terms => TermMeter.listFromJson(_raw['terms']?.$1);

  /// When CPU / RAM were read, else the newest answer.
  DateTime? get at {
    final s = _raw['sys']?.$2;
    if (s != null) return s;
    DateTime? best;
    for (final v in _raw.values) {
      if (best == null || v.$2.isAfter(best)) best = v.$2;
    }
    return best;
  }
}

class ComputerMeters extends ChangeNotifier {
  ComputerMeters({
    required this.computer,
    required MeterPort port,
    this.clock = const SyncClock(),
    ValueListenable<bool>? visible,
    String procsBy = 'cpu',
    this.sysEvery = const Duration(seconds: 2),
    this.glanceEvery = const Duration(seconds: 10),
    this.sysWarmup = const Duration(milliseconds: 400),
    this.procsEvery = const Duration(seconds: 3),
    this.agentsEvery = const Duration(seconds: 5),
    this.limitsEvery = const Duration(seconds: 60),
    this.limitsFresh = const Duration(seconds: 10),
    this.limitsAfterLogin = const [Duration(seconds: 8), Duration(seconds: 20), Duration(seconds: 40)],
    this.killReread = const Duration(milliseconds: 700),
    this.termGrace = const Duration(milliseconds: 2500),
    this.procLimit = 10,
    this.keepEvery = const Duration(seconds: 30),
    this.kept,
  }) : _port = port,
       _visible = visible ?? _alwaysVisible,
       _by = normalizeBy(procsBy) {
    _online = _port.online(computer);
    _closedByIndex = _port.playdownClosed(computer);
    _sub = _port.onlineChanges(computer).listen(_onOnline);
    _closedSub = _port.playdownClosedChanges(computer).listen(_onPlaydownClosed);
    _visible.addListener(_sync);
    if (kept != null) unawaited(_loadKept());
  }

  static final _alwaysVisible = ValueNotifier<bool>(true);

  /// CPU history kept: two minutes at one reading per 2 s.
  static const historyLength = 60;

  final String computer;
  final SyncClock clock;
  final Duration sysEvery;

  /// CPU / RAM of a computer that is only one of a list ([acquireGlance]).
  final Duration glanceEvery;
  final Duration sysWarmup;
  final Duration procsEvery;
  final Duration agentsEvery;
  final Duration limitsEvery;

  /// A `limits` reading younger than this is reused when the view reopens.
  final Duration limitsFresh;

  /// When `limits` is read again after an `agent_login` (the login runs in a
  /// terminal on the computer, so it lands some seconds later).
  final List<Duration> limitsAfterLogin;
  final Duration killReread;
  final Duration termGrace;
  final int procLimit;
  final Duration keepEvery;

  /// Where the last readings are kept.
  final OfflineStore? kept;

  /// The last good answers, for while the computer is offline.
  final MeterMemory last = MeterMemory();
  DateTime? _keptAt;
  bool _unkept = false;

  Future<void> _loadKept() async {
    final x = await kept!.get(computer, OfflineKeys.meters);
    if (_disposed || x == null) return;
    last._fill(MeterMemory.fromJson(x.value));
    if (!_online || waiting) _notify();
  }

  void _remember(String what, Object? answer) {
    final now = clock.now();
    last._set(what, answer, now);
    _unkept = true;
    if (_keptAt == null || now.difference(_keptAt!) >= keepEvery) _keep();
  }

  void _keep() {
    if (!_unkept || kept == null) return;
    _unkept = false;
    _keptAt = clock.now();
    unawaited(kept!.put(computer, OfflineKeys.meters, last.toJson()));
  }

  final MeterPort _port;
  final ValueListenable<bool> _visible;
  StreamSubscription<bool>? _sub;
  StreamSubscription<bool>? _closedSub;
  bool _disposed = false;

  /// A failed `sys_sample` in a row this often drops the last reading (it
  /// no longer says how the computer is doing).
  static const staleAfterFailures = 2;

  // ------------------------------------------------------------ state
  bool _online = false;
  SysSample? _sys;
  DateTime? _sysAt;
  final List<double> _cpuHistory = [];
  bool _sysSupported = true;
  int _sysFailures = 0;

  /// The link's session index says Playdown is closed (S-C4).
  bool _closedByIndex = false;

  /// A meter command was answered "Playdown is not running".
  bool _closedByRpc = false;

  TopProcs? _procs;
  String _by;
  String? _procsError;
  final Map<String, DateTime> _termAt = {};

  List<TermMeter> _termMeters = const [];
  bool _agentMetersSupported = true;
  LimitsReading? _limits;
  DateTime? _limitsAt;

  /// null = not asked yet; false = the desktop has no `limits` rpc (S-D11).
  bool? _limitsSupported;

  /// A login was started while no view read `limits`: the next view reads
  /// it at once, whatever the reading's age.
  bool _limitsStale = false;
  List<AgentProvider>? _providers;
  bool _providersTried = false;

  /// false once `agent_login` (S-D12) answered "not available".
  bool _loginSupported = true;

  /// The computer's link is up.
  bool get online => _online;

  /// Connected, but Playdown is not running there: the readings were
  /// dropped and come back with the next good answer.
  bool get playdownClosed => _online && (_closedByIndex || _closedByRpc);

  /// The last good `sys_sample` (kept while offline, see [online]; dropped
  /// while [playdownClosed] or after [staleAfterFailures] failed reads).
  SysSample? get sys => _sys;
  DateTime? get sysAt => _sysAt;

  /// CPU busy shares, oldest first (only while a view reads them).
  List<double> get cpuHistory => List.unmodifiable(_cpuHistory);

  /// False when the computer has no `sys_sample` for this device.
  bool get sysSupported => _sysSupported;

  /// Connected, the first CPU / RAM reading not here yet.
  bool get waiting => _online && _sys == null && _sysSupported && _sysFailures == 0 && !playdownClosed;

  /// The last `top_processes`; null until the first answer.
  TopProcs? get procs => _procs;

  /// 'cpu' or 'mem' (the "CPU ▾" picker).
  String get procsBy => _by;
  String? get procsError => _procsError;

  /// `agent_meters` rows of the computer's terminals.
  List<TermMeter> get termMeters => _termMeters;

  /// The `limits` answer (S-D11); null without it.
  LimitsReading? get limits => _limits;

  /// null = unknown yet, false = an older desktop (fall back to
  /// [claudeFromTerminals]).
  bool? get limitsSupported => _limitsSupported;

  /// `agent_providers` (asked once); null until it answered.
  List<AgentProvider>? get providers => _providers;

  bool get loginSupported => _loginSupported;

  /// The terminal meter of session [id], if its status line reported.
  TermMeter? termMeter(String id) {
    for (final m in _online ? _termMeters : last.terms) {
      if (m.id == id) return m;
    }
    return null;
  }

  /// Claude's limits as the freshest terminal status line reported them
  /// (desktop `claudePlan`).
  TermMeter? get claudeFromTerminals {
    TermMeter? best;
    for (final m in _online ? _termMeters : last.terms) {
      if (!m.hasLimits) continue;
      final at = m.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bestAt = best?.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      if (best == null || at.isAfter(bestAt)) best = m;
    }
    return best;
  }

  /// Claude Code is installed there and its status line is connected; null
  /// when unknown.
  bool? get claudeConnected {
    final p = _providers;
    if (p == null) return null;
    for (final x in p) {
      if (x.id == 'claude') return x.installed && x.connected;
    }
    return false;
  }

  // ----------------------------------------------------------- leases
  int _sysLeases = 0;
  int _glanceLeases = 0;
  Duration? _sysPeriod;
  int _procLeases = 0;
  int _agentLeases = 0;

  /// CPU / RAM readings while the returned release is not called.
  VoidCallback acquireSys() => _lease(() => _sysLeases++, () => _sysLeases--);

  /// The same, read seldom.
  VoidCallback acquireGlance() => _lease(() => _glanceLeases++, () => _glanceLeases--);

  /// Top processes while the returned release is not called.
  VoidCallback acquireProcs() => _lease(() => _procLeases++, () => _procLeases--);

  /// Session meters of terminals and the plan limits.
  VoidCallback acquireAgents() => _lease(() => _agentLeases++, () => _agentLeases--);

  VoidCallback _lease(void Function() up, void Function() down) {
    up();
    _sync();
    var released = false;
    return () {
      if (released) return;
      released = true;
      down();
      _sync();
    };
  }

  // ----------------------------------------------------------- timers
  Timer? _sysTimer;
  Timer? _sysWarm;
  Timer? _procTimer;
  Timer? _agentTimer;
  Timer? _limitsTimer;
  final Set<Timer> _oneShots = {};

  /// True while any reading timer runs.
  bool get polling => _sysTimer != null || _procTimer != null || _agentTimer != null;

  void _onOnline(bool up) {
    if (up == _online) return;
    _online = up;
    // A new connection says afresh whether Playdown runs.
    _closedByRpc = false;
    _sysFailures = 0;
    if (!up) _keep();
    _sync();
    _notify();
  }

  void _onPlaydownClosed(bool closed) {
    if (closed == _closedByIndex) return;
    _closedByIndex = closed;
    if (closed) {
      _dropReadings();
    } else {
      // Playdown is back: read now instead of waiting for the period.
      _closedByRpc = false;
      if (_sysTimer != null) unawaited(_readSys());
      if (_procTimer != null) unawaited(_readProcs());
    }
    _notify();
  }

  /// Playdown quit: its numbers are gone with it (no frozen rings).
  void _dropReadings() {
    _sys = null;
    _sysAt = null;
    _cpuHistory.clear();
    _procs = null;
    _procsError = null;
  }

  void _sync() {
    if (_disposed) return;
    final up = _visible.value && _online;
    _syncSys(up && _sysLeases + _glanceLeases > 0, _sysLeases > 0 ? sysEvery : glanceEvery);
    _syncProcs(up && _procLeases > 0);
    _syncAgents(up && _agentLeases > 0);
    if (!polling) _keep();
  }

  void _syncSys(bool want, Duration every) {
    if (want && _sysTimer != null && every != _sysPeriod) {
      // Looked at closely now, or no longer.
      _sysPeriod = every;
      _sysTimer!.cancel();
      _sysTimer = clock.periodic(every, () => unawaited(_readSys()));
      if (every == sysEvery) unawaited(_readSys());
    } else if (want && _sysTimer == null) {
      _sysPeriod = every;
      unawaited(_readSys());
      // CPU share needs two readings: take the second soon so the first
      // number shows without waiting a full period.
      _sysWarm = clock.timer(sysWarmup, () {
        _sysWarm = null;
        unawaited(_readSys(again: true));
      });
      _sysTimer = clock.periodic(every, () => unawaited(_readSys()));
    } else if (!want && _sysTimer != null) {
      _sysTimer?.cancel();
      _sysWarm?.cancel();
      _sysTimer = null;
      _sysWarm = null;
      _sysAgain = false;
    }
  }

  void _syncProcs(bool want) {
    if (want && _procTimer == null) {
      _procsWarmed = false;
      unawaited(_readProcs());
      _procTimer = clock.periodic(procsEvery, () => unawaited(_readProcs()));
    } else if (!want && _procTimer != null) {
      _procTimer?.cancel();
      _procTimer = null;
    }
  }

  void _syncAgents(bool want) {
    if (want && _agentTimer == null) {
      unawaited(_readAgents());
      _agentTimer = clock.periodic(agentsEvery, () => unawaited(_readAgents()));
      // A very young reading is still good: no new one on every quick reopen
      // of the view. An older one is read again, so a change made meanwhile
      // (a login, a new window) shows without waiting a full period.
      final at = _limitsAt;
      if (_limitsStale || at == null || clock.now().difference(at) >= limitsFresh) unawaited(_readLimits());
      _limitsTimer = clock.periodic(limitsEvery, () => unawaited(_readLimits()));
      if (!_providersTried) unawaited(_loadProviders());
    } else if (!want && _agentTimer != null) {
      _agentTimer?.cancel();
      _limitsTimer?.cancel();
      _agentTimer = null;
      _limitsTimer = null;
    }
  }

  // ---------------------------------------------------------- reading
  bool _sysBusy = false;
  bool _sysAgain = false;

  Future<void> _readSys({bool again = false}) async {
    if (_sysBusy) {
      // The warm-up came while the first read is still on its way: read once
      // more when it lands.
      if (again) _sysAgain = true;
      return;
    }
    if (!_sysSupported) return;
    _sysBusy = true;
    try {
      final answer = await _port.rpc(computer, 'sys_sample', const {}, timeout: const Duration(seconds: 10));
      var s = SysSample.fromJson(answer);
      if (_disposed || s == null) return;
      // The first answer has no CPU share: not worth keeping over one that has.
      if (s.cpuBusy != null || last.sys == null) _remember('sys', answer);
      final c = s.cpuBusy;
      // It needs two readings: the share of before stays until then, so the
      // number does not go away for a moment.
      if (c == null) s = s.withCpu(_sys?.cpuBusy ?? last.sys?.cpuBusy);
      _sysFailures = 0;
      _closedByRpc = false;
      _sys = s;
      _sysAt = clock.now();
      if (c != null) {
        _cpuHistory.add(c);
        if (_cpuHistory.length > historyLength) _cpuHistory.removeAt(0);
      }
      _notify();
    } catch (e) {
      if (_disposed) return;
      final t = meterErrorText(e);
      if (isNotAvailable(t)) {
        _sysSupported = false;
        _notify();
      } else if (isPlaydownClosed(t)) {
        // The companion is up, Playdown is not: the last reading is stale.
        _closedByRpc = true;
        _dropReadings();
        _notify();
      } else if (++_sysFailures >= staleAfterFailures && _sys != null) {
        // A link that answers nothing for a while: no frozen numbers either.
        _sys = null;
        _sysAt = null;
        _notify();
      }
    } finally {
      _sysBusy = false;
    }
    if (_sysAgain && _sysTimer != null && !_disposed) {
      _sysAgain = false;
      unawaited(_readSys());
    }
  }

  bool _procBusy = false;

  /// The first answer since the list was opened is here.
  bool _procsWarmed = false;

  /// Reads the top processes now (also after a sort change or a stop).
  Future<void> readProcs() => _readProcs();

  Future<void> _readProcs() async {
    if (_procBusy || !_online) return;
    _procBusy = true;
    try {
      final answer = await _port.rpc(
        computer,
        'top_processes',
        {'by': _by, 'limit': procLimit},
        timeout: const Duration(seconds: 10),
      );
      final r = TopProcs.fromJson(answer);
      if (_disposed || r == null) return;
      _remember('procs', answer);
      _closedByRpc = false;
      _procs = r;
      _procsError = null;
      // CPU shares need two readings: the second one soon, not in a period.
      if (_procLeases > 0 && !_procsWarmed && r.rows.isNotEmpty && r.rows.every((x) => x.cpu == null)) {
        late final Timer t;
        t = clock.timer(killReread, () {
          _oneShots.remove(t);
          if (_procLeases > 0) unawaited(_readProcs());
        });
        _oneShots.add(t);
      }
      _procsWarmed = true;
      final keys = {for (final x in r.rows) x.key};
      _termAt.removeWhere((k, _) => !keys.contains(k));
      _notify();
    } catch (e) {
      if (_disposed) return;
      final t = meterErrorText(e);
      if (isPlaydownClosed(t)) {
        _closedByRpc = true;
        _dropReadings();
        _notify();
        return;
      }
      _procsError = t;
      if (isNotAvailable(t)) _procs = const TopProcs(supported: false, rows: []);
      _notify();
    } finally {
      _procBusy = false;
    }
  }

  /// The "CPU ▾" picker: sort by 'cpu' or 'mem'. The rows on screen are
  /// re-sorted at once, then read again.
  void setProcsBy(String by) {
    final b = normalizeBy(by);
    if (b == _by) return;
    _by = b;
    final p = _procs;
    if (p != null) {
      _procs = TopProcs(supported: p.supported, rows: sortProcs(p.rows, _by));
    }
    _notify();
    if (_procLeases > 0) unawaited(_readProcs());
  }

  bool _agentBusy = false;

  Future<void> _readAgents() async {
    if (_agentBusy || !_agentMetersSupported) return;
    final ids = _port.terminalIds(computer);
    if (ids.isEmpty) {
      if (_termMeters.isNotEmpty) {
        _termMeters = const [];
        _notify();
      }
      return;
    }
    _agentBusy = true;
    try {
      final answer = await _port.rpc(computer, 'agent_meters', {'ids': ids}, timeout: const Duration(seconds: 10));
      final rows = TermMeter.listFromJson(answer);
      if (_disposed) return;
      _remember('terms', answer);
      _termMeters = rows;
      _notify();
    } catch (e) {
      if (isNotAvailable(meterErrorText(e))) _agentMetersSupported = false;
    } finally {
      _agentBusy = false;
    }
  }

  bool _limitsBusy = false;

  Future<void> _readLimits() async {
    if (_limitsBusy || _limitsSupported == false) return;
    _limitsBusy = true;
    try {
      final answer = await _port.rpc(computer, 'limits', const {}, timeout: const Duration(seconds: 20));
      final r = LimitsReading.fromJson(answer);
      if (_disposed) return;
      if (r != null) _remember('limits', answer);
      _limitsSupported = true;
      _limits = r;
      _limitsAt = clock.now();
      _limitsStale = false;
      _notify();
    } catch (e) {
      if (isNotAvailable(meterErrorText(e))) {
        _limitsSupported = false;
        _notify();
      }
    } finally {
      _limitsBusy = false;
    }
  }

  Future<void> _loadProviders() async {
    _providersTried = true;
    try {
      // Runs the agents' status commands on the computer: slow, asked once.
      final r = AgentProvider.listFromJson(
        await _port.rpc(computer, 'agent_providers', const {}, timeout: const Duration(seconds: 15)),
      );
      if (_disposed) return;
      _providers = r;
      _notify();
    } catch (_) {
      // Unknown: the views say what they can without it.
    }
  }

  // ---------------------------------------------------------- actions

  /// True when [row] was asked to quit more than 2.5 s ago and is still
  /// listed: the next stop is a Force quit.
  bool forceable(ProcRow row) {
    final t = _termAt[row.key];
    return t != null && clock.now().difference(t) > termGrace;
  }

  /// SIGTERM (force: SIGKILL) to the process the row showed; throws a
  /// [MeterError] with the computer's text ("the process has already
  /// ended", "this device is view-only", …).
  Future<void> kill(ProcRow row, {required bool force}) async {
    try {
      await _port.rpc(computer, 'kill_process', row.toKillArgs(force: force), timeout: const Duration(seconds: 10));
    } catch (e) {
      throw MeterError(meterErrorText(e));
    }
    if (_disposed) return;
    if (force) {
      _termAt.remove(row.key);
    } else {
      _termAt[row.key] = clock.now();
    }
    // Give it a moment to go, then show the list without it.
    late Timer t;
    t = clock.timer(killReread, () {
      _oneShots.remove(t);
      unawaited(_readProcs());
    });
    _oneShots.add(t);
    _notify();
  }

  /// Opens the provider's login in a terminal on the computer (S-D12
  /// `agent_login`). Throws a [MeterError]; an older desktop answers "not
  /// available" and [loginSupported] turns false.
  Future<void> startLogin(String provider) async {
    try {
      await _port.rpc(computer, 'agent_login', {'provider': provider}, timeout: const Duration(seconds: 15));
    } catch (e) {
      final t = meterErrorText(e);
      if (isNotAvailable(t) && _loginSupported) {
        _loginSupported = false;
        _notify();
      }
      throw MeterError(t);
    }
    if (_disposed) return;
    // The login finishes in that terminal some seconds later: look again
    // soon instead of waiting for the 60 s period.
    _limitsStale = true;
    for (final d in limitsAfterLogin) {
      late Timer t;
      t = clock.timer(d, () {
        _oneShots.remove(t);
        if (_limitsTimer != null) unawaited(_readLimits());
      });
      _oneShots.add(t);
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _keep();
    _disposed = true;
    _visible.removeListener(_sync);
    unawaited(_sub?.cancel());
    unawaited(_closedSub?.cancel());
    for (final t in [_sysTimer, _sysWarm, _procTimer, _agentTimer, _limitsTimer, ..._oneShots]) {
      t?.cancel();
    }
    _oneShots.clear();
    super.dispose();
  }
}
