// Interaction tests for the phone_a flows inside the real app router:
// P1 → Filter (P2), P1 → New session (P3) → Change (P3b) → Use, Terminal hides
// Resume, All → P3c → Back / resume, P0 dialog, P1b banners, P1 card actions,
// chip ✕, Idle Show/Hide, Start agent / Resume → session.
// Owner: phone_a screen builder.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/app.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/icons.dart';
import 'package:playdown_mobile/app/router.dart';
import 'package:playdown_mobile/screens/phone_a/p1.dart';
import 'package:playdown_mobile/screens/phone_a/p1b.dart';
import 'package:playdown_mobile/screens/phone_a/p3c.dart';
import 'package:playdown_mobile/screens/phone_b/p4.dart';
import 'package:playdown_mobile/ui/chrome/chrome.dart';

import '../../support/golden.dart';

Future<void> _app(WidgetTester tester, String location) async {
  tester.view.physicalSize = const Size(360, 760);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(AppScope(child: PlaydownApp(initialLocation: location)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Filter opens the filter sheet and applies', (tester) async {
    await _app(tester, Routes.sessions);
    await tester.tap(find.text('Filter · 2'));
    await tester.pumpAndSettle();
    expect(find.text('Show 3 sessions'), findsOneWidget);

    // Unticking web-app and adding Idle widens the list to every MacBook
    // Kerja session.
    await tester.tap(find.text('web-app').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Idle').last);
    await tester.pumpAndSettle();
    expect(find.text('Show 4 sessions'), findsOneWidget);
    await tester.tap(find.text('Show 4 sessions'));
    await tester.pumpAndSettle();
    expect(find.text('Show 4 sessions'), findsNothing);
    expect(find.text('Filter · 1'), findsOneWidget);
    // Idle was ticked, so its section is open and the 4th session is listed.
    expect(find.text('api tests'), findsOneWidget);
    expect(find.text('Hide'), findsOneWidget);
  });

  testWidgets('Filter Reset clears computers and folders', (tester) async {
    await _app(tester, Routes.sessions);
    await tester.tap(find.text('Filter · 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(find.text('Show 6 sessions'), findsOneWidget);
    await tester.tap(find.text('Show 6 sessions'));
    await tester.pumpAndSettle();
    expect(find.text('Filter · 2'), findsNothing);
    expect(find.text('Filter'), findsOneWidget);
    expect(find.text('Release notes'), findsOneWidget);
  });

  testWidgets('P1: chip ✕ removes a filter', (tester) async {
    await _app(tester, Routes.sessions);
    // ✕ on the web-app chip drops that folder from the filter.
    await tester.tap(find.byType(PdCloseGlyph).last);
    await tester.pumpAndSettle();
    expect(find.text('Filter · 1'), findsOneWidget);
  });

  testWidgets('P1: Allow clears the card; Idle Show/Hide', (tester) async {
    await _app(tester, Routes.sessions);
    expect(find.text('Needs you'), findsOneWidget);
    await tester.tap(find.text('Allow'));
    await tester.pumpAndSettle();
    expect(find.text('Project module revamp'), findsNothing);
    expect(find.text('Needs you'), findsNothing);

    await tester.tap(find.text('Show'));
    await tester.pumpAndSettle();
    expect(find.text('api tests'), findsOneWidget);
    await tester.tap(find.text('Hide'));
    await tester.pumpAndSettle();
    expect(find.text('api tests'), findsNothing);
  });

  testWidgets('P1: a card opens its session', (tester) async {
    await _app(tester, Routes.sessions);
    await tester.tap(find.text('pnpm dev'));
    await tester.pumpAndSettle();
    expect(find.byType(P4Screen), findsOneWidget);
  });

  testWidgets('New session: Terminal hides Resume; Change picks a folder', (tester) async {
    await _app(tester, Routes.sessions);
    await tester.tap(find.text('New session'));
    await tester.pumpAndSettle();
    expect(find.text('Start agent'), findsOneWidget);
    expect(find.text('RESUME IN WEB-APP'), findsOneWidget);

    await tester.tap(find.text('Terminal'));
    await tester.pumpAndSettle();
    expect(find.text('RESUME IN WEB-APP'), findsNothing);
    expect(find.text('Start terminal'), findsOneWidget);
    await tester.tap(find.text('Agent'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    expect(find.text('Use web-app'), findsOneWidget);
    await tester.tap(find.text('Mac mini'));
    await tester.pumpAndSettle();
    expect(find.text('OPEN ON MAC MINI'), findsOneWidget);
    await tester.tap(find.text('Use playdown'));
    await tester.pumpAndSettle();
    expect(find.text('RESUME IN PLAYDOWN'), findsOneWidget);
    expect(find.text('Mac mini · ~/oss/playdown'), findsOneWidget);
  });

  testWidgets('All opens P3c and Back returns to P1', (tester) async {
    await _app(tester, Routes.sessions);
    await tester.tap(find.text('New session'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    expect(find.byType(P3cScreen), findsOneWidget);
    expect(find.text('Resume a session'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'playwright');
    await tester.pumpAndSettle();
    expect(find.text('Set up Playwright'), findsOneWidget);
    expect(find.text('Wave 2 build'), findsNothing);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(P1Screen), findsOneWidget);
  });

  testWidgets('P3c: a row resumes the session in place of P3c', (tester) async {
    await _app(tester, Routes.sessions);
    await tester.tap(find.text('New session'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wave 2 build'));
    await tester.pumpAndSettle();
    expect(find.byType(P4Screen), findsOneWidget);
    expect(find.byType(P3cScreen), findsNothing);
  });

  for (final label in ['Start agent', 'Project module revamp']) {
    testWidgets('P3: "$label" closes the sheet and opens a session', (tester) async {
      await _app(tester, Routes.sessions);
      await tester.tap(find.text('New session'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
      expect(find.byType(P4Screen), findsOneWidget);
      expect(find.text('Start agent'), findsNothing);
    });
  }

  testWidgets('P0: either answer closes the permission dialog', (tester) async {
    await _app(tester, Routes.welcome);
    expect(find.text("Don't allow"), findsOneWidget);
    await tester.tap(find.text("Don't allow"));
    await tester.pumpAndSettle();
    expect(find.text("Don't allow"), findsNothing);
    expect(find.text('Welcome to Playdown'), findsOneWidget);
    // "Pair a computer" opens the pairing Add screen (/pair): covered by
    // test/screens/phone_a/p0_test.dart (W1-D) until the router maps /pair.
  });

  testWidgets('P1b: ✕ shows the next banner, "+1 more" lists all', (tester) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(pdTestApp(const P1bScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Project module revamp needs you'), findsOneWidget);
    expect(find.text('+1 more · Release notes finished'), findsOneWidget);

    await tester.tap(find.text('+1 more · Release notes finished'));
    await tester.pumpAndSettle();
    expect(find.text('Release notes finished'), findsOneWidget);
    expect(find.text('Project module revamp needs you'), findsOneWidget);

    await tester.tap(find.byIcon(PdIcons.close).first);
    await tester.pumpAndSettle();
    expect(find.text('Project module revamp needs you'), findsNothing);
    expect(find.text('Release notes finished'), findsOneWidget);
  });
}
