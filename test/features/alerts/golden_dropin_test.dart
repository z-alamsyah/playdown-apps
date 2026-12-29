// The P1b / T3e drop-ins draw exactly the existing goldens (P1b.png,
// T3e.png) and keep the behaviour the existing tests check (nav_test P1b,
// workspace_test toasts). Nothing here writes a golden: run without
// --update-goldens.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/icons.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/features/alerts/ui/p1b_screen.dart';
import 'package:playdown_mobile/features/alerts/ui/t3e_screen.dart';
import 'package:playdown_mobile/screens/tablet_b/widgets/toast.dart';
import 'package:playdown_mobile/ui/chrome/chrome.dart';

import '../../support/golden.dart';

Future<void> _pumpTablet(WidgetTester t, Widget screen, {bool settle = true}) async {
  t.view.physicalSize = const Size(1160, 700);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    pdTestApp(
      screen,
      mediaQuery: const MediaQueryData(size: Size(1160, 700), padding: EdgeInsets.only(top: 30)),
    ),
  );
  if (settle) await t.pumpAndSettle();
}

void main() {
  testWidgets('P1bScreen drop-in matches P1b.png', (t) => goldenScreen(t, 'P1b', const P1bScreen()));

  testWidgets('T3eScreen drop-in matches T3e.png', (t) => goldenScreen(t, 'T3e', const T3eScreen(liveToasts: false)));

  testWidgets('P1b: ✕ shows the next banner, "+1 more" lists all (nav_test)', (tester) async {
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

  testWidgets('P1b: swipe up closes the banner; the next one shows', (tester) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(pdTestApp(const P1bScreen()));
    await tester.pumpAndSettle();
    await tester.fling(find.text('Project module revamp needs you'), const Offset(0, -200), 1500);
    await tester.pumpAndSettle();
    expect(find.text('Project module revamp needs you'), findsNothing);
    expect(find.text('Release notes finished'), findsOneWidget);
    expect(find.textContaining('more ·'), findsNothing);
  });

  testWidgets('T3e: toast ✕ closes the needs-you toast (workspace_test)', (t) async {
    await _pumpTablet(t, const T3eScreen(liveToasts: false));
    final toast = find.ancestor(of: find.text('Release notes needs you'), matching: find.byType(WsToast));
    await t.tap(find.descendant(of: toast, matching: find.byType(PdCloseGlyph)));
    await t.pumpAndSettle();
    expect(find.text('Release notes needs you'), findsNothing);
    expect(find.text('api tests finished'), findsOneWidget);
  });

  testWidgets('T3e: swipe right closes a toast', (t) async {
    await _pumpTablet(t, const T3eScreen(liveToasts: false));
    await t.fling(find.text('Release notes needs you'), const Offset(300, 0), 1500);
    await t.pumpAndSettle();
    expect(find.text('Release notes needs you'), findsNothing);
    expect(find.text('api tests finished'), findsOneWidget);
  });

  testWidgets('T3e: finished closes itself after 4 s (2.4 s left), needs-you stays (workspace_test)', (t) async {
    await _pumpTablet(t, const T3eScreen(), settle: false);
    expect(find.text('api tests finished'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    expect(find.text('api tests finished'), findsOneWidget);
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(find.text('api tests finished'), findsNothing);
    expect(find.text('Release notes needs you'), findsOneWidget);
  });

  testWidgets('T3e: tapping a toast opens its folder (workspace_test navigation)', (t) async {
    t.view.physicalSize = const Size(1160, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    Widget page(String name) => Scaffold(body: Center(child: Text('page:$name')));
    final router = GoRouter(
      initialLocation: '/t/folder/web-app',
      routes: [
        GoRoute(
          path: '/t',
          builder: (_, _) => page('home'),
          routes: [
            GoRoute(
              path: 'folder/:fid',
              builder: (_, s) =>
                  s.pathParameters['fid'] == 'web-app' ? const T3eScreen(liveToasts: false) : page('folder:${s.pathParameters['fid']}'),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(
      AppScope(
        child: MaterialApp.router(
          theme: buildPdTheme(),
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: const MediaQueryData(size: Size(1160, 700), padding: EdgeInsets.only(top: 30)),
            child: child!,
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Release notes needs you'));
    await t.pumpAndSettle();
    expect(find.text('page:folder:playdown'), findsOneWidget);
  });
}
