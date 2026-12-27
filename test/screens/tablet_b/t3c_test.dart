// Golden for T3c · Split on. Owner: tablet_b screen builder.
// Update: flutter test --update-goldens test/screens/tablet_b/t3c_test.dart
// Compare: python3 tool/compare.py test/goldens/T3c.png design/reference/26-T3c.png
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/tablet_b/t3c.dart';

import '../../support/golden.dart';

void main() {
  testWidgets('T3c golden', (tester) => goldenScreen(tester, 'T3c', const T3cScreen()));
}
