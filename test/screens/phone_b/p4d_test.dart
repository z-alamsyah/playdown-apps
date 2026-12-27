// Golden for P4d. Owner: phone_b screen builder.
// Update: flutter test --update-goldens test/screens/phone_b/p4d_test.dart
// Compare: python3 tool/compare.py test/goldens/P4d.png design/reference/11-P4d.png
//
// Reached from the plain session screen by a real tap (Model pill tapped); the
// P4dScreen class (which opens the state by itself) must match the same golden.
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/models.dart';
import 'package:playdown_mobile/screens/phone_b/p4d.dart';

import 'phone_b_golden.dart';

void main() {
  sessionStateGoldens(
    id: 'P4d',
    what: 'Model pill tapped',
    items: const <ChatItem>[],
    tapTarget: () => find.text('Opus 5.5'),
    screen: const P4dScreen(),
  );
}
