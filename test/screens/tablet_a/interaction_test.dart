// Interaction tests for the tablet_a screens: taps reach the T2 dialog, the
// T5 detail and the T6 sections, and the rail / folder bar navigate through
// the real router. Owner: tablet_a screen builder.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/app.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/router.dart';
import 'package:playdown_mobile/app/theme/tokens.dart';
import 'package:playdown_mobile/screens/tablet_a/t1.dart';
import 'package:playdown_mobile/screens/tablet_a/t2.dart';
import 'package:playdown_mobile/screens/tablet_a/t5.dart';
import 'package:playdown_mobile/screens/tablet_a/t6.dart';
import 'package:playdown_mobile/screens/tablet_a/t6b.dart';
import 'package:playdown_mobile/screens/tablet_b/t3.dart';
import 'package:playdown_mobile/ui/chrome/chrome.dart';

import '../../support/golden.dart';

const _tablet = Size(1180, 720);

Future<void> _pumpScreen(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = _tablet;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(pdTestApp(screen));
  await tester.pumpAndSettle();
}

Future<void> _pumpApp(WidgetTester tester, String location) async {
  tester.view.physicalSize = _tablet;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(AppScope(child: PlaydownApp(initialLocation: location)));
  await tester.pumpAndSettle();
}

Finder _railItem(String label) => find.widgetWithText(PdRailItem, label);

/// The theme tile box around [label] when it has the selected (--primary) border.
Finder _tileSelected(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byWidgetPredicate(
    (w) =>
        w is Container &&
        w.decoration is BoxDecoration &&
        (w.decoration! as BoxDecoration).border == Border.all(color: PdColors.primary, width: 2),
  ),
);

void main() {
  testWidgets('T1: New session opens the dialog; computer switch; Cancel closes', (tester) async {
    await _pumpScreen(tester, const T1Screen());
    expect(find.byType(NewSessionDialog), findsNothing);
    await tester.tap(find.text('New session'));
    await tester.pumpAndSettle();
    expect(find.byType(NewSessionDialog), findsOneWidget);
    expect(find.text('~/work/web-app'), findsOneWidget);

    await tester.tap(find.text('Mac mini').last);
    await tester.pumpAndSettle();
    expect(find.text('~/oss/playdown-remote'), findsOneWidget);
    expect(find.text('~/work/web-app'), findsNothing);

    await tester.tap(find.text('Terminal'));
    await tester.pumpAndSettle();
    expect(find.text('Start terminal'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(NewSessionDialog), findsNothing);
  });

  testWidgets('T1: Idle Show reveals idle sessions', (tester) async {
    await _pumpScreen(tester, const T1Screen());
    expect(find.text('api tests'), findsNothing);
    await tester.tap(find.text('Show'));
    await tester.pumpAndSettle();
    expect(find.text('api tests'), findsOneWidget);
    expect(find.text('Hide'), findsOneWidget);
  });

  testWidgets('T2 screen opens the dialog by itself', (tester) async {
    await _pumpScreen(tester, const T2Screen());
    expect(find.byType(NewSessionDialog), findsOneWidget);
    expect(find.text('Start agent'), findsOneWidget);
  });

  testWidgets('T5: selecting a computer and the Meters / Sessions tabs', (tester) async {
    await _pumpScreen(tester, const T5Screen());
    expect(find.text('Connected through Tailscale · Full access · Companion 0.7.0'), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(PdCard), matching: find.text('Mac mini')).first);
    await tester.pumpAndSettle();
    expect(find.text('Connected through Wi-Fi · Full access · Companion 0.7.0'), findsOneWidget);
    expect(find.text('playdown-remote'), findsWidgets);

    await tester.tap(find.text('Meters').last);
    await tester.pumpAndSettle();
    expect(find.text('91%'), findsWidgets);

    await tester.tap(find.text('Sessions').last);
    await tester.pumpAndSettle();
    expect(find.text('Release notes'), findsOneWidget);

    await tester.tap(find.text('Forget'));
    await tester.pumpAndSettle();
    expect(find.text('Forget this computer?'), findsOneWidget);
  });

  testWidgets('T5: project grid columns, + New opens the dialog, Open another folder asks for a path', (tester) async {
    await _pumpScreen(tester, const T5Screen());
    // CSS `1fr 1fr`: both columns at least half the row, the api-gateway card
    // never narrower than its single-line content.
    final api = tester.getRect(find.ancestor(of: find.text('api-gateway'), matching: find.byType(PdCard)));
    final add = tester.getRect(find.ancestor(of: find.text('Open another folder…'), matching: find.byType(PdCard)));
    expect(add.left - api.right, 10);
    expect(api.top, add.top);
    expect(api.height, add.height);

    await tester.tap(find.text('+ New').first);
    await tester.pumpAndSettle();
    expect(find.byType(NewSessionDialog), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(NewSessionDialog), findsNothing);

    // W1-D: "Open another folder…" runs workspace_open with a typed path.
    await tester.tap(find.text('Open another folder…'));
    await tester.pumpAndSettle();
    expect(find.byType(NewSessionDialog), findsNothing);
    expect(find.text('Folder on the computer'), findsOneWidget);
  });

  testWidgets('T6: theme and switches respond; sections open in place', (tester) async {
    await _pumpScreen(tester, const T6Screen());
    final wallpaper = find.byType(PdSwitch);
    expect(tester.widget<PdSwitch>(wallpaper).value, isFalse);
    await tester.tap(wallpaper);
    await tester.pumpAndSettle();
    expect(tester.widget<PdSwitch>(wallpaper).value, isTrue);

    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(_tileSelected('Dark'), findsOneWidget);
    expect(_tileSelected('Auto'), findsNothing);

    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();
    expect(find.text('Playdown 1.0.0'), findsOneWidget);
  });

  testWidgets('router: rail and settings navigation between tablet screens', (tester) async {
    await _pumpApp(tester, Routes.tHome);
    expect(find.byType(T1Screen), findsOneWidget);

    await tester.tap(_railItem('Computers'));
    await tester.pumpAndSettle();
    expect(find.byType(T5Screen), findsOneWidget);

    await tester.tap(_railItem('Settings'));
    await tester.pumpAndSettle();
    expect(find.byType(T6Screen), findsOneWidget);

    await tester.tap(find.text('Terminal & editor'));
    await tester.pumpAndSettle();
    expect(find.byType(T6bScreen), findsOneWidget);
    expect(find.text('Extra keys row'), findsOneWidget);

    await tester.tap(_railItem('Sessions'));
    await tester.pumpAndSettle();
    expect(find.byType(T1Screen), findsOneWidget);

    await tester.tap(find.text('Wave 2 build'));
    await tester.pumpAndSettle();
    expect(find.byType(T3Screen), findsOneWidget);
  });
}
