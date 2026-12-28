import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

import 'rounding.dart';

Future<Uint8List> _png(int grey, {int dots = 0, int dot = 0, double width = 40}) async {
  final r = ui.PictureRecorder();
  final c = ui.Canvas(r);
  c.drawRect(ui.Rect.fromLTWH(0, 0, width, 40), ui.Paint()..color = ui.Color.fromARGB(255, grey, grey, grey));
  for (var i = 0; i < dots; i++) {
    c.drawRect(ui.Rect.fromLTWH(i.toDouble(), 0, 1, 1), ui.Paint()..color = ui.Color.fromARGB(255, dot, dot, dot));
  }
  final image = await r.endRecording().toImage(width.toInt(), 40);
  return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

void main() {
  test('only differences nobody sees pass', () async {
    final a = await _png(100);
    expect(await sameButRounding(a, await _png(104)), isTrue);
    expect(await sameButRounding(a, await _png(105)), isFalse);
    expect(await sameButRounding(a, await _png(100, dots: 12, dot: 130)), isTrue);
    expect(await sameButRounding(a, await _png(100, dots: 13, dot: 130)), isFalse);
    expect(await sameButRounding(a, await _png(100, dots: 1, dot: 140)), isFalse);
    expect(await sameButRounding(a, await _png(100, width: 41)), isFalse);
  });
}
