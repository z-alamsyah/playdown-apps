// Tables in a chat: as wide as they need, readable in any room, and the only
// thing that moves when they are scrolled.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/theme/tokens.dart';
import 'package:playdown_mobile/ui/chat/markdown.dart';

const _small = '| Nama | Isi |\n|---|---|\n| satu | dua |';
const _status =
    'Ini teks di atas tabel, yang tetap di tempatnya dan tetap dibungkus selebar chat.\n\n'
    '| Status | Repo |\n|---|---|\n'
    '| ✅ Selesai | web-app, mail-and-calendar, atlas, photo-thumbnail-generator, search, reminders, notes, long-running-job-runner, docs-site |\n'
    '| 🟠 Live, tapi perbaikan minggu ini belum semua masuk | web-app (11), mail-app (6), docs (36), job-runner (7), admin-web (5), search (2) |\n'
    '| ❌ Sudah di main, belum ada tag | photo-server, photo-web, photo-sync, photo-edit, photo-print, photo-share |\n\n'
    'Ini teks di bawah tabel, yang juga tidak ikut bergeser.';
final _many =
    '| No | Service | Owner | Status | Catatan |\n|---|---|---|---|---|\n'
    '| 1 | `web-app` | Tim A | Live | ${'catatan yang agak panjang ' * 6} |\n| 2 | `atlas` | Tim B | Menunggu tag | ok |';

void main() {
  final camera = GlobalKey();

  Future<void> show(WidgetTester t, String text, double width, {MdStyle style = MdStyle.chat}) async {
    t.view.physicalSize = const Size(1200, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(),
        home: Material(
          color: PdColors.bg,
          child: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: camera,
              child: ColoredBox(
                color: PdColors.bg,
                child: SizedBox(
                  width: width,
                  height: 700,
                  // As in a chat: a list with its own padding hands on that of the screen.
                  child: ListView(padding: EdgeInsets.zero, children: [MarkdownView(text, style: style)]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> shot(WidgetTester t, String name) async {
    final folder = Platform.environment['PD_SHOTS'];
    if (folder == null) return;
    final box = camera.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await t.runAsync(() async {
      final png = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
      File('$folder/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  RenderTable table(WidgetTester t) => t.renderObject(find.byType(Table));
  List<double> columns(WidgetTester t) => [
    for (var x = 0; x < table(t).columns; x++) table(t).column(x).first.size.width,
  ];
  ScrollPosition across(WidgetTester t) => t
      .stateList<ScrollableState>(find.ancestor(of: find.byType(Table), matching: find.byType(Scrollable)))
      .firstWhere((s) => s.position.axis == Axis.horizontal)
      .position;

  testWidgets('one that fits fills the chat and does not scroll', (t) async {
    await show(t, _small, 340);
    expect(table(t).size.width, closeTo(339, .01));
    expect(across(t).maxScrollExtent, 0);
  });

  testWidgets('with room enough the text wraps in the width of the chat', (t) async {
    await show(t, _status, 800);
    expect(table(t).size.width, closeTo(799, .01));
    expect(across(t).maxScrollExtent, 0);
    await shot(t, 'table-wide');
  });

  testWidgets('a little too wide is made to fit', (t) async {
    await show(t, _status, 337);
    expect(across(t).maxScrollExtent, 0);
    expect(columns(t).first, greaterThan(150), reason: 'was squeezed to its longest word');
    await shot(t, 'table-fits');
  });

  testWidgets('without it the columns stay readable, and only the table scrolls', (t) async {
    await show(t, _status, 280);
    expect(table(t).size.width, greaterThan(300));
    expect(columns(t).first, greaterThan(160), reason: 'was squeezed to its longest word');
    expect(columns(t).last, lessThan(300), reason: 'it wraps');
    await shot(t, 'table-phone');
    final above = find.textContaining('di atas tabel'), below = find.textContaining('di bawah tabel');
    final before = (t.getRect(above), t.getRect(below)), at = t.getTopLeft(find.byType(Table)).dx;
    await t.drag(find.byType(Table), const Offset(-900, 0));
    await t.pumpAndSettle();
    expect((t.getRect(above), t.getRect(below)), before);
    expect(t.getTopLeft(find.byType(Table)).dx, lessThan(at));
    expect(t.getTopRight(find.byType(Table)).dx, closeTo(280, .01), reason: 'its end can be seen');
    await shot(t, 'table-phone-end');
  });

  testWidgets('its bar is under the words of the last row, whatever the screen keeps free', (t) async {
    // The buttons of Android at the bottom, the clock at the top.
    t.view.padding = const FakeViewPadding(top: 30, bottom: 48, left: 20, right: 20);
    await show(t, _status, 280);
    final bar = find.ancestor(of: find.byType(Table), matching: find.byType(RawScrollbar)).first;
    final size = t.getSize(bar), words = t.getRect(find.textContaining('photo-server')).bottom - t.getTopLeft(bar).dy;
    RRect? thumb;
    expect(
      find.descendant(of: bar, matching: find.byType(CustomPaint)).first,
      paints..something((method, args) {
        if (method == #drawRRect) thumb = args.first as RRect;
        return thumb != null;
      }),
    );
    expect(thumb!.top, greaterThanOrEqualTo(words));
    expect(thumb!.bottom, inInclusiveRange(size.height - 3, size.height));
    expect(thumb!.left, lessThan(4));
    await shot(t, 'table-bar');
  });

  testWidgets('many columns in a narrow split', (t) async {
    await show(t, _many, 300);
    expect(across(t).maxScrollExtent, greaterThan(100));
    await shot(t, 'table-split');
    // It follows when the split gets wide again.
    await show(t, _many, 1000);
    expect(across(t).maxScrollExtent, 0);
    expect(table(t).size.width, closeTo(999, .01));
  });

  testWidgets('a drag up and down over it still scrolls the chat', (t) async {
    await show(t, List.filled(8, _status).join('\n\n'), 340);
    final list = t.stateList<ScrollableState>(find.byType(Scrollable)).first.position;
    expect(list.axis, Axis.vertical);
    await t.drag(find.byType(Table).first, const Offset(0, -150));
    await t.pumpAndSettle();
    expect(list.pixels, greaterThan(100));
  });

  testWidgets('also in a list', (t) async {
    await show(t, '1. Satu\n\n   ${_status.split('\n\n')[1].replaceAll('\n', '\n   ')}\n\n2. Dua', 280);
    expect(t.takeException(), isNull);
    expect(across(t).maxScrollExtent, greaterThan(0));
  });
}
