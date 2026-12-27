// Golden for T3 · Folder workspace (one tab list, one panel). Owner: tablet_b screen builder.
// Update: flutter test --update-goldens test/screens/tablet_b/t3_test.dart
// Compare: python3 tool/compare.py test/goldens/T3.png design/reference/24-T3.png
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/tablet_b/t3.dart';

import '../../support/golden.dart';

void main() {
  // demo: README.md mid-drag + new-file input, as in the mockup.
  testWidgets('T3 golden', (tester) => goldenScreen(tester, 'T3', const T3Screen(demo: true)));
}
