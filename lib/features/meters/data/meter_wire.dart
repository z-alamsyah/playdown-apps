// Wire formats of the meter commands (rpc over the companion), parsed
// leniently: every field may be missing or of the wrong type on an older
// desktop, and an unknown value is kept as null (shown "n/a"), never as 0.
//
//   sys_sample            {cpu_busy|null (0..1), cores, mem_total, mem_used,
//                          pressure: "normal"|"warn"|"critical"|null}
//   top_processes {by, limit}
//                         {supported, rows[{pid, started, name, app, cpu
//                          (share of one core, null first), mem (bytes), own}]}
//   kill_process {pid, started, force}   (write) → null, or an error text
//   agent_meters {ids}    [{id, session_id, model, context_size, context_used,
//                          five_hour {used_percentage 0..100, resets_at s},
//                          seven_day {…}, cost_usd, updated_at s}]
//   agent_providers       [{id, name, installed, logged_in, connected, …}]
//   limits (S-D11)        {claude:{five_hour, seven_day},
//                          codex:{logged_in, five_hour?, seven_day?}}
//
// References: desktop meters.rs, procs.rs, meter_bridge.rs, agent_setup.rs;
// FEATURE_MAP MET-1…3 and S-D11.
//
// Owner: W5-A (meters).

import 'package:flutter/foundation.dart';

double? _num(Object? v) => v is num && v.isFinite ? v.toDouble() : null;

int? _int(Object? v) => v is num && v.isFinite ? v.toInt() : null;

String? _str(Object? v) => v is String && v.isNotEmpty ? v : null;

/// Epoch seconds (or milliseconds, when the value is that large) → time.
DateTime? epochTime(Object? v) {
  final n = _num(v);
  if (n == null || n <= 0) return null;
  final ms = n > 1e12 ? n : n * 1000;
  return DateTime.fromMillisecondsSinceEpoch(ms.round());
}

/// One `sys_sample` answer.
@immutable
class SysSample {
  const SysSample({this.cpuBusy, this.cores = 0, this.memTotal, this.memUsed, this.pressure});

  static SysSample? fromJson(Object? j) {
    if (j is! Map) return null;
    final p = j['pressure'];
    return SysSample(
      cpuBusy: _num(j['cpu_busy'])?.clamp(0.0, 1.0),
      cores: _int(j['cores']) ?? 0,
      memTotal: _int(j['mem_total']),
      memUsed: _int(j['mem_used']),
      pressure: p == 'normal' || p == 'warn' || p == 'critical' ? p as String : null,
    );
  }

  SysSample withCpu(double? busy) =>
      SysSample(cpuBusy: busy, cores: cores, memTotal: memTotal, memUsed: memUsed, pressure: pressure);

  /// Share of CPU time busy since the previous reading, 0..1; null on the
  /// first reading (CPU needs two).
  final double? cpuBusy;
  final int cores;
  final int? memTotal;
  final int? memUsed;

  /// macOS memory pressure; null elsewhere.
  final String? pressure;

  /// Used memory as a share of the total, 0..1; null when unknown.
  double? get memShare {
    final t = memTotal, u = memUsed;
    if (t == null || u == null || t <= 0) return null;
    return (u / t).clamp(0.0, 1.0);
  }
}

/// One of the computer user's processes (`top_processes` row).
@immutable
class ProcRow {
  const ProcRow({
    required this.pid,
    required this.started,
    required this.name,
    this.app,
    this.cpu,
    this.mem = 0,
    this.own = false,
  });

  static ProcRow? fromJson(Object? j) {
    if (j is! Map) return null;
    final pid = _int(j['pid']);
    if (pid == null) return null;
    return ProcRow(
      pid: pid,
      started: _int(j['started']) ?? 0,
      name: _str(j['name']) ?? 'pid $pid',
      app: _str(j['app']),
      cpu: _num(j['cpu']),
      mem: _int(j['mem']) ?? 0,
      own: j['own'] == true,
    );
  }

  final int pid;

  /// Start time (epoch s): with [pid], names this exact process.
  final int started;
  final String name;

  /// The app bundle it belongs to ("Google Chrome"), when inside one.
  final String? app;

  /// Share of one core (can pass 1.0); null on the first reading.
  final double? cpu;

  /// Resident memory, bytes.
  final int mem;

  /// Playdown itself: never offered a stop.
  final bool own;

  /// pid + start time: one process, even when the pid is reused.
  String get key => '$pid:$started';

  /// "node · pnpm dev": the name, then the app when the name does not
  /// already start with it (desktop MetersPanel).
  String get label {
    final a = app;
    if (a == null || name.startsWith(a)) return name;
    return '$name · $a';
  }

  Map<String, Object?> toKillArgs({required bool force}) => {'pid': pid, 'started': started, 'force': force};
}

/// One `top_processes` answer.
@immutable
class TopProcs {
  const TopProcs({required this.supported, required this.rows});

  static TopProcs? fromJson(Object? j) {
    if (j is! Map) return null;
    final rows = j['rows'];
    return TopProcs(
      supported: j['supported'] != false,
      rows: [
        if (rows is List)
          for (final r in rows) ?ProcRow.fromJson(r),
      ],
    );
  }

  /// False on computers other than macOS ("macOS only for now.").
  final bool supported;
  final List<ProcRow> rows;
}

/// A plan-limit window: share used and when it resets.
@immutable
class LimitWindow {
  const LimitWindow({required this.usedPercent, this.resetsAt});

  /// `{used_percentage: 0..100, resets_at}`; also accepts `used` as a 0..1
  /// share or `percent` (S-D11 may name it either way).
  static LimitWindow? fromJson(Object? j) {
    if (j is! Map) return null;
    var used = _num(j['used_percentage']) ?? _num(j['percent']);
    if (used == null) {
      final share = _num(j['used']);
      if (share != null) used = share <= 1 ? share * 100 : share;
    }
    if (used == null) return null;
    return LimitWindow(usedPercent: used.clamp(0.0, 100.0), resetsAt: epochTime(j['resets_at']));
  }

  /// 0..100.
  final double usedPercent;
  final DateTime? resetsAt;

  int get percent => usedPercent.round();
}

/// What Claude Code's status line last reported in one terminal
/// (`agent_meters` row; needs `pd-meter` on the computer).
@immutable
class TermMeter {
  const TermMeter({
    required this.id,
    this.sessionId,
    this.model,
    this.contextSize,
    this.contextUsed,
    this.fiveHour,
    this.sevenDay,
    this.costUsd,
    this.updatedAt,
  });

  static TermMeter? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = _str(j['id']);
    if (id == null) return null;
    final size = _int(j['context_size']);
    return TermMeter(
      id: id,
      sessionId: _str(j['session_id']),
      model: _str(j['model']),
      contextSize: size != null && size > 0 ? size : null,
      contextUsed: _int(j['context_used']),
      fiveHour: LimitWindow.fromJson(j['five_hour']),
      sevenDay: LimitWindow.fromJson(j['seven_day']),
      costUsd: _num(j['cost_usd']),
      updatedAt: epochTime(j['updated_at']),
    );
  }

  static List<TermMeter> listFromJson(Object? j) => [
    if (j is List)
      for (final r in j) ?TermMeter.fromJson(r),
  ];

  /// The terminal's session id on the desktop.
  final String id;
  final String? sessionId;
  final String? model;
  final int? contextSize;
  final int? contextUsed;
  final LimitWindow? fiveHour;
  final LimitWindow? sevenDay;
  final double? costUsd;
  final DateTime? updatedAt;

  bool get hasLimits => fiveHour != null || sevenDay != null;
}

/// Codex's line of the `limits` answer (S-D11).
@immutable
class CodexLimits {
  const CodexLimits({this.loggedIn, this.fiveHour, this.sevenDay});

  static CodexLimits? fromJson(Object? j) {
    if (j is! Map) return null;
    final l = j['logged_in'];
    return CodexLimits(
      loggedIn: l is bool ? l : null,
      fiveHour: LimitWindow.fromJson(j['five_hour']),
      sevenDay: LimitWindow.fromJson(j['seven_day']),
    );
  }

  /// Null = could not tell.
  final bool? loggedIn;
  final LimitWindow? fiveHour;
  final LimitWindow? sevenDay;
}

/// The `limits` answer (S-D11): Claude and Codex merged on the desktop.
@immutable
class LimitsReading {
  const LimitsReading({this.claudeFiveHour, this.claudeSevenDay, this.codex});

  static LimitsReading? fromJson(Object? j) {
    if (j is! Map) return null;
    final c = j['claude'];
    return LimitsReading(
      claudeFiveHour: c is Map ? LimitWindow.fromJson(c['five_hour']) : null,
      claudeSevenDay: c is Map ? LimitWindow.fromJson(c['seven_day']) : null,
      codex: CodexLimits.fromJson(j['codex']),
    );
  }

  final LimitWindow? claudeFiveHour;
  final LimitWindow? claudeSevenDay;

  /// Null when the desktop does not track Codex.
  final CodexLimits? codex;

  bool get hasClaude => claudeFiveHour != null || claudeSevenDay != null;
}

/// One `agent_providers` row (Claude Code only today).
@immutable
class AgentProvider {
  const AgentProvider({required this.id, this.installed = false, this.loggedIn, this.connected = false});

  static AgentProvider? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = _str(j['id']);
    if (id == null) return null;
    final l = j['logged_in'];
    return AgentProvider(
      id: id,
      installed: j['installed'] == true,
      loggedIn: l is bool ? l : null,
      connected: j['connected'] == true,
    );
  }

  static List<AgentProvider> listFromJson(Object? j) => [
    if (j is List)
      for (final r in j) ?AgentProvider.fromJson(r),
  ];

  final String id;
  final bool installed;
  final bool? loggedIn;

  /// Claude Code's status line goes through `pd-meter` (limits come in).
  final bool connected;
}
