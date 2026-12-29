// Interactions inside the phone_c screens that the golden / navigation
// tests do not cover: P6 FAB, P7 tabs + ⋮ Access (P6 / P7 parts: W1-D), P7c folder / breadcrumb /
// long press, P9 Keep connected + licences. Owner: phone_c screen builder.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/data/mock/fixtures.dart';
import 'package:playdown_mobile/screens/phone_c/p6.dart';
import 'package:playdown_mobile/screens/phone_c/p7.dart';
import 'package:playdown_mobile/screens/phone_c/p7c.dart';
import 'package:playdown_mobile/screens/phone_c/p9.dart';
import 'package:playdown_mobile/ui/chrome/chrome.dart';

/// Router whose leaf routes print their own location, so a test can check
/// where a tap went.
GoRouter _router(String initial, Widget Function(GoRouterState s) screen) =>
    GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(
          path: '/:a',
          builder: (_, s) => screen(s),
          routes: [
            GoRoute(
              path: ':b',
              builder: (_, s) => screen(s),
              routes: [GoRoute(path: ':c', builder: (_, s) => screen(s))],
            ),
          ],
        ),
      ],
    );

Future<void> _pump(WidgetTester tester, GoRouter router) async {
  tester.view.physicalSize = const Size(344, 744);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    AppScope(
      child: MaterialApp.router(theme: buildPdTheme(), routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

Widget _location(GoRouterState s) =>
    Scaffold(body: Center(child: Text('at ${s.uri}')));

void main() {
  testWidgets('P6 FAB opens the pairing Add screen (/pair)', (tester) async {
    await _pump(
      tester,
      _router(
        '/computers',
        (s) => s.uri.path == '/computers' ? const P6Screen() : _location(s),
      ),
    );
    await tester.tap(find.text(Mock.addComputer));
    await tester.pumpAndSettle();
    expect(find.text('at /pair'), findsOneWidget);
  });

  testWidgets('P7 tabs switch; ⋮ Access is read-only (D-5)', (tester) async {
    await _pump(tester, _router('/p7', (_) => const P7Screen()));
    expect(find.text('web-app'), findsOneWidget);
    await tester.tap(find.text('Meters'));
    await tester.pumpAndSettle();
    expect(find.text('Top processes'), findsOneWidget);
    await tester.tap(find.text('Projects'));
    await tester.pumpAndSettle();
    expect(find.text('web-app'), findsOneWidget);

    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Access: Full access'));
    await tester.pumpAndSettle();
    expect(find.text('Change it on the computer: Settings ▸ Devices.'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.text('Access: Full access'), findsOneWidget);
  });

  testWidgets('P7c folder, breadcrumb and long press', (tester) async {
    final router = _router(
      '/files/web-app',
      (s) => s.uri.path == '/files/web-app' && s.uri.query.isEmpty
          ? const P7cScreen()
          : _location(s),
    );
    await _pump(tester, router);
    await tester.longPress(find.text('api.ts'));
    await tester.pumpAndSettle();
    for (final a in ['Rename', 'Move', 'Copy path', 'Delete']) {
      expect(find.text(a), findsOneWidget);
    }
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    expect(find.text('Rename'), findsNothing);

    await tester.tap(find.text('components'));
    await tester.pumpAndSettle();
    expect(find.text('at /files/web-app?path=src%2Fchats%2Fcomponents'),
        findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();

    await tester.tap(find.text('src'));
    await tester.pumpAndSettle();
    expect(find.text('at /files/web-app?path=src'), findsOneWidget);
  });

  testWidgets('P9 Keep connected toggles; licences open', (tester) async {
    await _pump(tester, _router('/settings', (_) => const P9Screen()));
    PdSwitch keep() => tester.widget<PdSwitch>(
      find.descendant(
        of: find.ancestor(
          of: find.text(Mock.keepConnectedTitle),
          matching: find.byType(Stack),
        ).first,
        matching: find.byType(PdSwitch),
      ),
    );
    expect(keep().value, isTrue);
    await tester.tap(
      find.descendant(
        of: find.ancestor(
          of: find.text(Mock.keepConnectedTitle),
          matching: find.byType(Stack),
        ).first,
        matching: find.byType(PdSwitch),
      ),
    );
    await tester.pumpAndSettle();
    expect(keep().value, isFalse);

    await tester.scrollUntilVisible(find.text(Mock.licences), 200);
    await tester.tap(find.text(Mock.licences));
    await tester.pumpAndSettle();
    expect(find.byType(LicensePage), findsOneWidget);
  });
}
