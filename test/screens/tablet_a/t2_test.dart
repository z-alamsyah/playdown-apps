// Golden for T2 · New session dialog. Owner: tablet_a screen builder.
// Update: flutter test --update-goldens test/screens/tablet_a/t2_test.dart
// Compare: python3 tool/compare.py test/goldens/T2.png design/reference/23-T2.png
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/tablet_a/t2.dart';

import '../../support/golden.dart';

void main() {
  testWidgets('T2 golden', (tester) => goldenScreen(tester, 'T2', const T2Screen()));
}
