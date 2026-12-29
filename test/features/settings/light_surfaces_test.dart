// W5V-2: in Light, the --highest surfaces (meter bar / ring tracks, P5b stat
// tiles, chips) must stay visible on an --elev card. app.css Light has
// --bg-soft == --bg-elev (#f6f8fa), so the raised surfaces are mixed from
// --bg-hover (#eaeef2) there. Dark and Dimmed keep their values (goldens).
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/theme/tokens.dart';
import 'package:playdown_mobile/features/settings/theme/palettes.dart';
import 'package:playdown_mobile/features/settings/theme/themed_color.dart';
import 'package:playdown_mobile/ui/chrome/meters.dart';

String hex(Color c) => '#${c.toARGB32().toRadixString(16).padLeft(8, '0')}';

const _key = ValueKey('shot');

Future<ByteData> _shot(WidgetTester tester) async {
  final ro = tester.renderObject<RenderRepaintBoundary>(find.byKey(_key));
  return (await tester.runAsync(() async {
    final img = await ro.toImage();
    return (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  }))!;
}

String _px(ByteData d, int width, int x, int y) {
  final i = (y * width + x) * 4;
  final r = d.getUint8(i), g = d.getUint8(i + 1), b = d.getUint8(i + 2), a = d.getUint8(i + 3);
  return '#${[a, r, g, b].map((v) => v.toRadixString(16).padLeft(2, '0')).join()}';
}

void main() {
  tearDown(() => PdPaletteRuntime.apply(null));

  group('raised surfaces differ from the card in every palette', () {
    test('low < elev < high < highest are all distinct', () {
      for (final p in [PdPalettes.dark, PdPalettes.dimmed, PdPalettes.light]) {
        final tones = [PdTone.bg, PdTone.elev, PdTone.high, PdTone.highest].map((t) => hex(p[t])).toList();
        expect(tones.toSet().length, tones.length, reason: '${p.name.name}: $tones');
      }
    });

    test('Light --highest is --bg-hover, --high the m3.css mix of it', () {
      final p = PdPalettes.light;
      expect(hex(p[PdTone.elev]), '#fff6f8fa');
      expect(hex(p[PdTone.highest]), '#ffeaeef2');
      expect(hex(p[PdTone.high]), hex(cssMix(const Color(0xFFEAEEF2), .70, const Color(0xFFF6F8FA))));
    });

    test('Dark and Dimmed keep their surfaces', () {
      expect(hex(PdPalettes.dark[PdTone.highest]), '#ff21262d');
      expect(hex(PdPalettes.dark[PdTone.high]), '#ff1c2229');
      expect(hex(PdPalettes.dimmed[PdTone.highest]), '#ff373e47');
      expect(hex(PdPalettes.dimmed[PdTone.high]),
          hex(cssMix(const Color(0xFF373E47), .70, const Color(0xFF2D333B))));
      expect(hex(PdPalettes.dimmed[PdTone.sysDialog]), hex(PdPalettes.dimmed[PdTone.high]));
    });
  });

  testWidgets('Light: a meter bar track and a ring track show on an --elev card', (tester) async {
    tester.view.physicalSize = const Size(200, 200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    PdPaletteRuntime.apply(PdPalettes.light);
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: _key,
            child: SizedBox(
              width: 200,
              height: 200,
              child: ColoredBox(
                color: PdColors.elev,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // margin 6 top, 8px bar: rows 6..13.
                    SizedBox(width: 100, child: PdMeterBar(30, margin: EdgeInsets.only(top: 6))),
                    SizedBox(height: 10),
                    PdRing(percent: 0, valueText: ''),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final d = await _shot(tester);
    const card = '#fff6f8fa';
    expect(_px(d, 200, 150, 2), card);
    // Right of the 30% fill: the track.
    expect(_px(d, 200, 80, 10), '#ffeaeef2');
    // The ring's top: its track (percent 0, no fill) at radius 42% of the size.
    final ringTop = 6 + 8 + 10;
    final size = PdSize.ring;
    final trackY = (ringTop + size / 2 - 42 * size / 100).round();
    expect(_px(d, 200, (size / 2).round(), trackY), '#ffeaeef2');
    expect(_px(d, 200, (size / 2).round(), trackY), isNot(card));
  });
}
