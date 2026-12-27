// Golden for T4 · Meters panel + split of two sessions. Owner: tablet_b screen builder.
// Update: flutter test --update-goldens test/screens/tablet_b/t4_test.dart
// Compare: python3 tool/compare.py test/goldens/T4.png design/reference/29-T4.png
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/tablet_b/t4.dart';

import '../../support/golden.dart';

void main() {
  testWidgets('T4 golden', (tester) => goldenScreen(tester, 'T4', const T4Screen()));
}
