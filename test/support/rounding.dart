// Goldens are shared by Flutter versions that round colours differently
// (gradients and antialiased edges come out 1 to 4 of 255 apart). Such a
// difference passes; anything a person could see still fails.

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

/// A colour channel may differ by this much, of 255, anywhere.
const _step = 4;

/// Edges of glyphs: this many pixels may differ by up to [_edgeStep].
const _edgePixels = 12;
const _edgeStep = 32;

class RoundingComparator extends LocalFileComparator {
  RoundingComparator(super.testFile);

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final master = Uint8List.fromList(await getGoldenBytes(golden));
    if (await sameButRounding(imageBytes, master)) return true;
    return super.compare(imageBytes, golden);
  }
}

Future<bool> sameButRounding(Uint8List a, Uint8List b) async {
  final (w, h, x) = await _pixels(a);
  final (w2, h2, y) = await _pixels(b);
  if (w != w2 || h != h2) return false;
  var edges = 0;
  for (var p = 0; p < x.length; p += 4) {
    var most = 0;
    for (var c = p; c < p + 4; c++) {
      final d = (x[c] - y[c]).abs();
      if (d > most) most = d;
    }
    if (most > _edgeStep || most > _step && ++edges > _edgePixels) return false;
  }
  return true;
}

Future<(int, int, Uint8List)> _pixels(Uint8List png) async {
  final codec = await ui.instantiateImageCodec(png);
  final image = (await codec.getNextFrame()).image;
  final data = await image.toByteData();
  final size = (image.width, image.height);
  image.dispose();
  codec.dispose();
  return (size.$1, size.$2, data!.buffer.asUint8List());
}
