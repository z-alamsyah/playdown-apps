// Meter pieces shared by the live P7b tab, P5b and the T4 panel: copies of
// the already-matched private widgets of
// lib/screens/phone_c/widgets/computer_detail.dart (ring gauge, legend,
// limit line) so the live screens keep the golden look.
//
// Owner: W5-A (meters).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/tokens.dart';
import '../../../data/mock/fixtures.dart';
import '../../../screens/phone_c/widgets/common.dart' show pcCss;
import '../../../ui/chrome/chrome.dart';
import '../../computers/ui/providers.dart' show arrivingComputerProvider, computerActionsProvider, offlineComputerProvider;
import '../data/meter_format.dart' show meterNa;
import '../data/meter_providers.dart';

/// `.ring` + `.rcap`: 124px ring with value + label, caption and state.
/// [percent] null draws an empty ring with "n/a".
class MeterRingGauge extends StatelessWidget {
  const MeterRingGauge({
    super.key,
    required this.percent,
    required this.label,
    required this.caption,
    required this.sub,
  });

  final int? percent;
  final String label;
  final String caption;
  final String sub;

  @override
  Widget build(BuildContext context) {
    final p = percent;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: PdSize.ring,
          height: PdSize.ring,
          child: Stack(
            children: [
              PdRing(percent: p ?? 0, valueText: ''),
              Positioned.fill(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(p == null ? meterNa : '$p%', style: pcCss(PdText.ringValue)),
                    Text(label, style: pcCss(PdText.small)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(caption, style: pcCss(PdText.where.copyWith(color: PdColors.text))),
        Text(sub, style: pcCss(PdText.small.copyWith(fontSize: PdFontSize.s11_5))),
      ],
    );
  }
}

/// The colour legend under the rings (Normal <60% · Busy 60–85% · High >85%).
class MeterLegend extends StatelessWidget {
  const MeterLegend({super.key});

  @override
  Widget build(BuildContext context) {
    // Measured: the legend sits 1px higher and is 2px shorter than the CSS
    // suggests (top 9, 13px line), with the dots above the text centre.
    final style = PdText.small.copyWith(fontSize: PdFontSize.s11_5, height: 13 / 11.5);
    const colors = [PdColors.ok, PdColors.warn, PdColors.danger];
    return Padding(
      padding: const EdgeInsets.only(top: 9),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < Mock.meterLegend.length; i++) ...[
            if (i > 0) const SizedBox(width: 12),
            Transform.translate(
              offset: const Offset(0, -1),
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: colors[i], shape: BoxShape.circle),
              ),
            ),
            const SizedBox(width: 5),
            Text(Mock.meterLegend[i], style: style),
          ],
        ],
      ),
    );
  }
}

/// "label ........ value" (CSS flex row, both at the top of the line).
class MeterLimitLine extends StatelessWidget {
  const MeterLimitLine({super.key, required this.label, required this.value, required this.style, required this.small});

  final String label;
  final String value;
  final TextStyle style;
  final TextStyle small;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: Text(label, style: style)),
      Text(value, style: small),
    ],
  );
}

/// A small muted note line inside a meter card ("Reading…", "macOS only for
/// now.", a stop's result).
class MeterNote extends StatelessWidget {
  const MeterNote(this.text, {super.key, this.top = 6, this.color});

  final String text;
  final double top;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: top),
    child: Text(text, style: pcCss(PdText.small.copyWith(color: color))),
  );
}

/// A line that clears itself after [hold] (a stop's result, a login note).
mixin MeterFlashState<T extends StatefulWidget> on State<T> {
  String? flashText;
  Timer? _flashTimer;

  static const hold = Duration(milliseconds: 3500);

  void flash(String text) {
    if (!mounted) return;
    _flashTimer?.cancel();
    setState(() => flashText = text);
    _flashTimer = Timer(hold, () {
      if (mounted) setState(() => flashText = null);
    });
  }

  @override
  void dispose() {
    _flashTimer?.cancel();
    super.dispose();
  }
}

/// Over the meters of an offline computer: since when they stand still.
class MeterOfflineBar extends ConsumerWidget {
  const MeterOfflineBar({super.key, required this.computer, this.at, this.fetching = false, this.margin = const EdgeInsets.only(bottom: PdSpace.s8)});

  final String computer;
  final DateTime? at;

  /// Readings of before are shown until the first one arrives.
  final bool fetching;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offline = ref.watch(offlineComputerProvider(computer));
    final arriving = ref.watch(arrivingComputerProvider(computer));
    if (offline == null) return PdFetchLine(fetching || arriving);
    return PdOfflineBar(
      busy: arriving,
      offline.line(shown: 'Last updated', at: at),
      margin: margin,
      onReconnect: () => ref.read(computerActionsProvider).retry(computer),
    );
  }
}

/// Readings that stand still (the computer is offline) are dimmed.
class MeterStill extends StatelessWidget {
  const MeterStill({super.key, required this.child});

  static List<Widget> all(bool still, List<Widget> children) =>
      still ? [for (final c in children) MeterStill(child: c)] : children;

  final Widget child;

  @override
  Widget build(BuildContext context) => Opacity(opacity: .6, child: child);
}

/// Rebuilds [builder] with the time now, every [every] (running time and
/// "resets in" count on). [tick] false draws once (mock data: no timer).
class MeterClock extends ConsumerStatefulWidget {
  const MeterClock({super.key, required this.builder, this.tick = true, this.every = const Duration(seconds: 15)});

  final Widget Function(BuildContext context, DateTime now) builder;
  final bool tick;
  final Duration every;

  @override
  ConsumerState<MeterClock> createState() => _MeterClockState();
}

class _MeterClockState extends ConsumerState<MeterClock> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _arm();
  }

  @override
  void didUpdateWidget(MeterClock old) {
    super.didUpdateWidget(old);
    if (old.tick != widget.tick || old.every != widget.every) _arm();
  }

  void _arm() {
    _timer?.cancel();
    _timer = widget.tick ? Timer.periodic(widget.every, (_) => setState(() {})) : null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, ref.read(meterClockProvider).now());
}
