// Golden for P2 · Filter sheet. Owner: phone_a screen builder.
// Update: flutter test --update-goldens test/screens/phone_a/p2_test.dart
// Compare: python3 tool/compare.py test/goldens/P2.png design/reference/03-P2.png
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/phone_a/p2.dart';

import '../../support/golden.dart';

void main() {
  testWidgets('P2 golden', (tester) => goldenScreen(tester, 'P2', const P2Screen()));
}
