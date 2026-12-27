// Golden for P5b · Session meters. Owner: phone_b screen builder.
// Update: flutter test --update-goldens test/screens/phone_b/p5b_test.dart
// Compare: python3 tool/compare.py test/goldens/P5b.png design/reference/14-P5b.png
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/phone_b/p5b.dart';

import '../../support/golden.dart';

void main() {
  testWidgets('P5b golden', (tester) => goldenScreen(tester, 'P5b', const P5bScreen()));
}
