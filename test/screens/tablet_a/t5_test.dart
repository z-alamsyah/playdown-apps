// Golden for T5 · Computers. Owner: tablet_a screen builder.
// Update: flutter test --update-goldens test/screens/tablet_a/t5_test.dart
// Compare: python3 tool/compare.py test/goldens/T5.png design/reference/30-T5.png
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/tablet_a/t5.dart';

import '../../support/golden.dart';

void main() {
  testWidgets('T5 golden', (tester) => goldenScreen(tester, 'T5', const T5Screen()));

  // REL-2: an iPad in portrait (834 x 1194) gives the detail pane about 420
  // of width: the header buttons, the three tabs and the card buttons must
  // fit (a RenderFlex overflow fails the test).
  testWidgets('T5 on an iPad in portrait: no overflow', (tester) async {
    const size = Size(834, 1194);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(pdTestApp(const T5Screen(), mediaQuery: const MediaQueryData(size: size)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Sessions'), findsWidgets);
  });
}
