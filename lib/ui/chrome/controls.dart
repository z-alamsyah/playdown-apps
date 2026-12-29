// Small form controls drawn exactly like the mockup: segmented control,
// switch, radio, checkbox, the stepped effort slider and a plain value
// slider.
//
// Mockup CSS: .seg, .seg.sm, .sw, .sw.on, .radio, .row.sel .radio, .check,
// .check.on, .slider, .slider-l (P4d), T6b text-size slider.
// Owner: chrome components agent.

import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';

/// One `.seg div`.
class PdSegment {
  const PdSegment(this.label, {this.icon});

  final String label;

  /// 16px icon before the label.
  final IconData? icon;
}

/// `.seg`: outlined segmented control (radius 20, 1px --outline, dividers),
/// selected segment tonal. [small] = `.seg.sm` (34px, 12.5px, no margin).
class PdSegmented extends StatelessWidget {
  const PdSegmented({
    super.key,
    required this.segments,
    required this.selected,
    this.onChanged,
    this.small = false,
    this.width,
    this.margin,
  });

  final List<PdSegment> segments;
  final int selected;
  final ValueChanged<int>? onChanged;
  final bool small;

  /// Fixed width (`.seg.sm` defaults to 260 in CSS; screens override).
  final double? width;

  /// Default `4px 24px 0` (normal) / zero (small).
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final h = small ? 34.0 : PdSize.segment;
    final base = small ? PdText.segment.copyWith(fontSize: PdFontSize.s12_5) : PdText.segment;
    return Container(
      width: width,
      margin: margin ??
          (small ? EdgeInsets.zero : const EdgeInsets.fromLTRB(PdSpace.s24, PdSpace.s4, PdSpace.s24, 0)),
      decoration: BoxDecoration(
        border: Border.all(color: PdColors.outline),
        borderRadius: BorderRadius.circular(PdRadius.r20),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(PdRadius.r20 - 1),
        child: Row(
          children: [
            for (var i = 0; i < segments.length; i++)
              Expanded(
                // One node per segment that reads as a choice in a group,
                // with its selected state (TalkBack: "selected").
                child: Semantics(
                  container: true,
                  button: true,
                  inMutuallyExclusiveGroup: true,
                  selected: i == selected,
                  enabled: onChanged != null,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onChanged == null ? null : () => onChanged!(i),
                    child: Container(
                      height: h,
                      decoration: BoxDecoration(
                        color: i == selected ? PdColors.sc : null,
                        border: i == 0 ? null : const Border(left: BorderSide(color: PdColors.outline)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (segments[i].icon != null) ...[
                            Icon(segments[i].icon,
                                size: 16, color: i == selected ? PdColors.onPc : PdColors.text),
                            const SizedBox(width: PdSpace.s6),
                          ],
                          Flexible(
                            child: Text(segments[i].label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: base.copyWith(
                                    color: i == selected ? PdColors.onPc : PdColors.text)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// `.sw`: 52x32 switch (off: --highest + --outline knob 16px; on: --primary
/// + --on-primary knob 24px).
class PdSwitch extends StatelessWidget {
  const PdSwitch({super.key, required this.value, this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final knob = value ? 24.0 : 16.0;
    // Reads as a toggle with its state (a row that wraps it in
    // MergeSemantics reads as one toggle).
    return Semantics(
      container: true,
      toggled: value,
      enabled: onChanged != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onChanged == null ? null : () => onChanged!(!value),
        child: Container(
          width: PdSize.switchWidth,
          height: PdSize.switchHeight,
          decoration: BoxDecoration(
            color: value ? PdColors.primary : PdColors.highest,
            borderRadius: BorderRadius.circular(PdSize.switchHeight / 2),
            border: Border.all(color: value ? PdColors.primary : PdColors.outline, width: 2),
          ),
          child: Stack(
            children: [
              Positioned(
                left: value ? 22 : 6,
                top: value ? 2 : 6,
                child: Container(
                  width: knob,
                  height: knob,
                  decoration: BoxDecoration(
                    color: value ? PdColors.onPrimary : PdColors.outline,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ],
          ),
        ),
        ),
    );
  }
}

/// `.radio`: 20px ring; selected = --primary ring with a 4px gap of
/// [surface] and a --primary centre.
class PdRadio extends StatelessWidget {
  const PdRadio({super.key, required this.selected, this.surface = PdColors.elev});

  final bool selected;

  /// Colour of the gap ring (the surface behind the radio).
  final Color surface;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: PdSize.radio,
        height: PdSize.radio,
        child: CustomPaint(painter: _RadioPainter(selected, surface)),
      );
}

class _RadioPainter extends CustomPainter {
  _RadioPainter(this.selected, this.surface);

  final bool selected;
  final Color surface;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    if (!selected) {
      canvas.drawCircle(
          c,
          9,
          Paint()
            ..color = PdColors.outline
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2);
      return;
    }
    canvas.drawCircle(c, 10, Paint()..color = PdColors.primary);
    canvas.drawCircle(c, 8, Paint()..color = surface);
    canvas.drawCircle(c, 4, Paint()..color = PdColors.primary);
  }

  @override
  bool shouldRepaint(_RadioPainter old) => old.selected != selected || old.surface != surface;
}

/// `.check`: 20px square (radius 4); checked = --primary with a
/// --on-primary tick.
class PdCheckbox extends StatelessWidget {
  const PdCheckbox({super.key, required this.checked, this.onChanged});

  final bool checked;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onChanged == null ? null : () => onChanged!(!checked),
      child: Container(
        width: PdSize.radio,
        height: PdSize.radio,
        decoration: BoxDecoration(
          color: checked ? PdColors.primary : null,
          borderRadius: BorderRadius.circular(PdRadius.r4),
          border: Border.all(color: checked ? PdColors.primary : PdColors.outline, width: 2),
        ),
        child: checked ? CustomPaint(painter: _TickPainter()) : null,
      ),
    );
  }
}

class _TickPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    // CSS: 5x10 box at (5,1) inside the 2px border with a 2.5px right +
    // bottom border, rotated 45°. Points below are those corners rotated,
    // in the 16x16 inner box.
    final p = Path()
      ..moveTo(3.08, 6.88)
      ..lineTo(5.73, 9.54)
      ..lineTo(11.92, 3.35);
    canvas.drawPath(
        p,
        Paint()
          ..color = PdColors.onPrimary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.butt
          ..strokeJoin = StrokeJoin.miter);
  }

  @override
  bool shouldRepaint(_TickPainter old) => false;
}

/// `.slider` + `.slider-l` (P4d effort): track with evenly spaced stops; the
/// selected stop is a 22px knob with a soft halo, stops before it are blue.
class PdStepSlider extends StatelessWidget {
  const PdStepSlider({
    super.key,
    required this.labels,
    required this.selected,
    this.onChanged,
  });

  final List<String> labels;

  /// -1 = none (Auto): no fill and no knob; a tap or a drag picks a stop.
  final int selected;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    final n = labels.length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The touch area is the whole strip, not only the 4px track.
        LayoutBuilder(builder: (context, c) {
            const side = PdSpace.s30;
            final w = c.maxWidth - 2 * side;
            double xOf(int i) => n <= 1 ? 0 : w * i / (n - 1);
            void pick(double dx) {
              if (onChanged == null || n < 2) return;
              onChanged!(((dx - side) / w * (n - 1)).round().clamp(0, n - 1));
            }

            final canUp = onChanged != null && selected < n - 1;
            final canDown = onChanged != null && selected > 0;
            // An adjustable value: the stop label, and increase / decrease
            // to the next / previous stop.
            return Semantics(
              container: true,
              slider: true,
              enabled: onChanged != null,
              value: labels.isEmpty ? null : (selected < 0 ? 'Not set' : labels[selected.clamp(0, n - 1)]),
              increasedValue: canUp ? labels[selected + 1] : null,
              decreasedValue: canDown ? labels[selected - 1] : null,
              onIncrease: canUp ? () => onChanged!(selected + 1) : null,
              onDecrease: canDown ? () => onChanged!(selected - 1) : null,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) => pick(d.localPosition.dx),
                onHorizontalDragStart: (d) => pick(d.localPosition.dx),
                onHorizontalDragUpdate: (d) => pick(d.localPosition.dx),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(side, PdSpace.s18, side, PdSpace.s8),
                  child: SizedBox(
                  height: 4,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: PdColors.highest,
                            borderRadius: BorderRadius.circular(PdRadius.r2),
                          ),
                        ),
                      ),
                      if (selected > 0)
                        Positioned(
                        left: 0,
                        top: 0,
                        bottom: 0,
                        width: xOf(selected),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: PdColors.primary,
                            borderRadius: BorderRadius.circular(PdRadius.r2),
                          ),
                        ),
                      ),
                      for (var i = 0; i < n; i++)
                        if (i == selected)
                          Positioned(
                            left: xOf(i) - 11,
                            top: -9,
                            child: Container(
                              width: 22,
                              height: 22,
                              decoration: const BoxDecoration(
                                color: PdColors.primary,
                                shape: BoxShape.circle,
                                boxShadow: [BoxShadow(color: PdColors.sliderHalo, spreadRadius: 4)],
                              ),
                            ),
                          )
                        else
                          Positioned(
                            left: xOf(i) - 6,
                            top: -4,
                            child: Container(
                              width: 12,
                              height: 12,
                              decoration: BoxDecoration(
                                color: i < selected ? PdColors.primary : PdColors.outline,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                    ],
                  ),
                ),
              )),
            );
          }),
        Padding(
          padding: const EdgeInsets.fromLTRB(PdSpace.s18, PdSpace.s6, PdSpace.s18, 0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < n; i++)
                // Labels pick their stop too.
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onChanged == null ? null : () => onChanged!(i),
                  child: Text(labels[i],
                      style: i == selected
                          ? PdText.small.copyWith(
                              fontSize: PdFontSize.s11_5,
                              color: PdColors.text,
                              fontWeight: FontWeight.w600)
                          : PdText.small.copyWith(fontSize: PdFontSize.s11_5)),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// T6b text-size slider: 4px track, --primary fill and a 20px knob.
///
/// The knob stays inside the track's box (its centre is clamped to
/// `[10, width - 10]`), so at the max it does not stick out past the row
/// padding into the system edge-gesture strip (W5V-3). [endInset] adds
/// room after the track (the phone page passes what the gesture strip
/// needs beyond the row padding).
///
/// Accessibility: one adjustable node. [semanticValue] / [increasedValue] /
/// [decreasedValue] and [onIncrease] / [onDecrease] let the caller speak in
/// its own unit (px); without them it reads a percentage and steps 10%.
class PdValueSlider extends StatelessWidget {
  const PdValueSlider({
    super.key,
    required this.value,
    this.onChanged,
    this.width = 150,
    this.endInset = 0,
    this.semanticLabel,
    this.semanticValue,
    this.increasedValue,
    this.decreasedValue,
    this.onIncrease,
    this.onDecrease,
  });

  /// 0..1.
  final double value;
  final ValueChanged<double>? onChanged;

  /// Width of the track.
  final double width;

  /// Extra space after the track (hit area, nothing drawn).
  final double endInset;

  final String? semanticLabel;
  final String? semanticValue;
  final String? increasedValue;
  final String? decreasedValue;
  final VoidCallback? onIncrease;
  final VoidCallback? onDecrease;

  static const knob = 20.0;
  static const knobKey = ValueKey('pd-value-slider-knob');

  @override
  Widget build(BuildContext context) {
    final v = value.clamp(0.0, 1.0);
    void pick(double dx) => onChanged?.call((dx / width).clamp(0.0, 1.0));
    final centre = (width * v).clamp(knob / 2, width - knob / 2);

    String pct(double x) => '${(x * 100).round()}%';
    final custom = semanticValue != null;
    final up = custom ? onIncrease : (onChanged != null && v < 1 ? () => onChanged!((v + .1).clamp(0.0, 1.0)) : null);
    final down = custom ? onDecrease : (onChanged != null && v > 0 ? () => onChanged!((v - .1).clamp(0.0, 1.0)) : null);

    return Semantics(
      container: true,
      slider: true,
      enabled: onChanged != null,
      label: semanticLabel,
      value: custom ? semanticValue : pct(v),
      increasedValue: up == null ? null : (custom ? increasedValue : pct((v + .1).clamp(0.0, 1.0))),
      decreasedValue: down == null ? null : (custom ? decreasedValue : pct((v - .1).clamp(0.0, 1.0))),
      onIncrease: up,
      onDecrease: down,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => pick(d.localPosition.dx),
        onHorizontalDragUpdate: (d) => pick(d.localPosition.dx),
        child: Padding(
          padding: EdgeInsets.only(right: endInset),
          child: SizedBox(
            width: width,
            height: knob,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  top: 8,
                  height: 4,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: PdColors.highest,
                      borderRadius: BorderRadius.circular(PdRadius.r2),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  top: 8,
                  height: 4,
                  width: width * v,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: PdColors.primary,
                      borderRadius: BorderRadius.circular(PdRadius.r2),
                    ),
                  ),
                ),
                Positioned(
                  left: centre - knob / 2,
                  top: 0,
                  child: Container(
                    key: knobKey,
                    width: knob,
                    height: knob,
                    decoration: const BoxDecoration(color: PdColors.primary, shape: BoxShape.circle),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
