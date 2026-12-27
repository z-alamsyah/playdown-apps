// Golden for P5. Owner: phone_b screen builder.
// Update: flutter test --update-goldens test/screens/phone_b/p5_test.dart
// Compare: python3 tool/compare.py test/goldens/P5.png design/reference/13-P5.png
//
// Reached from the plain session screen by a real tap (⋮ tapped); the
// P5Screen class (which opens the state by itself) must match the same golden.
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/icons.dart';
import 'package:playdown_mobile/data/mock/fixtures.dart';
import 'package:playdown_mobile/screens/phone_b/p5.dart';

import 'phone_b_golden.dart';

void main() {
  sessionStateGoldens(
    id: 'P5',
    what: '⋮ tapped',
    items: Mock.chatP5,
    tapTarget: () => find.byIcon(PdIcons.more),
    screen: const P5Screen(),
  );
}
