// Golden for P3 · New session sheet. Owner: phone_a screen builder.
// Update: flutter test --update-goldens test/screens/phone_a/p3_test.dart
// Compare: python3 tool/compare.py test/goldens/P3.png design/reference/04-P3.png
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/phone_a/p3.dart';

import '../../support/golden.dart';

void main() {
  testWidgets('P3 golden', (tester) => goldenScreen(tester, 'P3', const P3Screen()));
}
