// Tablet: a tab is held and dragged into the other panel (or onto the right
// half, which splits), and the rail's Browser opens over the folder and goes
// back to it as it was left. Phone: the quick button and its bar, and
// Browser on the bottom bar.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:playdown_mobile/app/icons.dart';
import 'package:playdown_mobile/app/router.dart';
import 'package:playdown_mobile/app/shell/open_pages.dart';
import 'package:playdown_mobile/app/shell/quick_bar.dart';
import 'package:playdown_mobile/features/files/ui/files_providers.dart' show FilesRoutes;
import 'package:playdown_mobile/data/models.dart' show WorkspaceTabKind;
import 'package:playdown_mobile/features/browser/data/browser_controller.dart';
import 'package:playdown_mobile/features/browser/data/browser_platform.dart';
import 'package:playdown_mobile/features/browser/data/page.dart';
import 'package:playdown_mobile/features/browser/data/tunnel.dart';
import 'package:playdown_mobile/features/browser/ui/browser_screen.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/search/search.dart' show SearchMode, SearchRoutes;
import 'package:playdown_mobile/screens/phone_b/live_session.dart';
import 'package:playdown_mobile/screens/tablet_b/workspace.dart' show FolderWorkspace;
import 'package:playdown_mobile/data/providers.dart' show chatStoreProvider;
import 'package:playdown_mobile/data/sync/store.dart' show ChatStore;
import 'package:playdown_mobile/features/computers/ui/computer_view.dart';
import 'package:playdown_mobile/features/computers/ui/providers.dart' show computerViewsProvider;
import 'package:playdown_mobile/features/meters/meters.dart' show LiveMetersPanel;
import 'package:playdown_mobile/features/settings/data/settings_prefs.dart';
import 'package:playdown_mobile/features/settings/theme/appearance.dart' show themeFollowsSettingsProvider;
import 'package:playdown_mobile/features/settings/theme/schedule.dart' show ThemeChoice;
import 'package:playdown_mobile/features/session/data/providers.dart' show sessionLiveProvider;
import 'package:playdown_mobile/ui/chrome/chrome.dart';

import '../../support/riverpod_resume.dart';
import 'w2d_support.dart';

class _Platform implements BrowserPlatform {
  @override
  Future<void> guard(int id, void Function() onGone) async {}
  @override
  void unguard(int id) {}
  @override
  Future<bool> setProxy({required int port, required String user, required String password}) async => true;
  @override
  Future<bool> clearData() async => true;
}

class _Page implements BrowserPage {
  _Page(this.host);
  final PageHost host;
  int loads = 0;
  int backs = 0;
  bool gone = false;
  @override
  Widget view() => const Text('the page');
  @override
  void load(Uri url) => loads++;
  @override
  void reload() => loads++;
  @override
  void back() => backs++;
  @override
  void forward() {}
  @override
  void dispose() => gone = true;
}

ComputerView _computer(String id, String name) => ComputerView(
  id: id,
  name: name,
  computerName: name,
  phase: LinkPhase.online,
  viewOnly: false,
  statusLine: '',
  shortStatus: '',
  detailLine: '',
);

List<List<String>> _panes(WidgetTester t) => [
  for (final strip in t.widgetList<PdTabStrip>(find.byType(PdTabStrip)))
    [
      for (final tab in strip.tabs)
        if (tab.kind != WorkspaceTabKind.add && tab.kind != WorkspaceTabKind.folderLabel) tab.label,
    ],
];

Finder _tab(String label) => find.descendant(of: find.byType(PdTabStrip), matching: find.text(label));
Finder _rail(String label) => find.descendant(of: find.byType(PdRail), matching: find.text(label));

/// Holds [from] until the drag starts; the caller moves and lets go.
Future<TestGesture> _hold(WidgetTester t, Finder from) async {
  final g = await t.startGesture(t.getCenter(from));
  await t.pump(const Duration(milliseconds: 600));
  await g.moveBy(const Offset(4, 4));
  await t.pump();
  return g;
}

Future<void> _dropOn(WidgetTester t, TestGesture g, Offset at) async {
  await g.moveTo(at);
  await t.pump();
  await g.moveBy(const Offset(1, 0));
  await t.pump();
  await g.up();
  await t.pumpAndSettle();
}

void main() {
  final web = Routes.tFolderOf('office', officeRoot);
  late List<_Page> pages;

  List<Override> overrides() {
    pages = [];
    return [
      ...liveOverrides(twoComputers(), prefs: MemoryPrefsStore()),
      browserPlatformProvider.overrideWithValue(_Platform()),
      browserPageFactoryProvider.overrideWithValue((h) {
        pages.add(_Page(h));
        return pages.last;
      }),
      computerViewsProvider.overrideWithValue([_computer('office', 'Office Mac'), _computer('studio', 'Studio')]),
      sessionLiveProvider.overrideWith((ref, _) => true),
      chatStoreProvider.overrideWith((ref) => Future<ChatStore>.error(StateError('no store in this test'))..ignore()),
      tunnelOpenerProvider.overrideWith(
        (ref, _) =>
            (h, p, {plain = false}) async => throw const TunnelException(TunnelFailure.refused),
      ),
    ];
  }

  /// The browser's proxy is a real socket.
  Future<void> proxy(WidgetTester t) async {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pump();
  }

  Future<void> end(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(BrowserController.idleAfter + const Duration(seconds: 1));
  }

  testWidgets('hold and drag: onto the right half splits; into the other panel moves; back closes it', (t) async {
    await pumpTabletApp(t, web, overrides());
    expect(_panes(t), [
      ['Terminal 1', 'Fix login', 'build'],
    ]);
    expect(find.byKey(const ValueKey('tab-drop-0')), findsNothing);

    var g = await _hold(t, _tab('Fix login'));
    final zone = find.byKey(const ValueKey('tab-drop-0'));
    expect(zone, findsOneWidget);
    await _dropOn(t, g, t.getCenter(zone));
    expect(_panes(t), [
      ['Terminal 1', 'build'],
      ['Fix login'],
    ]);
    expect(zone, findsNothing);

    // Onto the other strip, before its first tab.
    g = await _hold(t, _tab('build'));
    await _dropOn(t, g, t.getCenter(_tab('Fix login')));
    expect(_panes(t), [
      ['Terminal 1'],
      ['build', 'Fix login'],
    ]);

    // Another folder and back: the panels are as they were left.
    await t.tap(find.descendant(of: find.byType(PdFolderBar), matching: find.text('api')));
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: find.byType(PdFolderBar), matching: find.text('web')));
    await t.pumpAndSettle();
    expect(_panes(t), [
      ['Terminal 1'],
      ['build', 'Fix login'],
    ]);

    // Onto the left panel's content; the empty part of its strip.
    g = await _hold(t, _tab('build'));
    await _dropOn(t, g, t.getCenter(find.byKey(const ValueKey('tab-drop-0'))));
    g = await _hold(t, _tab('Fix login'));
    final strip = t.getRect(find.byType(PdTabStrip).first);
    await _dropOn(t, g, Offset(strip.right - 12, strip.center.dy));
    expect(_panes(t), [
      ['Terminal 1', 'build', 'Fix login'],
    ]);
    // Inside one strip it still reorders.
    g = await _hold(t, _tab('Fix login'));
    await _dropOn(t, g, t.getCenter(_tab('Terminal 1')));
    expect(_panes(t).single, ['Fix login', 'Terminal 1', 'build']);
    await end(t);
  });

  testWidgets('a drag let go elsewhere changes nothing', (t) async {
    await pumpTabletApp(t, web, overrides());
    final g = await _hold(t, _tab('build'));
    await _dropOn(t, g, const Offset(20, 400));
    expect(_panes(t).single, ['Terminal 1', 'Fix login', 'build']);
    expect(find.byKey(const ValueKey('tab-drop-0')), findsNothing);
    await end(t);
  });

  testWidgets('rail Browser: opens over the folder, back as it was, the page is not loaded again', (t) async {
    await pumpTabletApp(t, web, overrides());
    final g = await _hold(t, _tab('build'));
    await _dropOn(t, g, t.getCenter(find.byKey(const ValueKey('tab-drop-0'))));
    await t.tap(_rail('Browser'));
    await t.pumpAndSettle();
    await proxy(t);
    expect(t.widget<BrowserScreen>(find.byType(BrowserScreen)).computerId, 'office');
    expect(find.byType(PdRail), findsOneWidget);
    containerOf(t).read(browserProvider.notifier).go('localhost:3000');
    await t.pump();
    expect(find.text('the page'), findsOneWidget);

    await t.tap(_rail('Browser'));
    await t.pumpAndSettle();
    expect(find.byType(BrowserScreen), findsNothing);
    expect(_panes(t), [
      ['Terminal 1', 'Fix login'],
      ['build'],
    ]);

    // Long after, from a folder of another computer: the same pages.
    await t.pump(BrowserController.idleAfter * 3);
    await t.tap(find.descendant(of: find.byType(PdFolderBar), matching: find.text('tool')));
    await t.pumpAndSettle();
    await t.tap(_rail('Browser'));
    await t.pumpAndSettle();
    await proxy(t);
    expect(t.widget<BrowserScreen>(find.byType(BrowserScreen)).computerId, 'office');
    expect(find.text('the page'), findsOneWidget);
    expect((pages.length, pages.single.loads, pages.single.gone), (1, 1, false));
    await end(t);
  });

  testWidgets('in the browser, Meters and Split go back to the folder with it', (t) async {
    await pumpTabletApp(t, web, overrides());
    await t.tap(_rail('Browser'));
    await t.pumpAndSettle();
    await proxy(t);
    await t.tap(_rail('Meters'));
    await t.pumpAndSettle();
    expect(find.byType(BrowserScreen), findsNothing);
    expect(find.byType(FolderWorkspace), findsOneWidget);
    expect(find.byType(LiveMetersPanel), findsOneWidget);
    await t.tap(_rail('Browser'));
    await t.pumpAndSettle();
    await proxy(t);
    await t.tap(_rail('Split'));
    await t.pumpAndSettle();
    expect(find.byType(PdTabStrip), findsNWidgets(2));
    await end(t);
  });

  Future<void> pumpPhone(WidgetTester t, String at, [List<Override> more = const []]) async {
    await pumpTabletApp(t, web, [...overrides(), ...more], size: const Size(360, 760));
    GoRouter.of(t.element(find.byType(Navigator).first)).go(at);
    await t.pumpAndSettle();
  }

  final button = find.byKey(const ValueKey('quick-button'));
  Finder item(String label) => find.descendant(of: find.byType(QuickBar), matching: find.text(label));
  int pagesOpen(WidgetTester t) =>
      GoRouter.of(t.element(find.byType(Navigator).first)).routerDelegate.currentConfiguration.matches.length;

  testWidgets('phone: the quick button goes to the browser and back to the same session', (t) async {
    await pumpPhone(t, Routes.sessions);
    expect(button, findsNothing);
    GoRouter.of(t.element(find.byType(Navigator).first)).push(Routes.sessionOf('office', 'c1')).ignore();
    await t.pumpAndSettle();
    final session = t.state(find.byType(LiveSessionScreen));

    // Tap: the toolbar.
    await t.tap(button);
    await t.pumpAndSettle();
    expect(button, findsNothing);
    expect(item('Outline'), findsNothing);
    await t.tap(item('Browser'));
    await t.pumpAndSettle();
    await proxy(t);
    expect(t.widget<BrowserScreen>(find.byType(BrowserScreen)).computerId, 'office');
    expect(pagesOpen(t), 3);

    // Hold: straight back, the same screen as before; again: the browser.
    await t.longPress(button);
    await t.pumpAndSettle();
    expect(find.byType(BrowserScreen), findsNothing);
    expect(t.state(find.byType(LiveSessionScreen)), same(session));
    expect(pagesOpen(t), 2);
    await t.longPress(button);
    await t.pumpAndSettle();
    await proxy(t);
    expect(find.byType(BrowserScreen), findsOneWidget);

    // Two pages over the session: both go, no pile of pages.
    await t.tap(button);
    await t.pumpAndSettle();
    await t.tap(item('File'));
    await t.pumpAndSettle();
    expect(pagesOpen(t), 4);
    await t.tap(button);
    await t.pumpAndSettle();
    await t.tap(item('Session'));
    await t.pumpAndSettle();
    expect(t.state(find.byType(LiveSessionScreen)), same(session));
    expect(pagesOpen(t), 2);
    await end(t);
  });

  Future<void> pick(WidgetTester t, String label) async {
    // The lists have the toolbar itself.
    if (button.evaluate().isNotEmpty) await t.tap(button);
    await t.pumpAndSettle();
    await t.ensureVisible(item(label));
    await t.pumpAndSettle();
    await t.tap(item(label));
    await t.pumpAndSettle();
  }

  String at(WidgetTester t) {
    final c = GoRouter.of(t.element(find.byType(Navigator).first)).routerDelegate.currentConfiguration;
    return '${uriOfMatch(c.last, c.uri)}';
  }

  testWidgets('phone: on a list the bar asks which computer or folder; Session is the list', (t) async {
    await pumpPhone(t, Routes.settings);
    await pick(t, 'Browser');
    expect(find.text('Browser on which computer?'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('quick-computer-office')));
    await t.pumpAndSettle();
    await proxy(t);
    expect(t.widget<BrowserScreen>(find.byType(BrowserScreen)).computerId, 'office');

    // The browser says the computer, not the folder.
    await pick(t, 'File');
    expect(find.text('Files of which folder?'), findsOneWidget);
    await t.tap(find.byKey(ValueKey('quick-folder-office-$officeRoot')));
    await t.pumpAndSettle();
    expect(at(t), FilesRoutes.browse('office', officeRoot));
    // Search now knows the folder.
    await pick(t, 'Search');
    expect(at(t), startsWith('/files/office/search'));

    // No session was open: its list. From there nothing is known any more.
    await pick(t, 'Session');
    expect(at(t), Routes.sessions);
    await pick(t, 'Meter');
    expect(find.text('Meters of which computer?'), findsOneWidget);
    // Closed: nothing happens.
    await t.tapAt(const Offset(180, 20));
    await t.pumpAndSettle();
    expect(at(t), Routes.sessions);
    await end(t);
  });

  testWidgets('phone: from a session the bar comes back to it, also over the settings', (t) async {
    allowRiverpodResume();
    await pumpPhone(t, Routes.sessions);
    final router = GoRouter.of(t.element(find.byType(Navigator).first));
    router.push(Routes.sessionOf('office', 'c1')).ignore();
    await t.pumpAndSettle();
    await pick(t, 'Settings');
    await pick(t, 'File');
    expect(at(t), FilesRoutes.browse('office', officeRoot));
    await pick(t, 'Session');
    expect(at(t), Routes.sessionOf('office', 'c1'));

    // Left by hand: the list, not that session.
    router.pop();
    await t.pumpAndSettle();
    await pick(t, 'Computer');
    expect(at(t), Routes.computers);
    await pick(t, 'Session');
    expect(at(t), Routes.sessions);
    await end(t);
  });

  testWidgets('phone: pages open on another computer: the bar asks once', (t) async {
    await pumpPhone(t, Routes.browser('studio'));
    await proxy(t);
    containerOf(t).read(browserProvider.notifier).go('localhost:3000');
    await t.pump();
    GoRouter.of(t.element(find.byType(Navigator).first)).go(Routes.sessionOf('office', 'c1'));
    await t.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      await pick(t, 'Browser');
      if (i == 0) {
        expect(find.textContaining('1 tab open'), findsOneWidget);
        await t.tap(find.byKey(const ValueKey('quick-computer-studio')));
        await t.pumpAndSettle();
      }
      await proxy(t);
      expect(t.widget<BrowserScreen>(find.byType(BrowserScreen)).computerId, 'studio');
      await pick(t, 'Session');
      expect(at(t), Routes.sessionOf('office', 'c1'));
    }
    await end(t);
  });

  testWidgets('phone: the quick button is dragged to either side, stays there, and hides for the keyboard', (t) async {
    await pumpPhone(t, Routes.sessionOf('office', 'c1'));
    expect(t.getRect(button).right, 360);
    await t.drag(button, const Offset(-250, 150));
    await t.pumpAndSettle();
    expect(t.getRect(button).left, 0);
    final y = t.getRect(button).top;
    await t.drag(button, const Offset(0, 900));
    await t.pumpAndSettle();
    expect(t.getRect(button).top, greaterThan(y));
    expect(t.getRect(button).bottom, lessThanOrEqualTo(760 - 132));
    final kept = t.getRect(button);
    GoRouter.of(t.element(find.byType(Navigator).first)).go(Routes.sessions);
    await t.pumpAndSettle();
    expect(button, findsNothing);
    GoRouter.of(t.element(find.byType(Navigator).first)).go(Routes.sessionOf('office', 'c1'));
    await t.pumpAndSettle();
    expect(t.getRect(button), kept);
    t.view.viewInsets = const FakeViewPadding(bottom: 300);
    await t.pumpAndSettle();
    expect(button, findsNothing);
    await end(t);
  });

  testWidgets('phone: the quick button is held and carried; let go, it sticks to the nearest side', (t) async {
    await pumpPhone(t, Routes.sessionOf('office', 'c1'));
    Future<void> carry(Offset to, {required double x}) async {
      final g = await t.startGesture(t.getCenter(button));
      await t.pump(const Duration(milliseconds: 600));
      await g.moveTo(Offset(to.dx, to.dy - 40));
      await g.moveTo(to);
      await t.pumpAndSettle();
      expect((t.getCenter(button) - to).distance, lessThan(1), reason: 'under the finger');
      await g.up();
      await t.pumpAndSettle();
      expect(t.getRect(button).left, x);
      expect(t.getCenter(button).dy, closeTo(to.dy, 1));
      expect(find.byType(BrowserScreen), findsNothing, reason: 'moved, not switched');
    }

    await carry(const Offset(170, 300), x: 0);
    await carry(const Offset(190, 500), x: 360 - 44);
    await carry(const Offset(330, 200), x: 360 - 44);
    await carry(const Offset(40, 400), x: 0);
    await end(t);
  });

  testWidgets('phone: the quick button and its bar have the colours of the theme, and no shadow', (t) async {
    await pumpPhone(t, Routes.sessionOf('office', 'c1'), [themeFollowsSettingsProvider.overrideWithValue(true)]);
    List<BoxDecoration> of(Finder f) => [
      for (final b in t.widgetList<DecoratedBox>(find.descendant(of: f, matching: find.byType(DecoratedBox))))
        b.decoration as BoxDecoration,
    ];
    for (final (theme, look) in [
      (ThemeChoice.dimmed, QuickLook.dimmed),
      (ThemeChoice.light, QuickLook.light),
      (ThemeChoice.dark, QuickLook.dark),
    ]) {
      await containerOf(t).read(prefsStoreProvider).set(SettingsPrefs.theme, theme);
      await t.pumpAndSettle();
      expect(of(button).single.gradient!.colors, look.fill);
      await t.tap(button);
      await t.pumpAndSettle();
      // Not the badge.
      final bar = of(find.byType(QuickBar)).where((d) => d.gradient != null).toList();
      expect([for (final d in bar) d.gradient!.colors], [look.line, look.fill, look.picked]);
      expect([...bar.map((d) => d.boxShadow)], everyElement(isNull));
      await t.tapAt(const Offset(180, 200));
      await t.pumpAndSettle();
    }
    await end(t);
  });

  testWidgets('phone: the arrow in the browser is the page before, not the session', (t) async {
    await pumpPhone(t, Routes.sessionOf('office', 'c1'));
    await t.longPress(button);
    await t.pumpAndSettle();
    await proxy(t);
    containerOf(t).read(browserProvider.notifier).go('localhost:3000');
    await t.pump();
    await t.tap(find.byTooltip('Page back'));
    await t.pump();
    expect((pages.single.backs, find.byType(BrowserScreen).evaluate().length), (0, 1));
    pages.single.host.onHistory(back: true, forward: false);
    await t.pump();
    await t.tap(find.byTooltip('Page back'));
    await t.pump();
    expect((pages.single.backs, find.byType(BrowserScreen).evaluate().length), (1, 1));
    await end(t);
  });

  testWidgets('phone: the lists of sessions and computers have the toolbar, other pages the button', (t) async {
    await pumpPhone(t, Routes.sessions);
    for (final (at, on, fab) in [
      (Routes.sessions, QuickItem.session, 'New session'),
      (Routes.computers, QuickItem.computers, 'Add computer'),
    ]) {
      GoRouter.of(t.element(find.byType(Navigator).first)).go(at);
      t.view.padding = const FakeViewPadding(bottom: 48);
      await t.pumpAndSettle();
      expect(button, findsNothing);
      expect(find.byIcon(PdIcons.gear), findsOneWidget, reason: 'only on the toolbar');
      final bar = t.widget<QuickBar>(find.byType(QuickBar));
      expect(bar.selected, on);
      expect(bar.items.map((i) => i.name), ['search', 'session', 'browser', 'files', 'computers', 'meters', 'settings']);
      final r = t.getRect(find.byType(QuickBar));
      expect(r.bottom, 760 - 48 - 14);
      expect(t.getRect(find.widgetWithText(PdFab, fab)).bottom, lessThanOrEqualTo(r.top - 8));
    }
    await pick(t, 'Settings');
    expect(at(t), Routes.settings);
    expect(find.byType(QuickBar), findsNothing);
    expect(button, findsOneWidget);

    // The row scrolls sideways; as in the design an item is at least 72 wide
    // and the last one on screen is cut in half, on every width of phone.
    for (final width in [320.0, 360.0, 393.0, 412.0, 432.0]) {
      GoRouter.of(t.element(find.byType(Navigator).first)).go(Routes.computers);
      t.view.physicalSize = Size(width, 760);
      await t.pumpAndSettle();
      GoRouter.of(t.element(find.byType(Navigator).first)).go(Routes.sessions);
      await t.pumpAndSettle();
      final bar = t.getRect(find.byType(QuickBar));
      expect((bar.left, bar.right, bar.height), (12, width - 12, 74));
      Rect cell(String label) =>
          t.getRect(find.ancestor(of: item(label), matching: find.byType(GestureDetector)).first);
      final w = cell('Search').width;
      expect(w, inInclusiveRange(72, 90), reason: '$width');
      expect(((bar.right - 2 - cell('Search').left) / w) % 1, closeTo(.5, .01), reason: '$width');
      await t.drag(item('Session'), const Offset(-600, 0));
      await t.pumpAndSettle();
      expect(cell('Settings').right, closeTo(bar.right - 9, .01));
    }
    // The page's own item is on screen from the start.
    GoRouter.of(t.element(find.byType(Navigator).first)).go(Routes.computers);
    await t.pumpAndSettle();
    expect(t.getRect(item('Computer')).right, lessThan(t.getRect(find.byType(QuickBar)).right - 8));
    await end(t);
  });

  testWidgets('phone: no page scrolls behind the system buttons', (t) async {
    await pumpPhone(t, Routes.sessions);
    t.view.padding = const FakeViewPadding(top: 24, bottom: 48);
    for (final at in [
      Routes.sessions,
      Routes.computers,
      Routes.computer('office'),
      Routes.computer('office', meters: true),
      Routes.settings,
      Routes.resume,
      Routes.sessionOf('office', 'c1'),
      Routes.sessionMetersOf('office', 'c1'),
      FilesRoutes.browse('office', officeRoot),
      SearchRoutes.page('office', officeRoot, mode: SearchMode.all),
      '/pair',
    ]) {
      GoRouter.of(t.element(find.byType(Navigator).first)).go(at);
      await t.pumpAndSettle();
      for (final e in find.byType(Scrollable).evaluate()) {
        expect(t.getRect(find.byElementPredicate((x) => x == e)).bottom, lessThanOrEqualTo(760 - 48), reason: at);
      }
    }
    await end(t);
  });
}
