// Formatting for the meters (desktop src/lib/meters/format.ts and the phone
// chat's status line), in the mockup's spelling: "10 cores", "25.0 / 32
// GiB", "240k", "$0.42", "1h 2m", "resets in 2h 10m". Unknown values are
// never shown as 0: they read "n/a".
//
// Owner: W5-A (meters).

import '../../../data/models.dart' show MeterLevel, meterLevel;
import '../../../data/sync/models.dart' show Json;
import 'meter_wire.dart';

/// The desktop's word for an unknown value.
const meterNa = 'n/a';

/// 0.234 → 23 (clamped to 0..100).
int sharePercent(double share) => (share.clamp(0.0, 1.0) * 100).round();

/// "10 cores", "1 core"; '' when unknown.
String coresLine(int cores) => cores <= 0 ? '' : '$cores core${cores == 1 ? '' : 's'}';

/// "25.0 / 32 GiB" (binary units, as Activity Monitor): used with one
/// decimal, the total whole when it is a whole number of GiB.
String ramLine(int? used, int? total) {
  if (used == null || total == null || total <= 0) return meterNa;
  const gib = 1024 * 1024 * 1024;
  final u = (used / gib).toStringAsFixed(1);
  final t = total / gib;
  final ts = (t - t.round()).abs() < .05 ? '${t.round()}' : t.toStringAsFixed(1);
  return '$u / $ts GiB';
}

/// The P7b ring's state word, matching the legend (Normal < 60, Busy
/// 60–85, High > 85).
String levelWord(int percent) => switch (meterLevel(percent)) {
  MeterLevel.normal => 'Normal',
  MeterLevel.busy => 'Busy',
  MeterLevel.high => 'High',
};

/// 950 → "950", 41 234 → "41.2k", 240 000 → "240k", 3 400 000 → "3.4M".
String formatTokens(num? n) {
  if (n == null || !n.isFinite) return meterNa;
  if (n < 1000) return '${n.round()}';
  if (n < 100000) return '${(n / 1000).toStringAsFixed(1)}k';
  if (n < 1000000) return '${(n / 1000).round()}k';
  return '${(n / 1000000).toStringAsFixed(1)}M';
}

/// 0.42 → "$0.42".
String formatCost(num? usd) {
  if (usd == null || !usd.isFinite) return meterNa;
  return '\$${usd.toStringAsFixed(2)}';
}

/// "45s", "12m", "1h 2m", "2d 3h".
String formatRunning(Duration d) {
  final s = d.inSeconds < 0 ? 0 : d.inSeconds;
  if (s < 60) return '${s}s';
  final m = s ~/ 60;
  if (m < 60) return '${m}m';
  if (m < 1440) return '${m ~/ 60}h ${m % 60}m';
  return '${m ~/ 1440}d ${(m % 1440) ~/ 60}h';
}

/// Time until [at]: "45m", "2h 10m", "3d 4h" (desktop `until`).
String formatUntil(DateTime at, DateTime now) {
  final ms = at.difference(now).inMilliseconds;
  final m = ms <= 0 ? 0 : (ms / 60000).round();
  if (m < 60) return '${m}m';
  if (m < 1440) return '${m ~/ 60}h ${m % 60}m';
  return '${m ~/ 1440}d ${(m % 1440) ~/ 60}h';
}

/// "resets in 2h 10m"; null without a reset time.
String? resetsIn(DateTime? at, DateTime now) => at == null ? null : 'resets in ${formatUntil(at, now)}';

/// A process's bar and value, 0..100: CPU as a share of the whole computer
/// (`cpu / cores`, clamped; FEATURE_MAP MET-1 default) or memory as a share
/// of the RAM. Null while unknown (first reading).
int? processPercent(ProcRow r, String by, SysSample? sys) {
  if (by == 'mem') {
    final total = sys?.memTotal;
    if (total == null || total <= 0) return null;
    return sharePercent(r.mem / total);
  }
  final c = r.cpu;
  if (c == null) return null;
  final cores = sys?.cores ?? 0;
  return sharePercent(cores > 0 ? c / cores : c);
}

String _count(int n, String what) => '$n $what${n == 1 ? '' : 's'}';

/// The P5b line under the context bar, from the chat's `meta`:
/// "9 agents running in the workflow" (agents of the running workflows,
/// `wfs[].ag`), "2 agents running in 3 workflows", and the background
/// agents (`bg`, k = agent): "1 agent running in the background". Null when
/// none runs.
String? agentsLine(Json? meta) {
  if (meta == null) return null;
  final wfs = meta['wfs'];
  var wfCount = 0, wfAgents = 0;
  if (wfs is List) {
    for (final w in wfs) {
      if (w is! Map) continue;
      wfCount++;
      final ag = w['ag'];
      if (ag is List) wfAgents += ag.length;
    }
  }
  var bgAgents = 0;
  final bg = meta['bg'];
  if (bg is List) {
    for (final r in bg) {
      if (r is Map && r['k'] == 'agent') bgAgents++;
    }
  }
  final parts = <String>[
    if (wfCount == 1) '${_count(wfAgents, 'agent')} running in the workflow',
    if (wfCount > 1) '${_count(wfAgents, 'agent')} running in $wfCount workflows',
    if (bgAgents > 0) '${_count(bgAgents, 'agent')} running in the background',
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}
