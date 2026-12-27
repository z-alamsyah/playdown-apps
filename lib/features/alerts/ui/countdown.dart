// The green timer line of a "finished" banner / toast: counts the remaining
// time down to 0. Closing at 0 is the alert center's job (its own timer), so
// a paused animation never keeps a banner up.
//
// Owner: W6-A (alerts + banners).

import 'dart:async';

import 'package:flutter/widgets.dart';

import '../data/alert_models.dart';

/// Remaining fraction [start] (0..1) running down to 0 over [left].
@immutable
class AlertCountdown {
  const AlertCountdown({required this.start, required this.left});

  /// From a live alert at [now].
  static AlertCountdown? of(InAppAlert a, DateTime Function() now) {
    final end = a.expiresAt;
    if (end == null) return null;
    final t = now();
    final left = end.difference(t);
    return AlertCountdown(start: a.remainingAt(t) ?? 0, left: left.isNegative ? Duration.zero : left);
  }

  final double start;
  final Duration left;

  @override
  bool operator ==(Object other) => other is AlertCountdown && other.start == start && other.left == left;

  @override
  int get hashCode => Object.hash(start, left);
}

class AlertCountdownBuilder extends StatefulWidget {
  const AlertCountdownBuilder({super.key, required this.countdown, required this.builder, this.onDone});

  final AlertCountdown countdown;
  final Widget Function(BuildContext context, double progress) builder;

  /// Called once at 0 (the mock T3e toast closes itself this way).
  final VoidCallback? onDone;

  @override
  State<AlertCountdownBuilder> createState() => _AlertCountdownBuilderState();
}

class _AlertCountdownBuilderState extends State<AlertCountdownBuilder> {
  /// Ten steps a second. An animation would have the whole screen drawn 60
  /// times a second for a thin line, which a slow tablet feels everywhere.
  static const _step = Duration(milliseconds: 100);

  late final Duration _total = widget.countdown.left;
  Duration _gone = Duration.zero;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (_total <= Duration.zero) {
      scheduleMicrotask(() {
        if (mounted) widget.onDone?.call();
      });
      return;
    }
    _timer = Timer.periodic(_step, (t) {
      _gone += _step;
      if (_gone >= _total) t.cancel();
      setState(() {});
      if (_gone >= _total) widget.onDone?.call();
    });
  }

  // A rebuild of the list hands a fresh countdown for the same alert: the
  // running one keeps going (each alert has its own keyed state).

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = _gone >= _total ? 0.0 : 1 - _gone.inMilliseconds / _total.inMilliseconds;
    return widget.builder(context, widget.countdown.start * left);
  }
}
