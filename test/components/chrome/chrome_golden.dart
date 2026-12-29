// Golden helper for chrome component groups: measures the section at its
// natural height, then renders it frameless at exactly that size into
// test/goldens/chrome_<name>.png.
//
// Owner: chrome components agent.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/golden.dart';

Future<void> chromeGolden(WidgetTester tester, String name, Widget Function() section) async {
  const key = ValueKey('chrome-measure');
  tester.view.physicalSize = const Size(1400, 4000);
  tester.view.devicePixelRatio = 1;
  await tester.pumpWidget(pdTestApp(Align(
    alignment: Alignment.topLeft,
    child: SingleChildScrollView(child: KeyedSubtree(key: key, child: section())),
  )));
  final size = tester.getSize(find.byKey(key));
  tester.view.reset();
  await goldenScreen(
    tester,
    'chrome_$name',
    Align(alignment: Alignment.topLeft, child: section()),
    size: Size(size.width, size.height.ceilToDouble()),
  );
}
