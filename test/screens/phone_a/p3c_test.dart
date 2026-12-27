// Golden for P3c · Resume a session (All). Owner: phone_a screen builder.
// Update: flutter test --update-goldens test/screens/phone_a/p3c_test.dart
// Compare: python3 tool/compare.py test/goldens/P3c.png design/reference/06-P3c.png
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/phone_a/p3c.dart';

import '../../support/golden.dart';

void main() {
  testWidgets('P3c golden', (tester) => goldenScreen(tester, 'P3c', const P3cScreen()));
}
