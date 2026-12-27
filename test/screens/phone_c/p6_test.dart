// Golden for P6 · Computers. Owner: phone_c screen builder.
// Update: flutter test --update-goldens test/screens/phone_c/p6_test.dart
// Compare: python3 tool/compare.py test/goldens/P6.png design/reference/15-P6.png
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/phone_c/p6.dart';

import 'pc_golden.dart';

void main() {
  testWidgets(
    'P6 golden',
    (tester) => pcGolden(tester, 'P6', const P6Screen()),
  );
}
