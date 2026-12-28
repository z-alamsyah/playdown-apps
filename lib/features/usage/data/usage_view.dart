// Readings → what the Resource usage page draws: a row of equal steps of
// time, and the totals on screen and off screen.

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'usage_log.dart';

enum UsageRange {
  hour('1 hour', Duration(hours: 1), Duration(minutes: 1)),
  day('24 hours', Duration(days: 1), Duration(minutes: 30)),
  week('7 days', Duration(days: 7), Duration(hours: 3));

  const UsageRange(this.label, this.length, this.step);

  final String label;
  final Duration length;
  final Duration step;

  int get steps => length.inMilliseconds ~/ step.inMilliseconds;
}

/// What was used on screen, or off screen.
class UsagePart {
  double cpu = 0; // ms
  double rx = 0, tx = 0;
  double time = 0; // ms the app ran
  int peak = 0; // most memory seen
  double _mem = 0, _memTime = 0;

  double get net => rx + tx;

  /// Memory on average, over the time it was known.
  int get mem => _memTime == 0 ? 0 : _mem ~/ _memTime;

  /// Of one core, 0..100 (more with several cores at work).
  double get percent => time == 0 ? 0 : cpu / time * 100;

  void _add(UsageRow r, double share, {required bool mem}) {
    cpu += r.cpu * share;
    rx += (r.rx ?? 0) * share;
    tx += (r.tx ?? 0) * share;
    final t = r.length * share;
    time += t;
    if (!mem || r.mem == 0) return;
    peak = math.max(peak, r.mem);
    _mem += r.mem * t;
    _memTime += t;
  }
}

class UsageStep {
  UsageStep(this.start, this.end);

  final DateTime start, end;
  final front = UsagePart();
  final back = UsagePart();
}

@immutable
class UsageView {
  const UsageView(this.range, this.steps, this.front, this.back, {required this.network});

  final UsageRange range;
  final List<UsageStep> steps;
  final UsagePart front, back;

  /// Whether the system counts traffic per app.
  final bool network;

  bool get isEmpty => front.time + back.time == 0;

  /// A reading this long is of an app that was asleep: its memory is of the
  /// end, not of all the time before.
  static const _asleep = Duration(minutes: 5);

  /// The first moment shown: whole steps, the last one still going on.
  static DateTime from(UsageRange range, DateTime now) {
    final step = range.step.inMilliseconds, zone = now.timeZoneOffset.inMilliseconds;
    final end = ((now.millisecondsSinceEpoch + zone) ~/ step + 1) * step - zone;
    return DateTime.fromMillisecondsSinceEpoch(end - range.steps * step);
  }

  static UsageView of(UsageRange range, List<UsageRow> rows, DateTime now) {
    final step = range.step.inMilliseconds, start = from(range, now).millisecondsSinceEpoch;
    DateTime at(int i) => DateTime.fromMillisecondsSinceEpoch(start + i * step);
    final steps = [for (var i = 0; i < range.steps; i++) UsageStep(at(i), at(i + 1))];
    final front = UsagePart(), back = UsagePart();
    var network = false;
    for (final r in rows) {
      if (r.rx != null) network = true;
      final a = math.max(r.start, start), b = math.min(r.end, start + range.steps * step);
      if (b <= a) continue;
      final awake = r.length <= _asleep.inMilliseconds;
      (r.front ? front : back)._add(r, (b - a) / r.length, mem: awake);
      final last = (b - 1 - start) ~/ step;
      for (var i = (a - start) ~/ step; i <= last; i++) {
        final share = (math.min(b, start + (i + 1) * step) - math.max(a, start + i * step)) / r.length;
        (r.front ? steps[i].front : steps[i].back)._add(r, share, mem: awake || i == last);
      }
      if (!awake) (r.front ? front : back).peak = math.max((r.front ? front : back).peak, r.mem);
    }
    return UsageView(range, steps, front, back, network: network);
  }
}
