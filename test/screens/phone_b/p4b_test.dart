// Golden for P4b. Owner: phone_b screen builder.
// Update: flutter test --update-goldens test/screens/phone_b/p4b_test.dart
// Compare: python3 tool/compare.py test/goldens/P4b.png design/reference/09-P4b.png
//
// Reached from the plain session screen by a real tap (+ tapped); the
// P4bScreen class (which opens the state by itself) must match the same golden.
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/icons.dart';
import 'package:playdown_mobile/data/models.dart';
import 'package:playdown_mobile/screens/phone_b/p4b.dart';

import 'phone_b_golden.dart';

void main() {
  sessionStateGoldens(
    id: 'P4b',
    what: '+ tapped',
    items: const <ChatItem>[],
    tapTarget: () => find.byIcon(PdIcons.plus),
    screen: const P4bScreen(),
  );
}
