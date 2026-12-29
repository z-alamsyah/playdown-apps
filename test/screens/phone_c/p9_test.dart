// Golden for P9 · Settings. Owner: phone_c screen builder.
// Update: flutter test --update-goldens test/screens/phone_c/p9_test.dart
// Compare: python3 tool/compare.py test/goldens/P9.png design/reference/20-P9.png
//
// P9 scrolls: 'P9' is the first viewport (matches the reference);
// 'P9_full' is the whole page, frameless, 344px wide (status bar and gesture
// bar insets kept as padding) for review.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/phone_c/p9.dart';

import 'pc_golden.dart';

void main() {
  testWidgets(
    'P9 golden (first viewport)',
    (tester) => pcGolden(tester, 'P9', const P9Screen()),
  );

  testWidgets('P9 full-height golden', (tester) async {
    const pad = EdgeInsets.only(top: 30, bottom: 18);
    tester.view.physicalSize = const Size(344, 744);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      pcTestApp(
        const P9Screen(),
        const MediaQueryData(
          size: Size(344, 744),
          padding: pad,
          viewPadding: pad,
        ),
      ),
    );
    final extent = tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byKey(const ValueKey('p9-list')),
            matching: find.byType(Scrollable),
          ),
        )
        .position
        .maxScrollExtent;
    tester.view.reset();
    await pcGolden(
      tester,
      'P9_full',
      const P9Screen(),
      size: Size(344, 744 + extent.ceilToDouble()),
      padding: pad,
    );
  });

  testWidgets('P9 Turn on hides the card and enables the toggles', (
    tester,
  ) async {
    await tester.pumpWidget(
      pcTestApp(const P9Screen(), const MediaQueryData(size: Size(344, 744))),
    );
    expect(find.text('Notifications are off'), findsOneWidget);
    await tester.tap(find.text('Turn on'));
    await tester.pumpAndSettle();
    expect(find.text('Notifications are off'), findsNothing);
    expect(
      find.byWidgetPredicate((w) => w is Opacity && w.opacity < .5),
      findsNothing,
    );
  });
}
