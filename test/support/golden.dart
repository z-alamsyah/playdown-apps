// Golden harness. Renders a widget inside the mockup device frame at DPR 1
// and compares it with test/goldens/<name>.png.
//
//   testWidgets('P1', (t) => goldenScreen(t, 'P1', const P1Screen()));
//
// Produce / refresh goldens (only your own ids):
//   flutter test --update-goldens test/screens/phone_a/
// Then compare with the reference:
//   python3 tool/compare.py test/goldens/P1.png design/reference/01-P1.png
// or all at once: tool/compare_all.sh
//
// Frame, clock and status-bar dimming come from lib/screens/registry.dart
// for known screen ids; pass tablet/time/statusScrim/size to override.
//
// Owner: foundation.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/app/theme/tokens.dart';
import 'package:playdown_mobile/screens/registry.dart';

import 'frames.dart';
import 'rounding.dart';

const _boundaryKey = ValueKey('pd-golden-boundary');

/// Wraps [home] in the app theme + a ProviderScope, with [mediaQuery] forced
/// (MaterialApp would otherwise use the test view's metrics).
Widget pdTestApp(Widget home, {MediaQueryData? mediaQuery, List<Override> overrides = const []}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildPdTheme(),
      home: home,
      builder: mediaQuery == null
          ? null
          : (context, child) => MediaQuery(data: mediaQuery, child: child!),
    ),
  );
}

/// Points matchesGoldenFile at test/goldens/ whatever folder the test is in.
void useGoldenDir() {
  final dir = '${Directory.current.path}/test/goldens';
  goldenFileComparator = RoundingComparator(Uri.file('$dir/golden_test.dart'));
}

/// Renders [widget] for screen [name] and matches `test/goldens/<name>.png`.
///
/// [tablet], [time], [statusScrim] default to the registry entry for [name]
/// (phone, '14:04', 0 when [name] is not a registered screen id).
/// [size] renders without a device frame at that size (T0 legend panel).
/// [realShadows] draws BoxShadow blur like the browser (flutter_test turns
/// it off by default).
Future<void> goldenScreen(
  WidgetTester tester,
  String name,
  Widget widget, {
  bool? tablet,
  String? time,
  double? statusScrim,
  Size? size,
  List<Override> overrides = const [],
  Future<void> Function(WidgetTester tester)? before,
  bool realShadows = true,
}) async {
  final spec = screenSpec(name);
  final frameless = size != null || spec?.frame == ScreenFrame.none;
  final isTablet = tablet ?? spec?.frame == ScreenFrame.tablet;
  final metrics = isTablet ? FrameMetrics.tablet : FrameMetrics.phone;
  final canvas = size ?? spec?.size ?? metrics.size;

  tester.view.physicalSize = canvas;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  useGoldenDir();

  final Widget framed;
  if (frameless) {
    framed = ColoredBox(
      color: PdColors.page,
      child: pdTestApp(widget,
          mediaQuery: MediaQueryData(
            size: canvas,
            devicePixelRatio: 1,
            textScaler: TextScaler.noScaling,
            platformBrightness: Brightness.dark,
          ),
          overrides: overrides),
    );
  } else {
    final app = pdTestApp(widget, mediaQuery: metrics.mediaQuery(), overrides: overrides);
    final t = time ?? spec?.time ?? '14:04';
    final s = statusScrim ?? spec?.statusScrim ?? 0;
    framed = isTablet
        ? TabletFrame(time: t, statusScrim: s, child: app)
        : PhoneFrame(time: t, statusScrim: s, child: app);
  }

  // flutter_test paints BoxShadows without blur (a solid offset band); the
  // references have real CSS box-shadows, so draw them blurred. Reset before
  // the test ends: the binding checks debug flags before tear-downs run.
  final shadowsWereDisabled = debugDisableShadows;
  debugDisableShadows = !realShadows;
  try {
    await tester.pumpWidget(RepaintBoundary(key: _boundaryKey, child: framed));
    await tester.pump();
    if (before != null) await before(tester);
    // Let entry animations finish; screens with endless animations still render.
    try {
      await tester.pumpAndSettle(const Duration(milliseconds: 50), EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 3));
    } catch (_) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    await expectLater(find.byKey(_boundaryKey), matchesGoldenFile('$name.png'));
  } finally {
    debugDisableShadows = shadowsWereDisabled;
  }
}
