// Golden for T6 · Settings: Appearance. Owner: tablet_a screen builder.
// Update: flutter test --update-goldens test/screens/tablet_a/t6_test.dart
// Compare: python3 tool/compare.py test/goldens/T6.png design/reference/31-T6.png
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/tablet_a/t6.dart';

import '../../support/golden.dart';

void main() {
  testWidgets('T6 golden', (tester) => goldenScreen(tester, 'T6', const T6Screen()));
}
