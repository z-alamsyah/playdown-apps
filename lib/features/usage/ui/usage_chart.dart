// Bars over time, on screen and off screen on top of each other. A touch (or
// a drag along it) picks a step.

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';

/// Told apart also with a colour-vision deficiency, on every theme's
/// background (checked for dark, dimmed and light); so not the accent.
abstract final class UsageColors {
  static const front = Color(0xFF388BFD);
  static const back = Color(0xFFD9772B);
}

/// The next round number for the top of the axis: 1, 2 or 5 and zeros, in
/// steps of [unit] (1024 for bytes, 60 for seconds and minutes).
double niceTop(double v, {double unit = 1000}) {
  if (v <= 0) return 1;
  var scale = 1.0;
  while (v / scale > unit / 2) {
    scale *= unit;
  }
  while (v / scale < 1 / unit) {
    scale /= unit;
  }
  final ten = math.pow(10, (math.log(v / scale) / math.ln10).floor()).toDouble();
  for (final m in [1, 2, 5, 10]) {
    if (v / scale <= m * ten * 1.0001) return m * ten * scale;
  }
  return v;
}

class UsageBars extends StatelessWidget {
  const UsageBars({
    super.key,
    required this.bars,
    required this.top,
    required this.topLabel,
    required this.times,
    required this.picked,
    required this.onPick,
    required this.label,
  });

  /// (on screen, off screen) per step.
  final List<(double, double)> bars;
  final double top;
  final String topLabel;

  /// Under the left edge, the middle and the right edge.
  final (String, String, String) times;
  final int? picked;
  final ValueChanged<int?> onPick;

  /// For screen readers.
  final String label;

  static const height = 96.0;

  @override
  Widget build(BuildContext context) {
    final small = PdText.small.copyWith(fontSize: PdFontSize.s11, color: PdColors.muted);
    return Semantics(
      label: label,
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(topLabel, style: small),
            const SizedBox(height: 2),
            LayoutBuilder(
              builder: (context, box) {
                void pick(Offset at, {bool tap = false}) {
                  final i = (at.dx / box.maxWidth * bars.length).floor().clamp(0, bars.length - 1);
                  // A tap on the picked one lets it go.
                  onPick(tap && i == picked ? null : i);
                }

                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (d) => pick(d.localPosition, tap: true),
                  onHorizontalDragStart: (d) => pick(d.localPosition),
                  onHorizontalDragUpdate: (d) => pick(d.localPosition),
                  child: RepaintBoundary(
                    child: CustomPaint(
                      size: Size(box.maxWidth, height),
                      painter: _BarsPainter(bars, top, picked, PdColors.border),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [for (final t in [times.$1, times.$2, times.$3]) Text(t, style: small)],
            ),
          ],
        ),
      ),
    );
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter(this.bars, this.top, this.picked, this.grid);

  final List<(double, double)> bars;
  final double top;
  final int? picked;
  final Color grid;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()..color = grid;
    for (final y in [0.0, size.height / 2, size.height - 1]) {
      canvas.drawRect(Rect.fromLTWH(0, y, size.width, 1), line);
    }
    final w = size.width / bars.length;
    final gap = w > 5 ? 2.0 : 1.0;
    final room = size.height - 1;
    for (var i = 0; i < bars.length; i++) {
      final (a, b) = bars[i];
      if (a + b <= 0) continue;
      final x = i * w + gap / 2;
      final dim = picked != null && picked != i ? .35 : 1.0;
      // Something, however little, stays visible.
      var ha = a <= 0 ? 0.0 : math.max(1.0, a / top * room);
      final hb = b <= 0 ? 0.0 : math.max(1.0, b / top * room);
      final split = ha > 4 && hb > 0 ? 1.0 : 0.0;
      void bar(double bottom, double h, Color c, bool end) {
        if (h <= 0) return;
        final r = end ? Radius.circular(math.min(3, math.min(h, (w - gap) / 2))) : Radius.zero;
        canvas.drawRRect(
          RRect.fromRectAndCorners(Rect.fromLTWH(x, bottom - h, w - gap, h), topLeft: r, topRight: r),
          Paint()..color = c.withValues(alpha: dim),
        );
      }

      bar(room, ha - split, UsageColors.front, hb == 0);
      bar(room - ha, hb, UsageColors.back, true);
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.bars != bars || old.top != top || old.picked != picked || old.grid != grid;
}
