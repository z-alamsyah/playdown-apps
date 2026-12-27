// Golden for P4 · In a session. Owner: phone_b screen builder.
// Update: flutter test --update-goldens test/screens/phone_b/p4_test.dart
// Compare: python3 tool/compare.py test/goldens/P4.png design/reference/07-P4.png
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/phone_b/p4.dart';

import '../../support/golden.dart';

void main() {
  testWidgets('P4 golden', (tester) => goldenScreen(tester, 'P4', const P4Screen()));
}
