// Meters: rings (big + small), meter bars, mini bars, progress bar, meter
// card, stat tiles, process rows and the colour legend.
//
// Colour rule (P7b): green < 60, amber 60–85, red > 85 ([pdMeterColor]).
// Mockup CSS: .ring, .ring.sm, .rings, .rcap, .legend, .bar, .minibar,
// .prog, .mcard, .stat, .proc.
// Owner: chrome components agent.

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import 'common.dart';

/// From one reading to the next: short, and never empty in between.
abstract final class PdMeterMotion {
  static const duration = Duration(milliseconds: 80);
}

/// Moves a value and its colour to each new reading. The first one is drawn
/// at once.
class _Moving extends StatelessWidget {
  const _Moving({required this.value, required this.color, required this.builder});

  final double value;
  final Color color;
  final Widget Function(double value, Color color) builder;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: value),
        duration: PdMeterMotion.duration,
        builder: (_, v, _) => TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: color),
          duration: PdMeterMotion.duration,
          builder: (_, c, _) => builder(v, c ?? color),
        ),
      );
}

/// `.prog`: 4px progress bar (--highest track, --primary fill).
class PdProgressBar extends StatelessWidget {
  const PdProgressBar(this.value, {super.key, this.color = PdColors.primary});

  /// 0..1.
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) => _Bar(
        value: value,
        height: PdSize.progress,
        radius: PdRadius.r2,
        color: color,
        fillRadius: PdRadius.r2,
      );
}

/// `.bar`: 8px meter bar, margin `6px 0 2px`. Fill colour follows the
/// meter rule unless [color] is given.
class PdMeterBar extends StatelessWidget {
  const PdMeterBar(
    this.percent, {
    super.key,
    this.color,
    this.margin = const EdgeInsets.only(top: PdSpace.s6, bottom: PdSpace.s2),
  });

  /// 0..100.
  final num percent;
  final Color? color;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) => Padding(
        padding: margin,
        child: _Bar(
          value: percent / 100,
          height: PdSize.meterBar,
          radius: PdRadius.r4,
          color: color ?? pdMeterColor(percent),
        ),
      );
}

/// `.minibar`: 54x6 bar next to a process.
class PdMiniBar extends StatelessWidget {
  const PdMiniBar(this.percent, {super.key, this.color});

  final num percent;
  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: PdSize.minibarWidth,
        child: _Bar(
          value: percent / 100,
          height: PdSize.minibarHeight,
          radius: PdRadius.r3,
          color: color ?? pdMeterColor(percent),
        ),
      );
}

class _Bar extends StatelessWidget {
  const _Bar({
    required this.value,
    required this.height,
    required this.radius,
    required this.color,
    this.fillRadius = 0,
  });

  final double value;
  final double height;
  final double radius;
  final Color color;
  final double fillRadius;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Container(
          height: height,
          color: PdColors.highest,
          alignment: Alignment.centerLeft,
          child: _Moving(
            value: value.clamp(0.0, 1.0).toDouble(),
            color: color,
            builder: (value, color) => FractionallySizedBox(
              widthFactor: value,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(fillRadius),
                ),
              ),
            ),
          ),
        ),
      );
}

/// `.ring` (124px, stroke 11/100) and `.ring.sm` (84px, stroke 10/100).
/// The arc starts at 12 o'clock, round caps, colour by the meter rule.
class PdRing extends StatelessWidget {
  const PdRing({
    super.key,
    required this.percent,
    this.small = false,
    this.label,
    this.valueText,
    this.color,
  });

  /// 0..100.
  final num percent;
  final bool small;

  /// Muted line under the value inside the ring (big ring: "CPU").
  final String? label;

  /// Defaults to "23%".
  final String? valueText;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final size = small ? PdSize.ringSmall : PdSize.ring;
    final stroke = (small ? PdSize.ringSmallStroke : PdSize.ringStroke) * size / 100;
    return SizedBox(
      width: size,
      height: size,
      child: _Moving(
        value: (percent / 100).clamp(0.0, 1.0).toDouble(),
        color: color ?? pdMeterColor(percent),
        builder: (fraction, color) => CustomPaint(
          painter: _RingPainter(
            fraction: fraction,
            stroke: stroke,
            radius: 42 * size / 100,
            color: color,
          ),
          child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(valueText ?? '${percent.round()}%',
                  style: small ? PdText.ringValueSmall : PdText.ringValue),
              if (label != null) Text(label!, style: PdText.small),
            ],
          ),
        ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.fraction,
    required this.stroke,
    required this.radius,
    required this.color,
  });

  final double fraction;
  final double stroke;
  final double radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final track = Paint()
      ..color = PdColors.highest
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawCircle(c, radius, track);
    if (fraction <= 0) return;
    final fg = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(Rect.fromCircle(center: c, radius: radius), -math.pi / 2,
        2 * math.pi * fraction, false, fg);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.fraction != fraction || old.stroke != stroke || old.radius != radius || old.color != color;
}

/// A ring with its `.rcap` caption below (12.5px, optional muted 11.5px
/// second line).
class PdRingGauge extends StatelessWidget {
  const PdRingGauge({
    super.key,
    required this.percent,
    this.small = false,
    this.label,
    this.caption,
    this.captionSub,
  });

  final num percent;
  final bool small;
  final String? label;
  final String? caption;
  final String? captionSub;

  @override
  Widget build(BuildContext context) {
    final capStyle = PdText.where.copyWith(color: PdColors.text);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        PdRing(percent: percent, small: small, label: label),
        if (caption != null) ...[
          const SizedBox(height: PdSpace.s6),
          Text(caption!, style: capStyle, textAlign: TextAlign.center),
          if (captionSub != null)
            Text(captionSub!,
                style: PdText.small.copyWith(fontSize: PdFontSize.s11_5),
                textAlign: TextAlign.center),
        ],
      ],
    );
  }
}

/// `.rings`: gauges spread with `justify-content: space-around`, padding
/// `6px 0 4px`.
class PdRings extends StatelessWidget {
  const PdRings({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: PdSpace.s6, bottom: PdSpace.s4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      );
}

/// `.legend`: centred colour dots with labels, 11.5px muted, 10px above.
class PdMeterLegend extends StatelessWidget {
  const PdMeterLegend({super.key, required this.items});

  /// (dot colour, label), e.g. (PdColors.ok, 'Normal <60%').
  final List<(Color, String)> items;

  @override
  Widget build(BuildContext context) {
    final style = PdText.small.copyWith(fontSize: PdFontSize.s11_5);
    return Padding(
      padding: const EdgeInsets.only(top: PdSpace.s10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(width: PdSpace.s12),
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: items[i].$1, shape: BoxShape.circle),
            ),
            const SizedBox(width: PdSpace.s5),
            Text(items[i].$2, style: style),
          ],
        ],
      ),
    );
  }
}

/// `.mcard`: meter card with an `h4` header (13px semibold muted) and an
/// optional right part ([trailing] text in --text, or any [trailingWidget]).
class PdMeterCard extends StatelessWidget {
  const PdMeterCard({
    super.key,
    this.title,
    this.trailing,
    this.trailingWidget,
    required this.children,
    this.margin = const EdgeInsets.only(bottom: PdSpace.s8),
  });

  final String? title;
  final String? trailing;
  final Widget? trailingWidget;
  final List<Widget> children;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      padding: const EdgeInsets.symmetric(horizontal: PdSpace.s14, vertical: PdSpace.s12),
      decoration: BoxDecoration(
        color: PdColors.elev,
        borderRadius: BorderRadius.circular(PdRadius.r16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(bottom: PdSpace.s6),
              child: Row(
                children: [
                  Expanded(child: Text(title!, style: PdText.meterTitle)),
                  if (trailing != null)
                    Text(trailing!,
                        style: PdText.meterTitle.copyWith(
                            color: PdColors.text, fontWeight: FontWeight.w500)),
                  ?trailingWidget,
                ],
              ),
            ),
          ...children,
        ],
      ),
    );
  }
}

/// A "label ............ value" line above a meter bar (13.5px; value may be
/// coloured, e.g. "68%" in --warn).
class PdMeterLine extends StatelessWidget {
  const PdMeterLine({
    super.key,
    required this.label,
    required this.value,
    this.valueColor,
    this.small = false,
    this.fontSize = PdFontSize.s13_5,
  });

  final String label;
  final String value;
  final Color? valueColor;

  /// Value drawn as `.small` (12px muted) instead of the line size.
  final bool small;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final base = PdText.body.copyWith(fontSize: fontSize);
    return Row(
      children: [
        Expanded(child: Text(label, style: base)),
        Text(value,
            style: small
                ? PdText.small.copyWith(color: valueColor)
                : base.copyWith(color: valueColor ?? PdColors.text)),
      ],
    );
  }
}

/// `.stat`: equal tiles with a big value and a small label.
class PdStatTiles extends StatelessWidget {
  const PdStatTiles({
    super.key,
    required this.tiles,
    this.background = PdColors.elev,
    this.padding = const EdgeInsets.fromLTRB(PdSpace.s16, 0, PdSpace.s16, PdSpace.s12),
  });

  /// (value, label), e.g. ('240k', 'tokens').
  final List<(String, String)> tiles;

  /// P5b draws them on --highest inside a meter card.
  final Color background;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Padding(
        padding: padding,
        child: Row(
          children: [
            for (var i = 0; i < tiles.length; i++) ...[
              if (i > 0) const SizedBox(width: PdSpace.s8),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12, vertical: PdSpace.s10),
                  decoration: BoxDecoration(
                    color: background,
                    borderRadius: BorderRadius.circular(PdRadius.r12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tiles[i].$1, style: PdText.statValue, maxLines: 1),
                      Text(tiles[i].$2, style: PdText.statLabel, maxLines: 1),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      );
}

/// `.proc`: process row (mono name, optional mini bar, value). Values of 60%
/// and more are coloured by the meter rule; lower values stay muted.
class PdProcessRow extends StatelessWidget {
  const PdProcessRow({
    super.key,
    required this.name,
    required this.percent,
    this.showBar = true,
    this.first = false,
    this.onLongPress,
  });

  final String name;
  final num percent;
  final bool showBar;

  /// The first row has no top border.
  final bool first;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    // `.proc .v` (muted) outranks `.t-warn` in the mockup CSS, so the value
    // stays muted at any level; only the mini bar is coloured.
    const vColor = PdColors.muted;
    return GestureDetector(
      onLongPress: onLongPress,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: PdSpace.s6),
        decoration: BoxDecoration(
          border: first ? null : const Border(top: BorderSide(color: PdColors.border)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(name,
                  style: PdText.processName.copyWith(height: pdMonoLineHeight),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  softWrap: false),
            ),
            if (showBar) ...[const SizedBox(width: PdSpace.s8), PdMiniBar(percent)],
            const SizedBox(width: PdSpace.s8),
            SizedBox(
              width: PdSize.processValueWidth,
              child: Text('${percent.round()}%',
                  textAlign: TextAlign.right,
                  style: PdText.where.copyWith(color: vColor)),
            ),
          ],
        ),
      ),
    );
  }
}
