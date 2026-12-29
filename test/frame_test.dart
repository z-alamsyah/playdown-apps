// Smoke tests for the golden harness: the device frames render, the app area
// gets the right MediaQuery, and the frame-only goldens match.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/theme/tokens.dart';

import 'support/frames.dart';
import 'support/golden.dart';

void main() {
  testWidgets('phone frame gives the app 344x744 with status/gesture padding', (tester) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late MediaQueryData seen;
    await tester.pumpWidget(PhoneFrame(
      child: pdTestApp(
        Builder(builder: (context) {
          seen = MediaQuery.of(context);
          return const SizedBox.expand();
        }),
        mediaQuery: FrameMetrics.phone.mediaQuery(),
      ),
    ));
    expect(seen.size, const Size(344, 744));
    expect(seen.padding, const EdgeInsets.only(top: 30, bottom: 18));
    expect(seen.devicePixelRatio, 1);
  });

  testWidgets('tablet frame gives the app 1160x700 with status padding', (tester) async {
    tester.view.physicalSize = const Size(1180, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late MediaQueryData seen;
    await tester.pumpWidget(TabletFrame(
      child: pdTestApp(
        Builder(builder: (context) {
          seen = MediaQuery.of(context);
          return const SizedBox.expand();
        }),
        mediaQuery: FrameMetrics.tablet.mediaQuery(),
      ),
    ));
    expect(seen.size, const Size(1160, 700));
    expect(seen.padding, const EdgeInsets.only(top: 30));
  });

  // Frame-only goldens (empty --bg screen). Compare with any reference to
  // check the bezel/status bar/gesture bar, e.g.:
  //   python3 tool/compare.py test/goldens/frame_phone.png design/reference/01-P1.png
  testWidgets('frame_phone golden', (tester) async {
    await goldenScreen(tester, 'frame_phone', const ColoredBox(color: PdColors.bg), time: '14:02');
  });

  testWidgets('frame_tablet golden', (tester) async {
    await goldenScreen(tester, 'frame_tablet', const ColoredBox(color: PdColors.bg),
        tablet: true, time: '14:02');
  });

  testWidgets('type specimen golden (fonts + icons load)', (tester) async {
    await goldenScreen(
      tester,
      'specimen',
      Material(
        color: PdColors.bg,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 40, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Sessions', style: PdText.appBarTitle),
              Text('Project module revamp', style: PdText.cardTitle),
              Text('Needs you 1', style: PdText.section),
              Text('Bold 700 weight', style: PdText.badge.copyWith(fontSize: 15)),
              Text('pnpm test --filter chats', style: PdText.inlineCode),
              const Row(children: [
                Icon(Icons.chat), Icon(Icons.laptop_outlined), Icon(Icons.folder),
                Icon(Icons.settings), Icon(Icons.terminal), Icon(Icons.speed),
              ]),
            ],
          ),
        ),
      ),
      time: '14:04',
    );
  });
}
