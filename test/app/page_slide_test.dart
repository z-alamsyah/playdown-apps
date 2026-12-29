// Pages slide in from the right and back, on Android too: the app itself,
// with its router and the theme it makes from the chosen palette.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:playdown_mobile/app/app.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/router.dart';
import 'package:playdown_mobile/screens/phone_b/p4.dart';

void main() {
  testWidgets('a page comes in from the right and leaves to the right', (t) async {
    t.view.physicalSize = const Size(360, 760);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const AppScope(child: PlaydownApp(initialLocation: Routes.sessions)));
    await t.pumpAndSettle();
    final router = GoRouter.of(t.element(find.byType(Navigator).first));
    router.push('/session/wave-2-build').ignore();
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    final page = find.byType(P4Screen);
    final coming = t.getTopLeft(page);
    expect(coming.dx, greaterThan(10));
    expect(coming.dy, 0);
    expect(t.getSize(page), const Size(360, 760));
    await t.pumpAndSettle();
    expect(t.getTopLeft(page), Offset.zero);

    router.pop();
    await t.pump();
    await t.pump(const Duration(milliseconds: 150));
    expect(t.getTopLeft(page).dx, greaterThan(10));
    await t.pumpAndSettle();
    expect(page, findsNothing);
  }, variant: const TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS}));
}
