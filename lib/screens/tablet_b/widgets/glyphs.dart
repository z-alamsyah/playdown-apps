// Editor toolbar / send bar / terminal key pieces that need a glyph the
// Material Icons font does not have.
//
// The mockup draws its icons from an SVG sprite (`<symbol id="i-...">`,
// 24x24 viewBox, 2px strokes). For the editor tools (Annotate = i-comment,
// Find = i-search, Go to line = i-hash, Changes = i-diff) Material has no
// close match for i-comment (tail bottom-left, two lines) or i-diff (plus
// over minus with a down arrow), so these four are painted from the sprite
// paths; mixing painted and Material glyphs in one toolbar would look
// uneven. The shared PdToolbarButton / PdSendBar only take IconData, hence
// the local copies below (see the report).
// Owner: tablet_b screen builder.

import 'package:material_ui/material_ui.dart';

import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../ui/chrome/chrome.dart';

/// Sprite icons painted from the mockup's SVG paths.
enum Sprite { comment, search, hash, diff }

/// One sprite glyph, [size] px square, in [color].
class SpriteGlyph extends StatelessWidget {
  const SpriteGlyph(this.sprite, {super.key, required this.size, required this.color});

  final Sprite sprite;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: _SpritePainter(sprite, color)),
      );
}

class _SpritePainter extends CustomPainter {
  _SpritePainter(this.sprite, this.color);

  final Sprite sprite;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final round = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    void line(double x1, double y1, double x2, double y2, [Paint? p]) =>
        canvas.drawLine(Offset(x1, y1), Offset(x2, y2), p ?? round);
    switch (sprite) {
      case Sprite.comment:
        // M4 4h16v12H9l-5 4z M8 9h8 M8 12h5 (butt caps, round joins)
        final butt = Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round;
        canvas.drawPath(
          Path()
            ..moveTo(4, 4)
            ..lineTo(20, 4)
            ..lineTo(20, 16)
            ..lineTo(9, 16)
            ..lineTo(4, 20)
            ..close(),
          butt,
        );
        line(8, 9, 16, 9, butt);
        line(8, 12, 13, 12, butt);
      case Sprite.search:
        // circle (11,11) r6.5; M16 16l4.5 4.5
        canvas.drawCircle(const Offset(11, 11), 6.5, round);
        line(16, 16, 20.5, 20.5);
      case Sprite.hash:
        // M9 4 7 20 M17 4l-2 16 M4 9h16 M3 15h16
        line(9, 4, 7, 20);
        line(17, 4, 15, 20);
        line(4, 9, 20, 9);
        line(3, 15, 19, 15);
      case Sprite.diff:
        // M8 4v8 M4 8h8 M4 17h8 M16 4v16 M13 17l3 3 3-3
        line(8, 4, 8, 12);
        line(4, 8, 12, 8);
        line(4, 17, 12, 17);
        line(16, 4, 16, 20);
        canvas.drawPath(
          Path()
            ..moveTo(13, 17)
            ..lineTo(16, 20)
            ..lineTo(19, 17),
          round,
        );
    }
  }

  @override
  bool shouldRepaint(_SpritePainter old) => old.sprite != sprite || old.color != color;
}

/// `.tb`: 34px editor toolbar button with a 17px sprite glyph (same box as
/// PdToolbarButton). [compact] hides the label (narrow split panel).
class WsToolButton extends StatelessWidget {
  const WsToolButton({
    super.key,
    required this.label,
    required this.sprite,
    this.on = false,
    this.compact = false,
    this.onPressed,
  });

  final String label;
  final Sprite sprite;
  final bool on;
  final bool compact;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final fg = on ? PdColors.onPc : PdColors.muted;
    return Semantics(
      button: true,
      toggled: on,
      label: compact ? label : null,
      child: PdTap(
        onTap: onPressed,
        radius: PdSize.toolbarButton / 2,
        child: Container(
          height: PdSize.toolbarButton,
          padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12),
          decoration: BoxDecoration(
            color: on ? PdColors.sc : null,
            borderRadius: BorderRadius.circular(PdSize.toolbarButton / 2),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SpriteGlyph(sprite, size: 17, color: fg),
              if (!compact) ...[
                const SizedBox(width: PdSpace.s6),
                Text(label, style: PdText.toolbarButton.copyWith(color: fg)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// CSS `box-shadow` blur radius -> Flutter BoxShadow.blurRadius (shared:
/// [PdShadowBlur.css]).
double cssBlur(double css) => PdShadowBlur.css(css);

/// `.sendbar`: floating 52px bar (radius 16, --high, `0 8px 22px` shadow)
/// with the 20px i-comment glyph in --warn, the text, then [actions].
class WsSendBar extends StatelessWidget {
  const WsSendBar({super.key, required this.label, this.actions = const []});

  final String label;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: PdSize.sendBar,
      padding: const EdgeInsets.only(left: PdSpace.s16, right: PdSpace.s8),
      decoration: BoxDecoration(
        color: PdColors.high,
        borderRadius: BorderRadius.circular(PdRadius.r16),
        boxShadow: [BoxShadow(color: PdColors.shadow50, blurRadius: cssBlur(22), offset: const Offset(0, 8))],
      ),
      child: Row(
        children: [
          const SpriteGlyph(Sprite.comment, size: 20, color: PdColors.warn),
          const SizedBox(width: PdSpace.s10),
          Expanded(
            child: Text(label,
                style: PdText.body.copyWith(fontSize: PdFontSize.s13_5),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
          ),
          for (var i = 0; i < actions.length; i++) ...[
            if (i > 0) const SizedBox(width: PdSpace.s10),
            actions[i],
          ],
        ],
      ),
    );
  }
}

/// Terminal extra key (`.btn.sm`, outlined). "↑" / "↓" are drawn as arrow
/// icons: the glyphs are missing from the golden fonts, and the icon keeps
/// the key the same on every device font.
class WsKeyButton extends StatelessWidget {
  const WsKeyButton(this.label, {super.key, this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final arrow = switch (label) {
      '↑' => PdIcons.up,
      '↓' => PdIcons.arrowDown,
      _ => null,
    };
    if (arrow == null) return PdButton(label, size: PdButtonSize.small, onPressed: onPressed);
    return Semantics(
      button: true,
      label: label,
      child: PdTap(
        onTap: onPressed,
        radius: PdSize.buttonSmall / 2,
        child: Container(
          height: PdSize.buttonSmall,
          padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(PdSize.buttonSmall / 2),
            border: Border.all(color: PdColors.outline),
          ),
          // The arrow glyph of the references is 10px wide at 13px.
          child: SizedBox(width: 10, child: OverflowBox(maxWidth: 14, child: Icon(arrow, size: 14, color: PdColors.primary))),
        ),
      ),
    );
  }
}
