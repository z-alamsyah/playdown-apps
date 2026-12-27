// Meter pieces shared by the live P7b tab, P5b and the T4 panel: copies of
// the already-matched private widgets of
// lib/screens/phone_c/widgets/computer_detail.dart (ring gauge, legend,
// "CPU ▾" label, limit line, process row) so the live screens keep the
// golden look, plus the two-step stop of a process and the sort menu.
//
// Owner: W5-A (meters).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../data/mock/fixtures.dart';
import '../../../screens/phone_c/widgets/common.dart' show pcCss, pcCssLine;
import '../../../ui/chrome/chrome.dart';
import '../../computers/ui/providers.dart' show arrivingComputerProvider, computerActionsProvider, offlineComputerProvider;
import '../data/meter_actions.dart';
import '../data/meter_engine.dart' show MeterError;
import '../data/meter_format.dart' show meterNa;
import '../data/meter_providers.dart';
import '../data/meter_wire.dart';
import '../meter_texts.dart';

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

/// "CPU ▾" / "RAM ▾": Roboto has no U+25BE glyph, so the ▾ is painted (a
/// 4.2px wide triangle, 5px after the text; measured on 17-P7b.png).
class MeterSortLabel extends StatelessWidget {
  const MeterSortLabel({super.key, required this.by, this.onTap});

  /// 'cpu' or 'mem'.
  final String by;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final s = pcCss(PdText.small.copyWith(color: PdColors.primary, fontWeight: FontWeight.w500));
    final label = (by == 'mem' ? MeterTexts.sortLabel('mem') : Mock.topProcessesSort).replaceAll('▾', '').trim();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: s),
          const SizedBox(width: 5),
          SizedBox(
            width: 5,
            height: pcCssLine(PdFontSize.s12),
            child: const CustomPaint(painter: _SmallDownTriangle()),
          ),
        ],
      ),
    );
  }
}

class _SmallDownTriangle extends CustomPainter {
  const _SmallDownTriangle();

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 6)
      ..lineTo(4.2, 6)
      ..lineTo(2.1, 9.8)
      ..close();
    canvas.drawPath(path, Paint()..color = PdColors.primary);
  }

  @override
  bool shouldRepaint(_SmallDownTriangle oldDelegate) => false;
}

/// `.proc`: mono name, coloured minibar, value in --muted. Long press = stop
/// the process (two steps, full access only); null [onLongPress] = none.
class MeterProcessRow extends StatelessWidget {
  const MeterProcessRow({super.key, required this.name, required this.percent, this.first = false, this.onLongPress});

  final String name;

  /// Null on the first reading ("n/a").
  final int? percent;
  final bool first;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final mono = PdText.processName.copyWith(height: 15 / 12.5);
    final p = percent;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: onLongPress,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(
          border: first ? null : const Border(top: BorderSide(color: PdColors.border)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(name, style: mono, maxLines: 1, overflow: TextOverflow.ellipsis, softWrap: false),
            ),
            const SizedBox(width: 8),
            PdMiniBar(p ?? 0),
            const SizedBox(width: 8),
            SizedBox(
              width: PdSize.processValueWidth,
              child: Text(p == null ? meterNa : '$p%', textAlign: TextAlign.right, style: pcCss(PdText.where)),
            ),
          ],
        ),
      ),
    );
  }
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

/// Opens the "CPU ▾" menu (CPU / RAM) under [anchor].
Future<void> showMeterSortMenu(BuildContext anchor, WidgetRef ref, String computer, String by) {
  final box = anchor.findRenderObject() as RenderBox?;
  final origin = box?.localToGlobal(Offset.zero) ?? Offset.zero;
  final size = box?.size ?? Size.zero;
  final width = MediaQuery.sizeOf(anchor).width;
  return showPdMenu(
    anchor,
    right: (width - origin.dx - size.width).clamp(8.0, width),
    top: origin.dy + size.height + 4,
    entries: [
      PdMenuEntry.item(
        icon: by == 'cpu' ? PdIcons.check : PdIcons.speed,
        label: MeterTexts.byCpu,
        onTap: () => unawaited(ref.read(meterActionsProvider).setProcsBy(computer, 'cpu')),
      ),
      PdMenuEntry.item(
        icon: by == 'mem' ? PdIcons.check : PdIcons.speed,
        label: MeterTexts.byRam,
        onTap: () => unawaited(ref.read(meterActionsProvider).setProcsBy(computer, 'mem')),
      ),
    ],
  );
}

/// Stop a process, step 2 (the long press was step 1): a confirm dialog
/// ("Stop node?" → Stop; "Force quit node?" once it did not quit when
/// asked), then `kill_process`. [flash] gets the result line ("Asked node to
/// quit.", "Force quit node.", or the computer's error text).
Future<void> confirmStopProcess(
  BuildContext context,
  WidgetRef ref, {
  required String computer,
  required ProcRow row,
  required void Function(String text) flash,
}) async {
  final actions = ref.read(meterActionsProvider);
  final force = actions.forceable(computer, row);
  final ok = await showPdConfirm<bool>(
    context,
    title: force ? MeterTexts.forceTitle(row.name) : MeterTexts.stopTitle(row.name),
    message: force ? MeterTexts.forceBody : MeterTexts.stopBody,
    actions: [
      const PdDialogAction(MeterTexts.cancel, false),
      PdDialogAction(force ? MeterTexts.forceQuit : MeterTexts.stop, true, danger: true),
    ],
  );
  if (ok != true) return;
  try {
    await actions.stop(computer, row, force: force);
    flash(force ? MeterTexts.forcedQuit(row.name) : MeterTexts.askedToQuit(row.name));
  } on MeterError catch (e) {
    final t = e.text;
    flash(t.isEmpty ? t : '${t[0].toUpperCase()}${t.substring(1)}${t.endsWith('.') ? '' : '.'}');
  }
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
