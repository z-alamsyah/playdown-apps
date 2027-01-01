// PdThemeColor + refreshThemedColors (SET-3): `const` colours follow the
// active palette, and a palette change repaints const subtrees, text,
// decorations and icons without losing state.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/settings/theme/palettes.dart';
import 'package:playdown_mobile/features/settings/theme/refresh.dart';
import 'package:playdown_mobile/features/settings/theme/themed_color.dart';
import 'package:playdown_mobile/ui/chat/css_box.dart' show SnapBox;

const bg = PdThemeColor(PdTone.bg, 0xFF0D1117);
const text = PdThemeColor(PdTone.text, 0xFFE6EDF3);
const primary = PdThemeColor(PdTone.primary, 0xFF58A6FF);
const border = PdThemeColor(PdTone.border, 0xFF30363D);

String hex(Color c) => '#${c.toARGB32().toRadixString(16).padLeft(8, '0')}';

const _key = ValueKey('shot');

/// Holds a counter (state that must survive a repaint) and never rebuilds
/// its const children by itself.
class _Stateful extends StatefulWidget {
  const _Stateful();

  @override
  State<_Stateful> createState() => _StatefulState();
}

class _StatefulState extends State<_Stateful> {
  int taps = 0;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => setState(() => taps++),
    child: const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // A ColoredBox (paints its colour every time).
        SizedBox(width: 40, height: 20, child: ColoredBox(color: bg)),
        // A BoxDecoration (its painter caches the background Paint).
        SizedBox(width: 40, height: 20, child: DecoratedBox(decoration: BoxDecoration(color: primary))),
        // A decoration border.
        SizedBox(
          width: 40,
          height: 20,
          child: DecoratedBox(decoration: BoxDecoration(border: Border.fromBorderSide(BorderSide(color: border, width: 10)))),
        ),
        // Text (laid-out paragraphs keep their colours). FlutterTest font:
        // every glyph is a full square.
        Text('MM', style: TextStyle(fontFamily: 'FlutterTest', fontSize: 20, color: text, height: 1)),
      ],
    ),
  );
}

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

  group('PdThemeColor', () {
    test('reads its dark value with no palette, the palette value with one', () {
      PdPaletteRuntime.apply(null);
      expect(hex(bg), '#ff0d1117');
      expect(hex(bg.dark), '#ff0d1117');
      PdPaletteRuntime.apply(PdPalettes.light);
      expect(hex(bg), '#ffffffff');
      expect(hex(text), '#ff1f2328');
      expect(hex(bg.resolved), '#ffffffff');
      expect(hex(bg.dark), '#ff0d1117');
      // Derived colours take the channels of now.
      expect(hex(primary.withValues(alpha: .5)), '#800969da');
      PdPaletteRuntime.apply(PdPalettes.dimmed);
      expect(hex(bg), '#ff22272e');
    });

    test('stays a const, canonical Color', () {
      const a = PdThemeColor(PdTone.bg, 0xFF0D1117);
      expect(identical(a, bg), isTrue);
      expect(a == bg, isTrue);
      expect(bg, isA<Color>());
      expect(bg.toString(), contains('bg'));
    });

    test('apply reports changes and bumps the revision', () {
      PdPaletteRuntime.apply(null);
      final r = PdPaletteRuntime.revision;
      expect(PdPaletteRuntime.apply(PdPalettes.light), isTrue);
      expect(PdPaletteRuntime.apply(PdPalettes.light), isFalse);
      expect(PdPaletteRuntime.revision, r + 1);
    });
  });

  group('refreshThemedColors', () {
    testWidgets('const subtrees, decorations, borders and text repaint; state is kept', (tester) async {
      tester.view.physicalSize = const Size(100, 100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(key: _key, child: _Stateful()),
          ),
        ),
      );
      await tester.tap(find.byType(_Stateful));
      await tester.pump();
      expect(tester.state<_StatefulState>(find.byType(_Stateful)).taps, 1);

      var d = await _shot(tester);
      final w = tester.renderObject<RenderBox>(find.byKey(_key)).size.width.toInt();
      expect(_px(d, w, 5, 5), '#ff0d1117'); // ColoredBox
      expect(_px(d, w, 5, 25), '#ff58a6ff'); // BoxDecoration
      expect(_px(d, w, 2, 42), '#ff30363d'); // border
      expect(_px(d, w, 5, 65), '#ffe6edf3'); // text

      // A palette change alone does not reach const widgets / cached paints.
      PdPaletteRuntime.apply(PdPalettes.light);
      await tester.pump();
      d = await _shot(tester);
      expect(_px(d, w, 5, 25), '#ff58a6ff', reason: 'BoxDecoration keeps its cached Paint');

      refreshThemedColors();
      await tester.pump();
      d = await _shot(tester);
      expect(_px(d, w, 5, 5), '#ffffffff');
      expect(_px(d, w, 5, 25), '#ff0969da');
      expect(_px(d, w, 2, 42), '#ffd0d7de');
      expect(_px(d, w, 5, 65), '#ff1f2328');
      expect(tester.state<_StatefulState>(find.byType(_Stateful)).taps, 1, reason: 'state survives');

      // And back.
      PdPaletteRuntime.apply(null);
      refreshThemedColors();
      await tester.pump();
      d = await _shot(tester);
      expect(_px(d, w, 5, 5), '#ff0d1117');
      expect(_px(d, w, 5, 25), '#ff58a6ff');
      expect(_px(d, w, 5, 65), '#ffe6edf3');
    });

    testWidgets('the stripes of a table repaint', (tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: RepaintBoundary(
            child: Table(
              children: const [
                TableRow(
                  decoration: BoxDecoration(color: bg),
                  children: [SizedBox(height: 20)],
                ),
              ],
            ),
          ),
        ),
      );
      expect(tester.renderObject(find.byType(Table)), paints..rect(color: const Color(0xFF0D1117)));
      PdPaletteRuntime.apply(PdPalettes.light);
      addTearDown(() => PdPaletteRuntime.apply(null));
      refreshThemedColors();
      await tester.pump();
      expect(tester.renderObject(find.byType(Table)), paints..rect(color: const Color(0xFFFFFFFF)));
    });

    testWidgets('icons and Material surfaces repaint', (tester) async {
      tester.view.physicalSize = const Size(100, 100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: _key,
              child: Material(
                color: bg,
                child: SizedBox(
                  width: 60,
                  height: 60,
                  child: Align(alignment: Alignment.bottomRight, child: Icon(Icons.square, size: 30, color: primary)),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      var d = await _shot(tester);
      expect(_px(d, 60, 3, 3), '#ff0d1117');
      expect(_px(d, 60, 45, 45), '#ff58a6ff');
      PdPaletteRuntime.apply(PdPalettes.dimmed);
      refreshThemedColors();
      await tester.pumpAndSettle();
      d = await _shot(tester);
      expect(_px(d, 60, 3, 3), '#ff22272e');
      expect(_px(d, 60, 45, 45), '#ff539bf5');
    });

    testWidgets('a chat bubble (SnapBox) that is on screen follows', (tester) async {
      tester.view.physicalSize = const Size(100, 100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: _key,
            child: SnapBox(
              decoration: BoxDecoration(color: primary),
              child: SizedBox(width: 60, height: 60),
            ),
          ),
        ),
      );
      expect(_px(await _shot(tester), 60, 30, 30), '#ff58a6ff');
      PdPaletteRuntime.apply(PdPalettes.light);
      refreshThemedColors();
      await tester.pump();
      expect(_px(await _shot(tester), 60, 30, 30), '#ff0969da');
    });

    testWidgets('called during a frame, it runs right after it', (tester) async {
      var built = 0;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Builder(builder: (context) {
            built++;
            if (built == 1) refreshThemedColors(); // mid-build: deferred
            return const SizedBox();
          }),
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.pump();
      expect(built, 2);
    });
  });
}
