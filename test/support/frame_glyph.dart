// Alpha-mask glyph painted pixel by pixel (used for the status bar glyphs the
// mockup draws with fonts Flutter tests do not have). Owner: foundation.

import 'package:flutter/rendering.dart';

class FrameGlyph {
  const FrameGlyph({required this.dx, required this.dy, required this.width, required this.rows});

  /// Offset of the mask's top-left from the anchor (see frame_glyphs.dart).
  final int dx;
  final int dy;
  final int width;

  /// One string per pixel row, two hex digits (alpha 00..ff) per pixel.
  final List<String> rows;

  int get height => rows.length;

  /// Paints the mask with [color] at [origin] (already including dx/dy).
  void paint(Canvas canvas, Offset origin, Color color) {
    final paint = Paint()..isAntiAlias = false;
    for (var y = 0; y < rows.length; y++) {
      final row = rows[y];
      for (var x = 0; x < width; x++) {
        final a = int.parse(row.substring(x * 2, x * 2 + 2), radix: 16);
        if (a == 0) continue;
        paint.color = color.withValues(alpha: color.a * a / 255);
        canvas.drawRect(Rect.fromLTWH(origin.dx + x, origin.dy + y, 1, 1), paint);
      }
    }
  }
}
