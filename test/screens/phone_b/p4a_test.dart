// Golden for P4a. Owner: phone_b screen builder.
// Update: flutter test --update-goldens test/screens/phone_b/p4a_test.dart
// Compare: python3 tool/compare.py test/goldens/P4a.png design/reference/08-P4a.png
//
// Reached from the plain session screen by a real tap (title tapped); the
// P4aScreen class (which opens the state by itself) must match the same golden.
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/mock/fixtures.dart';
import 'package:playdown_mobile/screens/phone_b/p4a.dart';

import 'phone_b_golden.dart';

void main() {
  sessionStateGoldens(
    id: 'P4a',
    what: 'title tapped',
    items: Mock.chatP4a,
    tapTarget: () => find.text('Wave 2 build'),
    screen: const P4aScreen(),
  );
}
