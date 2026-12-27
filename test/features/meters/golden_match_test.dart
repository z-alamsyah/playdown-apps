// The live drop-ins keep the golden look: in mock mode (no computers wired)
// they render pixel-identical to the existing goldens / mock widgets.
//
//   P5bLiveScreen            == test/goldens/P5b.png
//   P7 frame + ComputerMetersTab == test/goldens/P7b.png
//   LiveMetersPanel          == MetersPanel (side_panels.dart) as drawn in T4
//
// Matches only (never writes goldens: do not run with --update-goldens).

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/icons.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/app/theme/tokens.dart';
import 'package:playdown_mobile/data/mock/fixtures.dart';
import 'package:playdown_mobile/features/computers/ui/computer_view.dart';
import 'package:playdown_mobile/features/meters/meters.dart';
import 'package:playdown_mobile/screens/phone_c/widgets/common.dart' show PcPage;
import 'package:playdown_mobile/screens/tablet_b/widgets/side_panels.dart' show MetersPanel;
import 'package:playdown_mobile/ui/chrome/chrome.dart';

import '../../support/frames.dart';

const _boundary = ValueKey('w5a-boundary');

Widget _app(Widget home, MediaQueryData mq) => ProviderScope(
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildPdTheme(),
    home: home,
    builder: (context, child) => MediaQuery(data: mq, child: child!),
  ),
);

Future<void> _phoneGolden(WidgetTester tester, String name, String time, Widget widget) async {
  const metrics = FrameMetrics.phone;
  tester.view.physicalSize = metrics.size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  goldenFileComparator = LocalFileComparator(Uri.file('${Directory.current.path}/test/goldens/golden_test.dart'));
  debugDisableShadows = false;
  try {
    await tester.pumpWidget(
      RepaintBoundary(
        key: _boundary,
        child: PhoneFrame(time: time, statusScrim: 0, child: _app(widget, metrics.mediaQuery())),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await expectLater(find.byKey(_boundary), matchesGoldenFile('$name.png'));
  } finally {
    debugDisableShadows = true;
  }
}

/// P7's page (computer_detail.dart) with the Meters tab selected and the
/// live tab in place of `_MetersTab`, as the integrator will wire it.
class _P7bWithLiveTab extends StatelessWidget {
  const _P7bWithLiveTab();

  @override
  Widget build(BuildContext context) {
    final c = ComputerView.fromMock(Mock.macbook);
    return PcPage(
      content: [
        PdAppBar(
          onBack: () {},
          title: c.name,
          subtitle: [c.dot, c.statusLine],
          actions: [PdIconButton(PdIcons.more, tooltip: 'More', onPressed: () {})],
        ),
        PdPageTabs(labels: Mock.computerTabs, selected: 1, onSelect: (_) {}),
        Expanded(child: ComputerMetersTab(computer: c)),
      ],
    );
  }
}

void main() {
  testWidgets('P5bLiveScreen in mock mode == P5b golden', (tester) async {
    await _phoneGolden(tester, 'P5b', '14:03', const P5bLiveScreen());
  });

  testWidgets('ComputerMetersTab in mock mode == P7b golden', (tester) async {
    await _phoneGolden(tester, 'P7b', '14:04', const _P7bWithLiveTab());
  });

  testWidgets('LiveMetersPanel in mock mode == MetersPanel', (tester) async {
    tester.view.physicalSize = const Size(240, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    const mq = MediaQueryData(size: Size(240, 700));
    const key = ValueKey('panel');
    Widget wrap(Widget child) => RepaintBoundary(
      key: key,
      child: _app(Scaffold(backgroundColor: PdColors.low, body: child), mq),
    );

    await tester.pumpWidget(
      wrap(
        const MetersPanel(
          computer: Mock.macbook,
          meters: Mock.sessionMeters,
          limits: Mock.claudeLimits,
          processes: Mock.processes,
        ),
      ),
    );
    await tester.pump();
    final element = find.byKey(key).evaluate().single;
    final ui.Image before = (await tester.runAsync(() => captureImage(element)))!;

    await tester.pumpWidget(wrap(LiveMetersPanel(computerId: Mock.macbook.id)));
    await tester.pump();
    await expectLater(find.byKey(key), matchesReferenceImage(before));
  });
}
