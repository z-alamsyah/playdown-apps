// Golden for T1 · Sessions (Home). Owner: tablet_a screen builder.
// Update: flutter test --update-goldens test/screens/tablet_a/t1_test.dart
// Compare: python3 tool/compare.py test/goldens/T1.png design/reference/22-T1.png
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/tablet_a/t1.dart';

import '../../support/golden.dart';

void main() {
  testWidgets('T1 golden', (tester) => goldenScreen(tester, 'T1', const T1Screen()));
}
