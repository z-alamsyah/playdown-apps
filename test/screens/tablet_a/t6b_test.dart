// Golden for T6b · Settings: Terminal and editor. Owner: tablet_a screen builder.
// Update: flutter test --update-goldens test/screens/tablet_a/t6b_test.dart
// Compare: python3 tool/compare.py test/goldens/T6b.png design/reference/32-T6b.png
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/tablet_a/t6b.dart';

import '../../support/golden.dart';

void main() {
  testWidgets('T6b golden', (tester) => goldenScreen(tester, 'T6b', const T6bScreen()));
}
