// Golden for P3b · Where picker. Owner: phone_a screen builder.
// Update: flutter test --update-goldens test/screens/phone_a/p3b_test.dart
// Compare: python3 tool/compare.py test/goldens/P3b.png design/reference/05-P3b.png
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/phone_a/p3.dart';
import 'package:playdown_mobile/screens/phone_a/p3b.dart';

import '../../support/golden.dart';

void main() {
  testWidgets('P3b golden', (tester) => goldenScreen(tester, 'P3b', const P3bScreen()));

  // Same picture reached by real taps: New session → Change → Mac mini.
  testWidgets('P3b golden via taps from P3', (tester) {
    return goldenScreen(
      tester,
      'P3b',
      const P3Screen(),
      before: (t) async {
        await t.tap(find.text('Change'));
        await t.pumpAndSettle();
        await t.tap(find.text('Mac mini'));
        await t.pumpAndSettle();
      },
    );
  });
}
