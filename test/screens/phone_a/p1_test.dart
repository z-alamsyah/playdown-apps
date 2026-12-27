// Golden for P1 · Sessions (home). Owner: phone_a screen builder.
// Update: flutter test --update-goldens test/screens/phone_a/p1_test.dart
// Compare: python3 tool/compare.py test/goldens/P1.png design/reference/01-P1.png
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/phone_a/p1.dart';

import '../../support/golden.dart';

void main() {
  testWidgets('P1 golden', (tester) => goldenScreen(tester, 'P1', const P1Screen()));
}
