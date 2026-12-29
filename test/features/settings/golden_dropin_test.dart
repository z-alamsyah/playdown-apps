// The live drop-ins draw exactly the existing goldens in mock mode (no
// overrides): P9LiveScreen = test/goldens/P9.png, T6LiveScreen = T6.png,
// T6bLiveScreen = T6b.png. Nothing here writes a golden: run without
// --update-goldens.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/settings/ui/p9_live.dart';
import 'package:playdown_mobile/features/settings/ui/tablet_settings_live.dart';

import '../../screens/phone_c/pc_golden.dart';
import '../../support/golden.dart';

void main() {
  testWidgets('P9LiveScreen matches P9.png', (t) => pcGolden(t, 'P9', const P9LiveScreen()));

  testWidgets('P9LiveScreen full page matches P9_full.png', (tester) async {
    const pad = EdgeInsets.only(top: 30, bottom: 18);
    tester.view.physicalSize = const Size(344, 744);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      pcTestApp(const P9LiveScreen(), const MediaQueryData(size: Size(344, 744), padding: pad, viewPadding: pad)),
    );
    final extent = tester
        .state<ScrollableState>(
          find.descendant(of: find.byKey(const ValueKey('p9-list')), matching: find.byType(Scrollable)),
        )
        .position
        .maxScrollExtent;
    tester.view.reset();
    await pcGolden(
      tester,
      'P9_full',
      const P9LiveScreen(),
      size: Size(344, 744 + extent.ceilToDouble()),
      padding: pad,
    );
  });

  testWidgets('T6LiveScreen matches T6.png', (t) => goldenScreen(t, 'T6', const T6LiveScreen()));
  testWidgets('T6bLiveScreen matches T6b.png', (t) => goldenScreen(t, 'T6b', const T6bLiveScreen()));
}
