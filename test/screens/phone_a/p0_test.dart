// Golden for P0 · First open (notification permission). Owner: phone_a screen builder.
// Update: flutter test --update-goldens test/screens/phone_a/p0_test.dart
// Compare: python3 tool/compare.py test/goldens/P0.png design/reference/00-P0.png
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/phone_a/p0.dart';

import '../../support/golden.dart';

void main() {
  testWidgets('P0 golden', (tester) => goldenScreen(tester, 'P0', const P0Screen()));
}
