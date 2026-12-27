// Golden for T3e · In-app notifications (tablet). Owner: tablet_b screen builder.
// Update: flutter test --update-goldens test/screens/tablet_b/t3e_test.dart
// Compare: python3 tool/compare.py test/goldens/T3e.png design/reference/28-T3e.png
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/tablet_b/t3e.dart';

import '../../support/golden.dart';

void main() {
  // Frozen timer: the "finished" toast stays at 60% as in the mockup.
  testWidgets('T3e golden', (tester) => goldenScreen(tester, 'T3e', const T3eScreen(liveToasts: false)));
}
