// Golden for P8 · Editor + Outline. Owner: phone_c screen builder.
// Update: flutter test --update-goldens test/screens/phone_c/p8_test.dart
// Compare: python3 tool/compare.py test/goldens/P8.png design/reference/19-P8.png
//
// The reference shows the Outline sheet open: the golden taps ☰ first.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/phone_c/p8.dart';

import 'pc_golden.dart';

void main() {
  testWidgets(
    'P8 golden (tap Outline)',
    (tester) => pcGolden(
      tester,
      'P8',
      const P8Screen(),
      before: (t) async => t.tap(find.byKey(const ValueKey('p8-outline'))),
    ),
  );

  testWidgets('P8 outline row closes the sheet; tabs switch; edit → Save', (
    tester,
  ) async {
    await tester.pumpWidget(
      pcTestApp(const P8Screen(), const MediaQueryData(size: Size(344, 744))),
    );
    await tester.tap(find.byKey(const ValueKey('p8-outline')));
    await tester.pumpAndSettle();
    expect(find.text('canRead'), findsOneWidget);
    await tester.tap(find.text('canRead'));
    await tester.pumpAndSettle();
    expect(find.text('canRead'), findsNothing);
    await tester.tap(find.text('api.ts'));
    await tester.pumpAndSettle();
    expect(find.text('api.ts'), findsNWidgets(2)); // title + tab
    await tester.tap(find.byTooltip('Edit'));
    await tester.pumpAndSettle();
    expect(find.text('Save'), findsOneWidget);
  });
}
