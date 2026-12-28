// Wave 2 pre-step: session and folder routes carry the computer
// (/session/:cid/:sid, /t/folder/:cid/:root); old one-id mock locations
// redirect to the new form.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:playdown_mobile/app/app.dart';
import 'package:playdown_mobile/app/router.dart';
import 'package:playdown_mobile/features/files/ui/files_providers.dart' show FilesRoutes;
import 'package:playdown_mobile/screens/phone_b/p4.dart';
import 'package:playdown_mobile/screens/phone_b/p5b.dart';
import 'package:playdown_mobile/screens/tablet_b/t3.dart';

const _phone = Size(360, 760);
const _tablet = Size(1180, 720);

void main() {
  group('location builders', () {
    test('encode each segment', () {
      expect(Routes.sessionOf('mac 1', 'ui-7/x'), '/session/mac%201/ui-7%2Fx');
      expect(Routes.sessionMetersOf('a', 't1'), '/session/a/t1/meters');
      expect(Routes.tFolderOf('a', '/Users/z/web app'), '/t/folder/a/%2FUsers%2Fz%2Fweb%20app');
      expect(Routes.tFolderOf('a', '/r', session: 'c1'), '/t/folder/a/%2Fr?session=c1');
    });
  });

  group('legacy redirects', () {
    test('mock ids go to the new form', () {
      expect(legacyRedirect(Uri.parse('/session/wave-2-build')), Routes.sessionOf('macbook', 'wave-2-build'));
      expect(legacyRedirect(Uri.parse('/session/release-notes/meters')),
          Routes.sessionMetersOf('macmini', 'release-notes'));
      expect(legacyRedirect(Uri.parse('/t/folder/web-app')), Routes.tFolderOf('macbook', '~/work/web-app'));
    });

    test('other ids and new-form locations are left alone', () {
      expect(legacyRedirect(Uri.parse('/session/t1')), isNull);
      expect(legacyRedirect(Uri.parse('/session/macbook/wave-2-build')), isNull);
      expect(legacyRedirect(Uri.parse('/t/folder/live')), isNull);
      expect(legacyRedirect(Uri.parse(Routes.tFolderOf('macbook', '~/work/web-app'))), isNull);
    });
  });

  group('phone <-> tablet', () {
    test('a session opens its folder with the tab active', () {
      expect(phoneToTablet(Uri.parse(Routes.sessionOf('macbook', 'pnpm-dev'))),
          Routes.tFolderOf('macbook', '~/work/web-app', session: 'pnpm-dev'));
      expect(
        phoneToTablet(Uri.parse(Routes.sessionOf('pc-1', 't3')), sessionRoot: (c, s) => c == 'pc-1' ? '/home/z/api' : null),
        Routes.tFolderOf('pc-1', '/home/z/api', session: 't3'),
      );
      expect(phoneToTablet(Uri.parse(Routes.sessionOf('pc-1', 't3'))), Routes.tHome);
      expect(phoneToTablet(Uri.parse(Routes.sessionMetersOf('macbook', 'wave-2-build'))),
          Routes.tFolderOf('macbook', '~/work/web-app', session: 'wave-2-build'));
    });

    test('folder and resume map to the new tablet form', () {
      expect(phoneToTablet(Uri.parse('/files/playdown')), Routes.tFolderOf('macmini', '~/oss/playdown'));
      expect(phoneToTablet(Uri.parse('/resume?folder=web-app')), Routes.tFolderOf('macbook', '~/work/web-app'));
    });

    test('tablet folder maps back', () {
      expect(tabletToPhone(Uri.parse(Routes.tFolderOf('pc-1', '/r', session: 'c1'))), Routes.sessionOf('pc-1', 'c1'));
      expect(tabletToPhone(Uri.parse(Routes.tFolderOf('macbook', '~/work/web-app'))), Routes.files('web-app'));
      // A live folder maps to its file browser (wave 4).
      expect(tabletToPhone(Uri.parse(Routes.tFolderOf('pc-1', '/r'))), FilesRoutes.browse('pc-1', '/r'));
      expect(tabletToPhone(Uri.parse('/t/folder/web-app')), Routes.files('web-app'));
    });
  });

  group('router', () {
    Future<GoRouter> pump(WidgetTester tester, String location, {Size size = _phone}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(child: PlaydownApp(initialLocation: location)));
      await tester.pumpAndSettle();
      final ctx = tester.element(find.byType(Navigator).first);
      return GoRouter.of(ctx);
    }

    String loc(GoRouter r) => r.routerDelegate.currentConfiguration.uri.toString();

    testWidgets('/session/:cid/:sid builds P4 with the computer', (tester) async {
      await pump(tester, Routes.sessionOf('pc 1', 'ui-7'));
      final p4 = tester.widget<P4Screen>(find.byType(P4Screen));
      expect(p4.computerId, 'pc 1');
      expect(p4.sessionId, 'ui-7');
    });

    testWidgets('meters route builds P5b with the computer', (tester) async {
      await pump(tester, Routes.sessionMetersOf('pc-1', 't2'));
      final p5b = tester.widget<P5bScreen>(find.byType(P5bScreen));
      expect(p5b.computerId, 'pc-1');
      expect(p5b.sessionId, 't2');
    });

    testWidgets('old mock session id redirects to the new form', (tester) async {
      final r = await pump(tester, '/session/wave-2-build');
      expect(loc(r), Routes.sessionOf('macbook', 'wave-2-build'));
      expect(tester.widget<P4Screen>(find.byType(P4Screen)).computerId, 'macbook');
    });

    testWidgets('old non-mock session id still opens P4 (no computer)', (tester) async {
      await pump(tester, '/session/t9');
      final p4 = tester.widget<P4Screen>(find.byType(P4Screen));
      expect(p4.sessionId, 't9');
      expect(p4.computerId, isNull);
    });

    testWidgets('/t/folder/:cid/:root builds T3 with the decoded root', (tester) async {
      await pump(tester, Routes.tFolderOf('pc-1', '/Users/z/web app', session: 'c1'), size: _tablet);
      final t3 = tester.widget<T3Screen>(find.byType(T3Screen));
      expect(t3.computerId, 'pc-1');
      expect(t3.root, '/Users/z/web app');
      expect(t3.sessionId, 'c1');
    });

    testWidgets('old mock folder id redirects and keeps the mock folder', (tester) async {
      final r = await pump(tester, '/t/folder/playdown', size: _tablet);
      expect(loc(r), Routes.tFolderOf('macmini', '~/oss/playdown'));
      final t3 = tester.widget<T3Screen>(find.byType(T3Screen));
      expect(t3.folderId, 'playdown');
      expect(t3.computerId, 'macmini');
    });

    testWidgets('a phone session location on a tablet opens its folder', (tester) async {
      final r = await pump(tester, '/session/pnpm-dev', size: _tablet);
      expect(loc(r), Routes.tFolderOf('macbook', '~/work/web-app', session: 'pnpm-dev'));
      expect(tester.widget<T3Screen>(find.byType(T3Screen)).sessionId, 'pnpm-dev');
    });

    testWidgets('a session on a tablet with Desk chosen opens in Desk', (tester) async {
      tester.view.physicalSize = _tablet;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final r = buildRouter(
        initialLocation: Routes.sessionOf('pc-1', 't3'),
        sessionRoot: (_, _) => '/home/z/api',
        onDesk: () => true,
      );
      addTearDown(r.dispose);
      late BuildContext at;
      await tester.pumpWidget(Builder(builder: (c) {
        at = c;
        return MediaQuery(data: const MediaQueryData(size: _tablet), child: Builder(builder: (c) {
          at = c;
          return const SizedBox();
        }));
      }));
      final to = await r.routeInformationParser.parseRouteInformationWithDependencies(
        RouteInformation(uri: Uri.parse(Routes.sessionOf('pc-1', 't3')), state: null),
        at,
      );
      expect(to.uri.path, Routes.tDesk);
      expect(to.uri.queryParameters, {'cid': 'pc-1', 'root': '/home/z/api', 'session': 't3'});
    });
  });
}
