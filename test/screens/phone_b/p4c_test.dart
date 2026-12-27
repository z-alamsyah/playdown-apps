// Golden for P4c. Owner: phone_b screen builder.
// Update: flutter test --update-goldens test/screens/phone_b/p4c_test.dart
// Compare: python3 tool/compare.py test/goldens/P4c.png design/reference/10-P4c.png
//
// Reached from the plain session screen by a real tap (Mode pill tapped); the
// P4cScreen class (which opens the state by itself) must match the same golden.
import 'package:flutter/foundation.dart' show ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/models.dart';
import 'package:playdown_mobile/screens/phone_b/p4c.dart';

import 'phone_b_golden.dart';

void main() {
  sessionStateGoldens(
    id: 'P4c',
    what: 'Mode pill tapped',
    items: const <ChatItem>[],
    tapTarget: () => find.byKey(const ValueKey('composer-mode')),
    screen: const P4cScreen(),
  );
}
