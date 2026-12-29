// W5A-2: the background pill above the composer ("1 workflow running …")
// must follow the palette. It used PdColors.terminalText (a fixed #c9d1d9),
// light grey on the near-white pill in Light.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/theme/tokens.dart';
import 'package:playdown_mobile/features/settings/theme/palettes.dart';
import 'package:playdown_mobile/features/settings/theme/themed_color.dart';
import 'package:playdown_mobile/ui/chat/chat_status.dart';
import 'package:playdown_mobile/ui/chat/live_format.dart';

double _lum(Color c) {
  double ch(double v) => v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
}

double _contrast(Color a, Color b) {
  final la = _lum(a), lb = _lum(b);
  return ((la > lb ? la : lb) + 0.05) / ((la > lb ? lb : la) + 0.05);
}

void main() {
  tearDown(() => PdPaletteRuntime.apply(null));

  const bg = ChatBackground(
    workflows: [ChatBackgroundWorkflow(id: 'w1', name: 'Build', agents: [('a', 'step'), ('b', 'step')])],
  );

  Future<Color> pillTextColor(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: BackgroundPill(background: bg))));
    final text = tester.widget<Text>(find.text(bg.label));
    return text.style!.color!;
  }

  testWidgets('dark: the pill text is still #c9d1d9 (goldens unchanged)', (tester) async {
    final c = await pillTextColor(tester);
    expect(c.toARGB32(), 0xFFC9D1D9);
  });

  for (final palette in [PdPalettes.light, PdPalettes.dimmed]) {
    testWidgets('${palette.name.label}: the pill text follows the palette and is readable on the pill', (tester) async {
      final c = await pillTextColor(tester);
      expect(c, isA<PdThemeColor>(), reason: 'pill text must be a themed colour');
      PdPaletteRuntime.apply(palette);
      final text = (c as PdThemeColor).resolved;
      final pill = PdColors.elev.resolved;
      expect(_contrast(text, pill), greaterThanOrEqualTo(4.5),
          reason: 'text ${text.toARGB32().toRadixString(16)} on pill ${pill.toARGB32().toRadixString(16)}');
    });
  }
}
