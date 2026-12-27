// Golden for P4e. Owner: phone_b screen builder.
// Update: flutter test --update-goldens test/screens/phone_b/p4e_test.dart
// Compare: python3 tool/compare.py test/goldens/P4e.png design/reference/12-P4e.png
//
// Reached from the plain session screen by a real tap (mic tapped); the
// P4eScreen class (which opens the state by itself) must match the same golden.
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/icons.dart';
import 'package:playdown_mobile/data/mock/fixtures.dart';
import 'package:playdown_mobile/screens/phone_b/p4e.dart';

import 'phone_b_golden.dart';

void main() {
  sessionStateGoldens(
    id: 'P4e',
    what: 'mic tapped',
    items: Mock.chatShortNoTool,
    tapTarget: () => find.byIcon(PdIcons.mic),
    screen: const P4eScreen(),
  );
}
