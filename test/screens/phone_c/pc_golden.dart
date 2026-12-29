// phone_c golden harness: the same rendering as test/support/golden.dart
// (goldenScreen), but without importing lib/screens/registry.dart. The
// registry imports every screen group, so a half-built file in another group
// would stop our tests from compiling while agents work in parallel.
// Frame settings (clock, status-bar scrim) are copied from the registry rows
// for P6–P9.
//
// Owner: phone_c screen builder.

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/app/theme/tokens.dart';

import '../../support/frames.dart';
import '../../support/rounding.dart';

const _boundaryKey = ValueKey('pc-golden-boundary');

/// Clock and status-bar scrim per screen id (lib/screens/registry.dart).
const pcFrame = <String, (String, double)>{
  'P6': ('14:04', 0),
  'P7': ('14:04', 0),
  'P7b': ('14:04', 0),
  'P7c': ('14:05', .35),
  'P8': ('14:05', 0),
  'P9': ('14:06', 0),
};

Widget pcTestApp(Widget home, MediaQueryData mq) => AppScope(
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildPdTheme(),
    home: home,
    builder: (context, child) => MediaQuery(data: mq, child: child!),
  ),
);

/// Renders [widget] in the phone frame and matches `test/goldens/<name>.png`.
/// [frameId] picks the clock / scrim (defaults to [name]). With [size] the
/// widget renders frameless at that size, with [padding] as its insets.
Future<void> pcGolden(
  WidgetTester tester,
  String name,
  Widget widget, {
  String? frameId,
  Size? size,
  EdgeInsets padding = EdgeInsets.zero,
  Future<void> Function(WidgetTester tester)? before,
}) async {
  const metrics = FrameMetrics.phone;
  final canvas = size ?? metrics.size;
  tester.view.physicalSize = canvas;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  goldenFileComparator = RoundingComparator(
    Uri.file('${Directory.current.path}/test/goldens/golden_test.dart'),
  );

  final Widget framed;
  if (size != null) {
    framed = ColoredBox(
      color: PdColors.page,
      child: pcTestApp(
        widget,
        MediaQueryData(
          size: canvas,
          devicePixelRatio: 1,
          padding: padding,
          viewPadding: padding,
          textScaler: TextScaler.noScaling,
          platformBrightness: Brightness.dark,
        ),
      ),
    );
  } else {
    final (time, scrim) = pcFrame[frameId ?? name] ?? ('14:04', 0.0);
    framed = PhoneFrame(
      time: time,
      statusScrim: scrim,
      child: pcTestApp(widget, metrics.mediaQuery()),
    );
  }

  // flutter_test paints BoxShadows without blur (a solid band); the
  // reference has real CSS box-shadows, so draw them blurred. Reset before
  // the test ends: the binding checks debug flags before tear-downs run.
  debugDisableShadows = false;
  try {
    await tester.pumpWidget(
      RepaintBoundary(key: _boundaryKey, child: framed),
    );
    await tester.pump();
    if (before != null) await before(tester);
    try {
      await tester.pumpAndSettle(
        const Duration(milliseconds: 50),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 3),
      );
    } catch (_) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    await expectLater(
      find.byKey(_boundaryKey),
      matchesGoldenFile('$name.png'),
    );
  } finally {
    debugDisableShadows = true;
  }
}
