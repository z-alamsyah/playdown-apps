// App shell smoke test: phone vs tablet routing picks the right home screen.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/app.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/router.dart';
import 'package:playdown_mobile/screens/phone_a/p1.dart';
import 'package:playdown_mobile/screens/phone_c/p6.dart';
import 'package:playdown_mobile/screens/tablet_a/t1.dart';
import 'package:playdown_mobile/screens/tablet_a/t5.dart';

Future<void> _pump(WidgetTester tester, Size size, String location) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(AppScope(child: PlaydownApp(initialLocation: location)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('phone size opens P1', (tester) async {
    await _pump(tester, const Size(360, 760), Routes.sessions);
    expect(find.byType(P1Screen), findsOneWidget);
  });

  testWidgets('tablet size opens T1 (redirect from /)', (tester) async {
    await _pump(tester, const Size(1180, 720), Routes.sessions);
    expect(find.byType(T1Screen), findsOneWidget);
  });

  testWidgets('phone /computers maps to tablet /t/computers', (tester) async {
    await _pump(tester, const Size(1180, 720), Routes.computers);
    expect(find.byType(T5Screen), findsOneWidget);
  });

  testWidgets('tablet route on a phone maps back', (tester) async {
    await _pump(tester, const Size(360, 760), Routes.tComputers);
    expect(find.byType(P6Screen), findsOneWidget);
  });
}
