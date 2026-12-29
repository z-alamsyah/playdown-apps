// W6D-2: on the phone, a session opened from a notification sits on top of
// Sessions (P1), so Android Back returns to Sessions instead of closing the
// app. The tablet still replaces the stack.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:playdown_mobile/app/app.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/di/di.dart';
import 'package:playdown_mobile/app/router.dart';
import 'package:playdown_mobile/features/alerts/platform/alerts_platform_cubits.dart';
import 'package:playdown_mobile/features/alerts/platform/open_from_notification.dart';
import 'package:playdown_mobile/screens/phone_a/p1.dart';
import 'package:playdown_mobile/screens/phone_b/p4.dart';
import 'package:playdown_mobile/screens/tablet_b/t3.dart';

import '../features/alerts/platform/support.dart';

const _phone = Size(360, 760);
const _tablet = Size(1180, 720);

void main() {
  late AlertOpenHolder holder;

  Future<GoRouter> pump(WidgetTester tester, String location, {Size size = _phone}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    holder = AlertOpenHolder(
      linkOf: (_) => TestLink(up(sessions: [row('wave-2-build', 'blocked')])),
      isPaired: (_) => true,
      clock: TestClock(),
    );
    addTearDown(holder.dispose);
    await tester.pumpWidget(AppScope(
      setups: [put<AlertOpenHolder>(holder)],
      child: PlaydownApp(initialLocation: location),
    ));
    await tester.pumpAndSettle();
    return GoRouter.of(tester.element(find.byType(Navigator).first));
  }

  const tap = AlertOpenRequest(id: 'n1', computer: 'macbook', session: 'wave-2-build', ws: 'main', root: '~/work/web-app');

  testWidgets('phone: Android Back from a notification-opened P4 returns to Sessions', (tester) async {
    final router = await pump(tester, Routes.computers);
    holder.request(tap);
    await tester.pumpAndSettle();
    expect(find.byType(P4Screen), findsOneWidget);
    expect(router.canPop(), isTrue);

    final handled = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(handled, isTrue, reason: 'Back must not close the app');
    expect(find.byType(P1Screen), findsOneWidget);
    expect(find.byType(P4Screen), findsNothing);
    expect(router.canPop(), isFalse);
  });

  testWidgets('phone: from Sessions, Back still lands on Sessions (no double P1)', (tester) async {
    final router = await pump(tester, Routes.sessions);
    holder.request(tap);
    await tester.pumpAndSettle();
    expect(find.byType(P4Screen), findsOneWidget);

    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(find.byType(P1Screen), findsOneWidget);
    expect(router.canPop(), isFalse);
  });

  testWidgets('phone: a gone session opens Sessions only', (tester) async {
    final router = await pump(tester, Routes.computers);
    openAlertTarget(router, const AlertOpenTarget(computer: 'macbook'), tablet: false);
    await tester.pumpAndSettle();
    expect(find.byType(P1Screen), findsOneWidget);
    expect(router.canPop(), isFalse);
  });

  testWidgets('tablet: the folder replaces the stack (go)', (tester) async {
    final router = await pump(tester, Routes.tHome, size: _tablet);
    holder.request(tap);
    await tester.pumpAndSettle();
    expect(find.byType(T3Screen), findsOneWidget);
    final config = router.routerDelegate.currentConfiguration;
    expect(config.uri.path, startsWith('/t/folder/'));
    expect(config.matches.whereType<ImperativeRouteMatch>(), isEmpty, reason: 'tablet uses go, nothing pushed');
  });
}
