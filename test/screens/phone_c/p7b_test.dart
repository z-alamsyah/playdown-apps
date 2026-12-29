// Golden for P7b · Computer detail: Meters. Owner: phone_c screen builder.
// Update: flutter test --update-goldens test/screens/phone_c/p7b_test.dart
// Compare: python3 tool/compare.py test/goldens/P7b.png design/reference/17-P7b.png
//
// P7b is a state of P7: the golden opens P7 and taps the "Meters" tab, so
// the tab switch itself is covered. A second test checks the P7b route
// class renders the same tab.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/phone_c/p7.dart';
import 'package:playdown_mobile/screens/phone_c/p7b.dart';

import 'pc_golden.dart';

void main() {
  testWidgets(
    'P7b golden (P7 → tap Meters)',
    (tester) => pcGolden(
      tester,
      'P7b',
      const P7Screen(),
      before: (t) async => t.tap(find.text('Meters')),
    ),
  );

  testWidgets('P7b route class opens on Meters', (tester) async {
    await tester.pumpWidget(
      pcTestApp(const P7bScreen(), const MediaQueryData(size: Size(344, 744))),
    );
    expect(find.text('Top processes'), findsOneWidget);
    expect(find.text('web-app'), findsNothing);
  });
}
