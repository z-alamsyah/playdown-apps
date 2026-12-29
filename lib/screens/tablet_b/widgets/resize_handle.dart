// Local `.rz` resize handle: same as the chrome PdResizeHandle, but the 1px
// line (`left: 5.5px`) and the 6px grip are snapped to whole device pixels
// from their absolute position, as Chrome paints them; Flutter would blend
// them over two columns (see the report).
// Owner: tablet_b screen builder.

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';

class WsResizeHandle extends StatelessWidget {
  const WsResizeHandle({super.key, this.onDrag});

  final ValueChanged<double>? onDrag;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: onDrag == null ? null : (d) => onDrag!(d.delta.dx),
        child: SizedBox(
          width: PdSize.resizer,
          child: const CustomPaint(painter: _HandlePainter()),
        ),
      ),
    );
  }
}

class _HandlePainter extends CustomPainter {
  const _HandlePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final tx = canvas.getTransform()[12];
    double snap(double x) => (tx + x).roundToDouble() - tx;
    canvas.drawRect(Offset.zero & size, Paint()..color = PdColors.bg);
    canvas.drawRect(Rect.fromLTWH(snap(5.5), 0, 1, size.height), Paint()..color = PdColors.border);
    final top = ((size.height - PdSize.resizerGrip) / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(snap(3), top, 6, PdSize.resizerGrip), const Radius.circular(PdRadius.r3)),
      Paint()..color = PdColors.outline,
    );
  }

  @override
  bool shouldRepaint(_HandlePainter oldDelegate) => false;
}
