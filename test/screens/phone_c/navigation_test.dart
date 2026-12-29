// Navigation between the phone_c screens with a router that mirrors the
// phone_c rows of lib/app/router.dart (the app router imports every screen
// group, see pc_golden.dart). Owner: phone_c screen builder.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/screens/phone_c/p6.dart';
import 'package:playdown_mobile/screens/phone_c/p7.dart';
import 'package:playdown_mobile/screens/phone_c/p7b.dart';
import 'package:playdown_mobile/screens/phone_c/p7c.dart';
import 'package:playdown_mobile/screens/phone_c/p8.dart';
import 'package:playdown_mobile/screens/phone_c/p9.dart';

GoRouter _router() => GoRouter(
  initialLocation: '/computers',
  routes: [
    GoRoute(path: '/computers', builder: (_, _) => const P6Screen()),
    GoRoute(
      path: '/computers/:cid',
      builder: (_, s) => s.uri.queryParameters['tab'] == 'meters'
          ? P7bScreen(computerId: s.pathParameters['cid']!)
          : P7Screen(computerId: s.pathParameters['cid']!),
    ),
    GoRoute(
      path: '/files/:fid',
      builder: (_, s) => P7cScreen(
        folderId: s.pathParameters['fid']!,
        path: s.uri.queryParameters['path'] ?? 'src/chats',
      ),
      routes: [
        GoRoute(
          path: 'edit',
          builder: (_, s) => P8Screen(
            folderId: s.pathParameters['fid']!,
            path: s.uri.queryParameters['path']!,
          ),
        ),
      ],
    ),
    GoRoute(path: '/settings', builder: (_, _) => const P9Screen()),
    GoRoute(path: '/welcome', builder: (_, _) => const SizedBox()),
    GoRoute(path: '/', builder: (_, _) => const SizedBox()),
  ],
);

void main() {
  testWidgets('P6 → P7 → P7c → P8 → back', (tester) async {
    tester.view.physicalSize = const Size(344, 744);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AppScope(
        child: MaterialApp.router(
          theme: buildPdTheme(),
          routerConfig: _router(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('MacBook Kerja'));
    await tester.pumpAndSettle();
    expect(find.byType(P7Screen), findsOneWidget);

    await tester.tap(find.text('Files').first);
    await tester.pumpAndSettle();
    expect(find.byType(P7cScreen), findsOneWidget);

    await tester.tap(find.text('list.ts'));
    await tester.pumpAndSettle();
    expect(find.byType(P8Screen), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(P7cScreen), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(P6Screen), findsOneWidget);
  });
}
