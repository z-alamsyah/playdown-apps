// P0 first open (PAIR-1): the drawn permission dialog in mock mode, the
// system ask (once) in live mode, "Pair a computer" opens the Add screen.
// Owner: W1-D.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/mock/fixtures.dart';
import 'package:playdown_mobile/platform/device_name.dart' show appSupportDirProvider;
import 'package:playdown_mobile/platform/fake_platform.dart';
import 'package:playdown_mobile/platform/platform.dart';
import 'package:playdown_mobile/screens/phone_a/p0.dart';

import '../../computers/ui/support.dart';

void main() {
  testWidgets('mock: the drawn dialog; either answer closes it; Pair a computer → /pair', (tester) async {
    await pumpRouter(tester, testRouter('/welcome', {'/welcome': (_) => const P0Screen()}));
    expect(find.text(Mock.notifAllow), findsOneWidget);
    await tester.tap(find.text(Mock.notifDeny));
    await tester.pumpAndSettle();
    expect(find.text(Mock.notifAllow), findsNothing);
    await tester.tap(find.text('Pair a computer'));
    await tester.pumpAndSettle();
    expect(find.text('at /pair'), findsOneWidget);
  });

  testWidgets('live: no drawn dialog; the system is asked once, a refusal blocks nothing', (tester) async {
    final dir = await tester.runAsync(() => Directory.systemTemp.createTemp('pd-p0-'));
    addTearDown(() => dir!.deleteSync(recursive: true));
    final platform = FakePdPlatform(askAnswer: NotifyAsk.denied);
    await pumpRouter(
      tester,
      testRouter('/welcome', {'/welcome': (_) => const P0Screen()}),
      overrides: [
        ...liveOverrides(FakeStore(), FakeLinks()),
        pdPlatformProvider.overrideWithValue(platform),
        appSupportDirProvider.overrideWith((ref) async => dir!),
      ],
    );
    expect(find.text(Mock.notifAllow), findsNothing);
    await tester.runAsync(() async {
      for (var i = 0; i < 50 && platform.askCount == 0; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    await tester.pumpAndSettle();
    expect(platform.askCount, 1);
    await tester.tap(find.text('Pair a computer'));
    await tester.pumpAndSettle();
    expect(find.text('at /pair'), findsOneWidget);
  });
}
