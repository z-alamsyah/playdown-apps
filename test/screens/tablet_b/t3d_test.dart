// Golden for T3d · Focus: folder bar hidden. Owner: tablet_b screen builder.
// Update: flutter test --update-goldens test/screens/tablet_b/t3d_test.dart
// Compare: python3 tool/compare.py test/goldens/T3d.png design/reference/27-T3d.png
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/tablet_b/t3d.dart';

import '../../support/golden.dart';

void main() {
  testWidgets('T3d golden', (tester) => goldenScreen(tester, 'T3d', const T3dScreen()));
}
