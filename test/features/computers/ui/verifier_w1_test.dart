// Wave 1 verifier fixes: the Removed dialog on any screen, Forget does not
// report itself as a removal, access before the first hello, self-unpair
// sends its token in the body (and over https for an https address), and
// the pairing form can be scrolled above the keyboard.
// Owner: W1-D (tests of the computers / pairing UI).

import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/app.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/di/di.dart';
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/features/computers/data/computer.dart';
import 'package:playdown_mobile/features/computers/ui/computer_view.dart';
import 'package:playdown_mobile/features/computers/ui/cubits.dart';
import 'package:playdown_mobile/features/computers/ui/wiring.dart';
import 'package:playdown_mobile/features/pairing/data/cubits.dart';
import 'package:playdown_mobile/features/pairing/ui/pair_add_screen.dart';
import 'package:playdown_mobile/features/pairing/ui/pair_progress_screen.dart';
import 'package:playdown_mobile/features/pairing/ui/pair_routes.dart';

import 'support.dart';

void main() {
  group('Removed dialog on any screen (app builder)', () {
    testWidgets('a revoke while on Settings shows the dialog; Back to computers opens P6', (tester) async {
      final store = FakeStore([saved()], {'mb': 'tok-mb'});
      final links = FakeLinks()..set('mb', up());
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        AppScope(
          setups: liveOverrides(store, links),
          child: const PlaydownApp(initialLocation: '/settings'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Removed from MacBook Kerja'), findsNothing);

      links.set('mb', const LinkStatus(state: LinkState.refused, error: 'revoked'));
      await tester.pumpAndSettle();
      expect(find.text('Removed from MacBook Kerja'), findsOneWidget);
      expect(find.text('Back to computers'), findsOneWidget);

      await tester.tap(find.text('Back to computers'));
      await tester.pumpAndSettle();
      expect(find.text('Removed from MacBook Kerja'), findsNothing);
      expect(find.text('Computers'), findsWidgets);
      expect(find.text('Removed'), findsOneWidget, reason: 'the card says Removed');
    });
  });

  group('Forget', () {
    test('is not reported as "removed" when the computer then closes the link', () async {
      final store = FakeStore([saved()], {'mb': 'tok-mb'});
      final links = FakeLinks()..set('mb', up());
      final c = appDeps(liveOverrides(store, links));
      addTearDown(c.close);
      await c.read<ComputerActions>().forget('mb');
      expect(store.forgotten, ['mb']);
      // The dialog for this id was claimed: no listener will show it.
      expect(c.read<RemovedShownCubit>().claim('mb'), isFalse);
    });
  });

  group('access before the first hello', () {
    test('connected but no hello yet: the stored access holds', () {
      final c = saved(access: 'view');
      const noHello = LinkStatus(state: LinkState.up, addr: '100.88.14.7:7423', kind: 'tailscale');
      expect(ComputerView.live(c, noHello).viewOnly, isTrue);
      expect(ComputerView.live(c, noHello).statusLine, 'Connected · Tailscale · View only');
      // After the hello the link's word wins.
      expect(ComputerView.live(c, up()).viewOnly, isFalse);
      expect(ComputerView.live(saved(), up(viewOnly: true)).viewOnly, isTrue);
    });
  });

  group('self-unpair (S-C1)', () {
    test('unpairUri', () {
      expect(unpairUri('10.0.2.2:7499').toString(), 'http://10.0.2.2:7499/unpair');
      expect(unpairUri('mac.tail1.ts.net:443', https: true).toString(), 'https://mac.tail1.ts.net/unpair');
      expect(unpairUri('[fd7a::1]:7423').toString(), 'http://[fd7a::1]:7423/unpair');
      expect(unpairUri('192.168.1.2').toString(), 'http://192.168.1.2:7423/unpair');
      expect(unpairUri('https://mac.tail1.ts.net').toString(), 'https://mac.tail1.ts.net/unpair');
      expect(unpairUri(''), isNull);
    });

    test('the token goes in the JSON body, never in the URL', () async {
      HttpOverrides.global = null; // flutter_test mocks HttpClient otherwise
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final seen = <(String, String, String?)>[];
      server.listen((req) async {
        final body = await utf8.decoder.bind(req).join();
        seen.add((req.method, req.uri.toString(), body));
        req.response.statusCode = 204;
        await req.response.close();
      });
      final c = SavedComputer(
        id: 'x',
        name: 'Mac',
        addrs: [
          const SavedAddr(addr: '127.0.0.1:1', kind: 'lan'),
          SavedAddr(addr: '127.0.0.1:${server.port}', kind: 'lan'),
        ],
        access: 'full',
        added: DateTime(2026),
      );
      expect(await httpUnpair(c, 'tok-123', timeout: const Duration(seconds: 2)), isTrue);
      expect(seen, hasLength(1));
      expect(seen.single.$1, 'POST');
      expect(seen.single.$2, '/unpair');
      expect(jsonDecode(seen.single.$3!), {'dt': 'tok-123'});
    });

    // A server on the "Wi-Fi" address that counts what reaches it; Tailscale
    // is a port nobody listens on.
    Future<(bool, int)> forget({required bool wifiToo, bool only = false}) async {
      final wifi = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final gone = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final ts = '127.0.0.1:${gone.port}';
      await gone.close();
      var hits = 0;
      wifi.listen((r) {
        hits++;
        r.response
          ..statusCode = 204
          ..close();
      });
      addTearDown(() => wifi.close(force: true));
      final lan = '127.0.0.1:${wifi.port}';
      final c = SavedComputer(
        id: 'a',
        name: 'Mac',
        addrs: [if (!only) SavedAddr(addr: ts, kind: 'tailscale'), SavedAddr(addr: lan, kind: 'lan')],
        access: 'full',
        added: DateTime(2026),
        lastAddr: lan,
        wifiToo: wifiToo,
      );
      return (await httpUnpair(c, 'tok', timeout: const Duration(seconds: 2)), hits);
    }

    test('Tailscale fails: Wi-Fi gets the key only when it is turned on, or is all there is', () async {
      expect(await forget(wifiToo: false), (false, 0));
      expect(await forget(wifiToo: true), (true, 1));
      expect(await forget(wifiToo: false, only: true), (true, 1));
    });
  });

  group('pairing form above the keyboard', () {
    testWidgets('tablet landscape with the keyboard up: Connect can be scrolled to and pressed', (tester) async {
      final starter = FakeStarter();
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = const FakeViewPadding(bottom: 420);
      addTearDown(tester.view.reset);
      final router = testRouter('/t/pair?c=K7Q2-9XMF&a=10.0.2.2%3A7499', {
        '/t/pair': (s) => PairAddScreen(link: pairLinkFromUri(s.uri)),
        '/t/pair/wait': (_) => const PairProgressScreen(),
      });
      await tester.pumpWidget(
        AppScope(
          setups: [put(PairStart(starter.call))],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      final connect = find.text('Connect');
      expect(connect, findsOneWidget);
      // Below the keyboard at first (y > 800 - 420).
      await tester.ensureVisible(connect);
      await tester.pumpAndSettle();
      expect(tester.getCenter(connect).dy, lessThan(800 - 420));
      await tester.tap(connect);
      await tester.pumpAndSettle();
      expect(starter.starts, hasLength(1));
      expect(starter.starts.single.addrs, ['10.0.2.2:7499']);
    });
  });
}
