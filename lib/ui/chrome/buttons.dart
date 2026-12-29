// Buttons: .btn (outlined / fill / tonal / text, normal / sm / full),
// .ib icon button (with .ib.on), .tb toolbar button (.tb.on / .tb.out), .kbd.
//
// Owner: chrome components agent.

import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import 'common.dart';

enum PdButtonStyle {
  /// `.btn`: 1px --outline border, --primary text.
  outlined,

  /// `.btn.fill`: --primary background, --on-primary text.
  fill,

  /// `.btn.tonal`: --sc background, --on-pc text.
  tonal,

  /// `.btn.text`: no border, --primary text.
  text,
}

enum PdButtonSize {
  /// `.btn`: 36px tall, padding 0 16, 14px.
  normal,

  /// `.btn.sm`: 32px tall, padding 0 12, 13px.
  small,

  /// `.full .btn`: 48px tall, radius 24, 15px (sheet / dialog buttons).
  large,
}

/// `.btn` in all its variants. Stretch it with [expand] (`flex:1` /
/// `width:100%`).
class PdButton extends StatelessWidget {
  const PdButton(
    this.label, {
    super.key,
    this.onPressed,
    this.style = PdButtonStyle.outlined,
    this.size = PdButtonSize.normal,
    this.icon,
    this.expand = false,
    this.foreground,
  });

  const PdButton.fill(
    this.label, {
    super.key,
    this.onPressed,
    this.size = PdButtonSize.normal,
    this.icon,
    this.expand = false,
    this.foreground,
  }) : style = PdButtonStyle.fill;

  const PdButton.tonal(
    this.label, {
    super.key,
    this.onPressed,
    this.size = PdButtonSize.normal,
    this.icon,
    this.expand = false,
    this.foreground,
  }) : style = PdButtonStyle.tonal;

  const PdButton.text(
    this.label, {
    super.key,
    this.onPressed,
    this.size = PdButtonSize.normal,
    this.icon,
    this.expand = false,
    this.foreground,
  }) : style = PdButtonStyle.text;

  final String label;
  final VoidCallback? onPressed;
  final PdButtonStyle style;
  final PdButtonSize size;

  /// Leading icon (`.btn svg`, 18px).
  final IconData? icon;
  final bool expand;

  /// Overrides the text colour (e.g. T5 "Forget" in --danger).
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final (height, hPad, textStyle) = switch (size) {
      PdButtonSize.normal => (PdSize.button, PdSpace.s16, PdText.button),
      PdButtonSize.small => (PdSize.buttonSmall, PdSpace.s12, PdText.buttonSmall),
      PdButtonSize.large => (PdSize.buttonFull, PdSpace.s16, PdText.buttonFull),
    };
    final (bg, fg, border) = switch (style) {
      PdButtonStyle.outlined => (null, PdColors.primary, PdColors.outline),
      PdButtonStyle.fill => (PdColors.primary, PdColors.onPrimary, null),
      PdButtonStyle.tonal => (PdColors.sc, PdColors.onPc, null),
      PdButtonStyle.text => (null, PdColors.primary, null),
    };
    final color = foreground ?? fg;
    final radius = height / 2;
    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 18, color: color),
          const SizedBox(width: PdSpace.s6),
        ],
        Flexible(
          child: Text(label,
              style: textStyle.copyWith(color: color),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              softWrap: false),
        ),
      ],
    );
    return PdTap(
      onTap: onPressed,
      radius: radius,
      child: Container(
        height: height,
        width: expand ? double.infinity : null,
        padding: EdgeInsets.symmetric(horizontal: hPad),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(radius),
          // Border is always 1px (transparent for filled styles) as in CSS,
          // so all variants have the same box.
          border: Border.all(color: border ?? const Color(0x00000000)),
        ),
        child: content,
      ),
    );
  }
}

/// `.ib`: 44px round icon button, 22px muted icon. [on] = `.ib.on`
/// (--sc background, --on-pc icon).
class PdIconButton extends StatelessWidget {
  const PdIconButton(
    this.icon, {
    super.key,
    this.onPressed,
    this.on = false,
    this.size = PdSize.iconButton,
    this.iconSize = PdSize.iconButtonIcon,
    this.color,
    this.tooltip,
    this.quarterTurns = 0,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final bool on;
  final double size;
  final double iconSize;
  final Color? color;
  final String? tooltip;

  /// Rotates the glyph (e.g. the split icon).
  final int quarterTurns;

  @override
  Widget build(BuildContext context) {
    Widget glyph = Icon(icon, size: iconSize, color: color ?? (on ? PdColors.onPc : PdColors.muted));
    if (quarterTurns != 0) glyph = RotatedBox(quarterTurns: quarterTurns, child: glyph);
    Widget w = PdTap(
      onTap: onPressed,
      radius: size / 2,
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? PdColors.sc : null,
          borderRadius: BorderRadius.circular(size / 2),
        ),
        child: glyph,
      ),
    );
    if (tooltip != null) w = Tooltip(message: tooltip!, child: w);
    return w;
  }
}

/// `.tb`: 34px editor toolbar button with an optional 17px icon.
/// [on] = `.tb.on`, [outlined] = `.tb.out`.
class PdToolbarButton extends StatelessWidget {
  const PdToolbarButton({
    super.key,
    this.label,
    this.icon,
    this.onPressed,
    this.on = false,
    this.outlined = false,
    this.horizontalPadding = PdSpace.s12,
  });

  final String? label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool on;
  final bool outlined;

  /// `.findbar` arrow buttons use `padding: 0 6px`.
  final double horizontalPadding;

  @override
  Widget build(BuildContext context) {
    final fg = on ? PdColors.onPc : (outlined ? PdColors.text : PdColors.muted);
    return PdTap(
      onTap: onPressed,
      radius: PdSize.toolbarButton / 2,
      child: Container(
        height: PdSize.toolbarButton,
        padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
        decoration: BoxDecoration(
          color: on ? PdColors.sc : null,
          borderRadius: BorderRadius.circular(PdSize.toolbarButton / 2),
          border: outlined ? Border.all(color: PdColors.outline) : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) Icon(icon, size: 17, color: fg),
            if (icon != null && label != null) const SizedBox(width: PdSpace.s6),
            if (label != null) Text(label!, style: PdText.toolbarButton.copyWith(color: fg)),
          ],
        ),
      ),
    );
  }
}

/// `.kbd`: key chip in the terminal extra-keys editor (T6b). [dashed] draws
/// the "Edit" chip (dashed border, muted text).
class PdKbd extends StatelessWidget {
  const PdKbd(this.label, {super.key, this.dashed = false, this.onTap});

  final String label;
  final bool dashed;
  final VoidCallback? onTap;

  /// Arrow keys are drawn as icons: Roboto (golden tests) has no glyph for
  /// them, and the icon keeps the key the same with every device font.
  static const _arrows = {
    '↑': Icons.arrow_upward,
    '↓': Icons.arrow_downward,
    '←': Icons.arrow_back,
    '→': Icons.arrow_forward,
  };

  @override
  Widget build(BuildContext context) {
    final color = dashed ? PdColors.muted : PdColors.primary;
    final arrow = _arrows[label];
    final Widget text = arrow != null
        ? Icon(arrow, size: 13, color: color, semanticLabel: label)
        : Text(label, style: PdText.sectionToggle.copyWith(fontWeight: FontWeight.w400, color: color));
    final box = Container(
      height: 30,
      constraints: const BoxConstraints(minWidth: 34),
      padding: const EdgeInsets.symmetric(horizontal: PdSpace.s8),
      decoration: dashed
          ? null
          : BoxDecoration(
              border: Border.all(color: PdColors.outline),
              borderRadius: BorderRadius.circular(PdRadius.r8),
            ),
      child: Center(widthFactor: 1, child: text),
    );
    return PdTap(
      onTap: onTap,
      radius: PdRadius.r8,
      child: dashed ? CustomPaint(painter: _DashedRRectPainter(), child: box) : box,
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = PdColors.outline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final rrect = RRect.fromRectAndRadius(
        Offset.zero & size, const Radius.circular(PdRadius.r8)).deflate(0.5);
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + 3), paint);
        d += 6;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRRectPainter oldDelegate) => false;
}
