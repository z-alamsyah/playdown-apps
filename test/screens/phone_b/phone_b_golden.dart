// Shared golden helpers for the phone_b screens (P4…P5b).
// Owner: phone_b screen builder.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/models.dart';
import 'package:playdown_mobile/screens/phone_b/session_view.dart';

import '../../support/golden.dart';

/// flutter_test paints BoxShadows without blur; the mockup's soft shadows
/// (menu `0 8px 24px`, slider halo) are part of the picture, so draw them
/// while [body] runs. (Reset before the test ends: the binding checks the
/// debug flags before tear-downs run.)
Future<void> withRealShadows(Future<void> Function() body) async {
  debugDisableShadows = false;
  try {
    await body();
  } finally {
    debugDisableShadows = true;
  }
}

/// Two tests for a state of the session screen:
///  1. the plain session view (with the mockup's background transcript),
///     then a real tap on [tapTarget] → golden `test/goldens/<id>.png`;
///  2. the state's own screen class ([screen], which opens the state by
///     itself) must give the same picture.
void sessionStateGoldens({
  required String id,
  required String what,
  required List<ChatItem> items,
  required Finder Function() tapTarget,
  required Widget screen,
}) {
  testWidgets(
    '$id golden ($what)',
    (tester) => withRealShadows(
      () => goldenScreen(
        tester,
        id,
        SessionView(sessionId: 'wave-2-build', items: items),
        before: (t) => t.tap(tapTarget()),
      ),
    ),
  );

  testWidgets(
    '$id screen class shows the same state',
    (tester) => withRealShadows(() => goldenScreen(tester, id, screen)),
  );
}
