// Golden for P1b · In-app notification banner. Owner: phone_a screen builder.
// Update: flutter test --update-goldens test/screens/phone_a/p1b_test.dart
// Compare: python3 tool/compare.py test/goldens/P1b.png design/reference/02-P1b.png
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/phone_a/p1b.dart';

import '../../support/golden.dart';

void main() {
  testWidgets('P1b golden', (tester) => goldenScreen(tester, 'P1b', const P1bScreen()));
}
