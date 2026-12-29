// Golden for P7c · Files. Owner: phone_c screen builder.
// Update: flutter test --update-goldens test/screens/phone_c/p7c_test.dart
// Compare: python3 tool/compare.py test/goldens/P7c.png design/reference/18-P7c.png
//
// The reference shows the + menu open: the golden taps the + FAB first.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/phone_c/p7c.dart';

import 'pc_golden.dart';

void main() {
  testWidgets(
    'P7c golden (tap +)',
    (tester) => pcGolden(
      tester,
      'P7c',
      const P7cScreen(),
      before: (t) async => t.tap(find.byKey(const ValueKey('p7c-fab'))),
    ),
  );

  testWidgets('P7c menu closes on scrim tap', (tester) async {
    await tester.pumpWidget(
      pcTestApp(const P7cScreen(), const MediaQueryData(size: Size(344, 744))),
    );
    expect(find.text('New file'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('p7c-fab')));
    await tester.pumpAndSettle();
    expect(find.text('New file'), findsOneWidget);
    await tester.tapAt(const Offset(100, 300));
    await tester.pumpAndSettle();
    expect(find.text('New file'), findsNothing);
  });
}
