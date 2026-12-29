// Golden for P7 · Computer detail: Projects. Owner: phone_c screen builder.
// Update: flutter test --update-goldens test/screens/phone_c/p7_test.dart
// Compare: python3 tool/compare.py test/goldens/P7.png design/reference/16-P7.png
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/phone_c/p7.dart';

import 'pc_golden.dart';

void main() {
  testWidgets('P7 golden', (tester) => pcGolden(tester, 'P7', const P7Screen()));

  testWidgets('P7 ⋮ menu and Sessions tab', (tester) async {
    await tester.pumpWidget(pcTestApp(const P7Screen(), const MediaQueryData(size: Size(344, 744))));
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.text('Edit computer'), findsOneWidget);
    expect(find.text('Forget'), findsOneWidget);
    await tester.tap(find.text('Keep connected: On'));
    await tester.pumpAndSettle();
    expect(find.text('Edit computer'), findsNothing);
    await tester.tap(find.text('Sessions'));
    await tester.pumpAndSettle();
    expect(find.text('Wave 2 build'), findsOneWidget);
  });
}
