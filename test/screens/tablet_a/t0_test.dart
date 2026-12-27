// Golden for T0 · Tab styles legend (sessions vs files). Owner: tablet_a screen builder.
// Update: flutter test --update-goldens test/screens/tablet_a/t0_test.dart
// Compare: python3 tool/compare.py test/goldens/T0.png design/reference/21-T0.png
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/tablet_a/t0.dart';

import '../../support/golden.dart';

void main() {
  testWidgets('T0 golden', (tester) => goldenScreen(tester, 'T0', const T0Screen()));
}
