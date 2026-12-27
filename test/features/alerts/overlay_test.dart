// NOTIF-2 live: the AlertsOverlay over any screen, fed by an AlertCenter on
// fake links. Phone banners (P1b) and tablet toasts (T3e): tap opens the
// session, ✕ / swipe closes, Finished closes after 4 s, no banner for the
// session on screen, at most 3 toasts, "+N more" pill.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SemanticsNode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/features/alerts/alerts.dart';
import 'package:playdown_mobile/screens/tablet_b/widgets/toast.dart';
import 'package:playdown_mobile/ui/chrome/chrome.dart';

import 'fakes.dart';

class _Rig {
  _Rig() {
    center = AlertCenter(linkOf: (c) => links.putIfAbsent(c, FakeLink.new), prefsOf: (_) => const AlertPrefs(), poster: poster);
  }

  final links = <String, FakeLink>{};
  final poster = RecordingPoster();
  late final AlertCenter center;
  final opened = <(String, bool)>[];

  FakeLink get l => links['c1']!;

  Future<void> pump(WidgetTester t, {required bool tablet}) async {
    final size = tablet ? const Size(1160, 700) : const Size(344, 744);
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [alertCenterProvider.overrideWithValue(center)],
        child: MaterialApp(
          theme: buildPdTheme(),
          home: const Scaffold(body: Center(child: Text('screen'))),
          builder: (context, child) => MediaQuery(
            data: MediaQueryData(size: size, padding: const EdgeInsets.only(top: 30, bottom: 18)),
            child: AlertsOverlay(onOpen: (loc, tab) => opened.add((loc, tab)), child: child!),
          ),
        ),
      ),
    );
    center.setComputers([const AlertComputer(id: 'c1', name: 'B')]);
    l.up();
    l.workspaces([wsRow('win-1', '/Users/me/main')]);
    l.sessions([for (var i = 1; i <= 5; i++) row('t$i', 'working')]);
    await settle(t);
  }

  Future<void> block(WidgetTester t, List<String> blocked, {List<String> done = const []}) async {
    l.sessions([
      for (var i = 1; i <= 5; i++) row('t$i', blocked.contains('t$i') ? 'blocked' : (done.contains('t$i') ? 'done' : 'working')),
    ]);
    await settle(t);
  }
}

/// A semantics node's rect in screen coordinates.
Rect _globalRect(SemanticsNode n) {
  var rect = n.rect;
  for (SemanticsNode? x = n; x != null; x = x.parent) {
    final m = x.transform;
    if (m != null) rect = MatrixUtils.transformRect(m, rect);
  }
  return rect;
}

void main() {
  group('phone', () {
    testWidgets('NOTIF-2: "Terminal 1 needs you · B · main"; tap opens P4 for t1 and closes', (t) async {
      final r = _Rig();
      await r.pump(t, tablet: false);
      expect(find.byType(PdBanner), findsNothing);
      await r.block(t, ['t1']);
      expect(find.text('Terminal 1 needs you'), findsOneWidget);
      expect(find.text('B · main'), findsOneWidget);
      expect(find.text('screen'), findsOneWidget, reason: 'the screen stays under the banner');
      await t.tap(find.text('Terminal 1 needs you'));
      await t.pump();
      expect(r.opened, [('/session/c1/t1', false)]);
      expect(find.byType(PdBanner), findsNothing);
    });

    testWidgets('touches outside the banner reach the screen', (t) async {
      final r = _Rig();
      var taps = 0;
      t.view.physicalSize = const Size(344, 744);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        ProviderScope(
          overrides: [alertCenterProvider.overrideWithValue(r.center)],
          child: MaterialApp(
            theme: buildPdTheme(),
            home: Scaffold(body: Center(child: TextButton(onPressed: () => taps++, child: const Text('under')))),
            builder: (context, child) => AlertsOverlay(tablet: false, onOpen: (_, _) {}, child: child!),
          ),
        ),
      );
      r.center.setComputers([const AlertComputer(id: 'c1', name: 'B')]);
      r.l.up();
      r.l.sessions([row('t1', 'working')]);
      await settle(t);
      r.l.sessions([row('t1', 'blocked')]);
      await settle(t);
      expect(find.byType(PdBanner), findsOneWidget);
      await t.tap(find.text('under'));
      expect(taps, 1);
    });

    testWidgets('✕ closes; swipe up closes; Allow elsewhere withdraws', (t) async {
      final r = _Rig();
      await r.pump(t, tablet: false);
      await r.block(t, ['t1', 't2', 't3']);
      // Newest on top, the rest in the pill.
      expect(find.text('Terminal 3 needs you'), findsOneWidget);
      expect(find.text('+2 more · Terminal 2 needs you'), findsOneWidget);
      await t.tap(find.byType(PdCloseGlyph));
      await t.pumpAndSettle();
      expect(find.text('Terminal 3 needs you'), findsNothing);
      expect(find.text('Terminal 2 needs you'), findsOneWidget);
      expect(find.text('+1 more · Terminal 1 needs you'), findsOneWidget);
      await t.fling(find.text('Terminal 2 needs you'), const Offset(0, -200), 1500);
      await t.pumpAndSettle();
      expect(find.text('Terminal 2 needs you'), findsNothing);
      expect(find.text('Terminal 1 needs you'), findsOneWidget);
      expect(find.textContaining('more ·'), findsNothing);
      // Answered on another device: gone, notification cancelled too.
      await r.block(t, []);
      await t.pumpAndSettle();
      expect(find.byType(PdBanner), findsNothing);
      expect(r.poster.cancels, contains('c1/t1'));
    });

    testWidgets('W6V-3: a single banner\'s accessibility node covers only the banner card', (t) async {
      final semantics = t.ensureSemantics();
      final r = _Rig();
      await r.pump(t, tablet: false);
      await r.block(t, ['t1']);
      expect(find.byType(PdBanner), findsOneWidget);
      expect(find.byType(PdMorePill), findsNothing, reason: 'exactly one banner, no pill');
      final card = t.getRect(find.byType(PdBanner));
      expect(card.topLeft, const Offset(8, 30 + 6));
      expect(_globalRect(t.getSemantics(find.text('Terminal 1 needs you'))), card);
      semantics.dispose();
    });

    testWidgets('"+1 more" lists them all', (t) async {
      final r = _Rig();
      await r.pump(t, tablet: false);
      await r.block(t, ['t1', 't2']);
      await t.tap(find.text('+1 more · Terminal 1 needs you'));
      await t.pumpAndSettle();
      expect(find.text('Terminal 1 needs you'), findsOneWidget);
      expect(find.text('Terminal 2 needs you'), findsOneWidget);
      expect(find.byType(PdMorePill), findsNothing);
    });

    testWidgets('Finished hides after 4 s with a running green line; Needs you stays', (t) async {
      final r = _Rig();
      await r.pump(t, tablet: false);
      await r.block(t, ['t1'], done: ['t2']);
      await t.tap(find.byType(PdMorePill));
      await t.pump();
      PdBanner banner(String title) => t.widget<PdBanner>(find.ancestor(of: find.text(title), matching: find.byType(PdBanner)));
      final p0 = banner('Terminal 2 finished').timerProgress!;
      await t.pump(const Duration(seconds: 2));
      final p1 = banner('Terminal 2 finished').timerProgress!;
      expect(p1, lessThan(p0));
      expect(banner('Terminal 1 needs you').timerProgress, isNull);
      await t.pump(const Duration(milliseconds: 2100));
      await t.pumpAndSettle();
      expect(find.text('Terminal 2 finished'), findsNothing);
      expect(find.text('Terminal 1 needs you'), findsOneWidget);
    });

    testWidgets('no banner for the session on screen (router location)', (t) async {
      final r = _Rig();
      t.view.physicalSize = const Size(344, 744);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final router = GoRouter(
        initialLocation: '/session/c1/t1',
        routes: [
          GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Text('home'))),
          GoRoute(path: '/session/:cid/:sid', builder: (_, s) => Scaffold(body: Text('P4 ${s.pathParameters['sid']}'))),
        ],
      );
      addTearDown(router.dispose);
      await t.pumpWidget(
        ProviderScope(
          overrides: [alertCenterProvider.overrideWithValue(r.center)],
          child: MaterialApp.router(
            theme: buildPdTheme(),
            routerConfig: router,
            builder: (context, child) => AlertsOverlay(router: router, tablet: false, child: child!),
          ),
        ),
      );
      await t.pumpAndSettle();
      r.center.setComputers([const AlertComputer(id: 'c1', name: 'B')]);
      r.l.up();
      r.l.sessions([row('t1', 'working'), row('t2', 'working')]);
      await settle(t);
      r.l.sessions([row('t1', 'blocked'), row('t2', 'working')]);
      await settle(t);
      expect(find.byType(PdBanner), findsNothing, reason: 'P4 shows t1');
      r.l.sessions([row('t1', 'blocked'), row('t2', 'blocked')]);
      await settle(t);
      expect(find.text('Terminal 2 needs you'), findsOneWidget);
      // Tap: the router pushes P4 for t2 (and the banner closes).
      await t.tap(find.text('Terminal 2 needs you'));
      await t.pumpAndSettle();
      expect(find.text('P4 t2'), findsOneWidget);
      expect(find.byType(PdBanner), findsNothing);
    });

    testWidgets('no banner for a pushed P4 (P1 row / banner tap push the route)', (t) async {
      // Device-lane wave 6: a pushed route keeps currentConfiguration.uri on
      // the screen below, so the overlay must read the top route's uri.
      final r = _Rig();
      t.view.physicalSize = const Size(344, 744);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Text('home'))),
          GoRoute(path: '/session/:cid/:sid', builder: (_, s) => Scaffold(body: Text('P4 ${s.pathParameters['sid']}'))),
        ],
      );
      addTearDown(router.dispose);
      await t.pumpWidget(
        ProviderScope(
          overrides: [alertCenterProvider.overrideWithValue(r.center)],
          child: MaterialApp.router(
            theme: buildPdTheme(),
            routerConfig: router,
            builder: (context, child) => AlertsOverlay(router: router, tablet: false, child: child!),
          ),
        ),
      );
      await t.pumpAndSettle();
      router.push('/session/c1/t1');
      await t.pumpAndSettle();
      expect(find.text('P4 t1'), findsOneWidget);
      r.center.setComputers([const AlertComputer(id: 'c1', name: 'B')]);
      r.l.up();
      r.l.sessions([row('t1', 'working')]);
      await settle(t);
      r.l.sessions([row('t1', 'blocked')]);
      await settle(t);
      expect(find.byType(PdBanner), findsNothing, reason: 'the pushed P4 shows t1');
    });
  });

  group('tablet', () {
    testWidgets('NOTIF-2: 4 alerts → 3 toasts, newest on top, top right', (t) async {
      final r = _Rig();
      await r.pump(t, tablet: true);
      await r.block(t, ['t1', 't2', 't3', 't4']);
      expect(find.byType(WsToast), findsNWidgets(3));
      expect(find.text('Terminal 4 needs you'), findsOneWidget);
      expect(find.text('Terminal 1 needs you'), findsNothing);
      final top = t.getTopRight(find.byType(WsToast).first);
      expect(top.dx, 1160 - 12);
      expect(t.getTopLeft(find.byType(WsToast).first).dy, 38);
      // Closing one brings the waiting one in.
      final first = find.ancestor(of: find.text('Terminal 4 needs you'), matching: find.byType(WsToast));
      await t.tap(find.descendant(of: first, matching: find.byType(PdCloseGlyph)));
      await t.pumpAndSettle();
      expect(find.text('Terminal 1 needs you'), findsOneWidget);
      expect(find.byType(WsToast), findsNWidgets(3));
    });

    testWidgets('tap opens the folder with the session tab active; swipe right closes', (t) async {
      final r = _Rig();
      await r.pump(t, tablet: true);
      await r.block(t, ['t1', 't2']);
      await t.fling(find.text('Terminal 2 needs you'), const Offset(300, 0), 1500);
      await t.pumpAndSettle();
      expect(find.text('Terminal 2 needs you'), findsNothing);
      await t.tap(find.text('Terminal 1 needs you'));
      await t.pump();
      expect(r.opened, [('/t/folder/c1/%2FUsers%2Fme%2Fmain?session=t1', true)]);
      expect(find.byType(WsToast), findsNothing);
    });

    testWidgets('W6V-3: a single toast\'s accessibility node covers only the toast card', (t) async {
      final semantics = t.ensureSemantics();
      final r = _Rig();
      await r.pump(t, tablet: true);
      await r.block(t, ['t1']);
      expect(find.byType(WsToast), findsOneWidget);
      expect(_globalRect(t.getSemantics(find.text('Terminal 1 needs you'))), t.getRect(find.byType(WsToast)));
      semantics.dispose();
    });

    testWidgets('Finished toast: green line counts down, closes after 4 s', (t) async {
      final r = _Rig();
      await r.pump(t, tablet: true);
      await r.block(t, [], done: ['t3']);
      expect(find.text('t3 finished'.replaceFirst('t3', 'Terminal 3')), findsOneWidget);
      final w0 = t.widget<WsToast>(find.byType(WsToast)).timerProgress!;
      await t.pump(const Duration(seconds: 1));
      final w1 = t.widget<WsToast>(find.byType(WsToast)).timerProgress!;
      expect(w1, lessThan(w0));
      await t.pump(const Duration(seconds: 3, milliseconds: 100));
      await t.pumpAndSettle();
      expect(find.byType(WsToast), findsNothing);
    });
  });

  testWidgets('mock mode (no live computers): the overlay draws nothing and costs nothing', (t) async {
    t.view.physicalSize = const Size(344, 744);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildPdTheme(),
          home: const Scaffold(body: Text('screen')),
          builder: (context, child) => AlertsOverlay(child: child!),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('screen'), findsOneWidget);
    expect(find.byType(PdBanner), findsNothing);
    expect(find.byType(WsToast), findsNothing);
  });
}
