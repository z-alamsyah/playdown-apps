// Golden for T3b · File tab = editor. Owner: tablet_b screen builder.
// Update: flutter test --update-goldens test/screens/tablet_b/t3b_test.dart
// Compare: python3 tool/compare.py test/goldens/T3b.png design/reference/25-T3b.png
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/tablet_b/t3b.dart';

import '../../support/golden.dart';

void main() {
  testWidgets('T3b golden', (tester) => goldenScreen(tester, 'T3b', const T3bScreen()));
}
