// T1 Home and T2 New session in live mode (SESS-2 / SESS-5 tablet), and the
// one TabletShell's defaults. Owner: W2-D.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/router.dart';
import 'package:playdown_mobile/app/shell/tablet_shell.dart';
import 'package:playdown_mobile/data/mock/fixtures.dart';
import 'package:playdown_mobile/data/mock/providers.dart' show tabletLayoutProvider;
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/sessions/data/sessions.dart';
import 'package:playdown_mobile/features/sessions/ui/tablet/new_session_dialog.dart';
import 'package:playdown_mobile/features/sessions/ui/tablet/tablet_sessions.dart';
import 'package:playdown_mobile/screens/tablet_a/t1.dart';
import 'package:playdown_mobile/screens/tablet_b/t3.dart';
import 'package:playdown_mobile/ui/chrome/chrome.dart';

import '../../support/golden.dart';
import '../tablet_b/w2d_support.dart';

/// Titles of the session cards under the section header [section].
List<String> _cards(WidgetTester t) => [for (final c in t.widgetList<PdSessionCard>(find.byType(PdSessionCard))) c.title];

HistoryPage _page(String cwd) => HistoryPage(
  cwd: cwd,
  entries: [
    HistoryEntry(id: 'h1', title: 'Login flow', modified: DateTime.now().subtract(const Duration(hours: 1)), count: 12),
    HistoryEntry(id: 'h2', title: 'Fix login', modified: DateTime.now().subtract(const Duration(days: 1)), rowId: 'c1'),
    HistoryEntry(id: 'h3', title: 'Old one', modified: DateTime.now().subtract(const Duration(days: 30))),
  ],
);

/// SessionActions.expectNew ends with `await sub.cancel()`, which resolves on
/// the real event loop (root-zone future), not the fake clock: yield to it.
Future<void> _settleActions(WidgetTester t) async {
  await t.runAsync(() => Future<void>.delayed(Duration.zero));
  await t.pumpAndSettle();
}

Future<void> _openT2(WidgetTester t) async {
  await t.tap(find.text('New session'));
  await t.pumpAndSettle();
  expect(find.byType(NewSessionDialog), findsOneWidget);
}

void main() {
  group('T1 live', () {
    testWidgets('sections across computers; Idle collapsed; where line; badge', (t) async {
      await pumpTabletApp(t, Routes.tHome, liveOverrides(twoComputers()));
      expect(find.text('NEEDS YOU'), findsNothing); // section headers keep their case
      expect(_cards(t), ['Fix login', 'deploy', 'Terminal 1', 'API docs']);
      final deploy = t.widget<PdSessionCard>(find.widgetWithText(PdSessionCard, 'deploy'));
      expect(deploy.where, 'Studio · tool');
      expect(t.widget<PdRailItem>(find.widgetWithText(PdRailItem, 'Sessions')).badge, 2);
      await t.tap(find.text('Show'));
      await t.pumpAndSettle();
      expect(_cards(t), contains('build'));
    });

    testWidgets('needs-you cards have no buttons; a tap opens the folder with that tab active', (t) async {
      await pumpTabletApp(t, Routes.tHome, liveOverrides(twoComputers()));
      expect(find.text('Allow'), findsNothing);
      await t.tap(find.text('deploy'));
      await t.pumpAndSettle();
      expect(locationOf(t), Routes.tFolderOf('studio', studioRoot, session: 's1'));
      expect(find.byType(T3Screen), findsOneWidget);
    });

    testWidgets('status changes move cards between sections', (t) async {
      await pumpTabletApp(t, Routes.tHome, liveOverrides(twoComputers()));
      final s = twoComputers();
      await setSnapshot(
        t,
        SessionsSnapshot(computers: [
          s.computers.first,
          ComputerSessions(
            id: 'studio',
            name: 'Studio',
            state: s.computers.last.state,
            playdown: true,
            sessions: [session('s1', 'deploy', computer: 'studio', computerName: 'Studio', status: 'working', ws: 'w-a', root: studioRoot)],
            folders: s.computers.last.folders,
          ),
        ]),
      );
      expect(_cards(t), ['Fix login', 'Terminal 1', 'API docs', 'deploy']);
      expect(t.widget<PdRailItem>(find.widgetWithText(PdRailItem, 'Sessions')).badge, 1);
    });

    testWidgets('search filters by name, folder and computer', (t) async {
      await pumpTabletApp(t, Routes.tHome, liveOverrides(twoComputers()));
      await t.tap(find.text('Search sessions'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'studio');
      await t.pumpAndSettle();
      expect(_cards(t), ['deploy']);
      await t.enterText(find.byType(TextField), 'api');
      await t.pumpAndSettle();
      expect(_cards(t), ['API docs']);
    });

    testWidgets('Playdown closed on a computer is said, not shown as stale rows', (t) async {
      await pumpTabletApp(t, Routes.tHome, liveOverrides(twoComputers(officePlaydown: false)));
      expect(find.text('Playdown is closed on Office Mac.'), findsOneWidget);
      expect(_cards(t), ['deploy']);
    });

    test('searchSessions matches any case', () {
      final list = [session('a', 'Alpha'), session('b', 'beta', computerName: 'Studio')];
      expect([for (final s in searchSessions(list, 'ALP')) s.id], ['a']);
      expect([for (final s in searchSessions(list, 'stu')) s.id], ['b']);
      expect(searchSessions(list, '  ').length, 2);
    });
  });

  group('T2 live', () {
    testWidgets('computers with link kind / offline; folders of the picked computer', (t) async {
      await pumpTabletApp(t, Routes.tHome, liveOverrides(twoComputers(studioOnline: false), history: (q) async => _page(q.root!)));
      await _openT2(t);
      final rows = t.widgetList<PdRow>(find.descendant(of: find.byType(NewSessionDialog), matching: find.byType(PdRow))).toList();
      final office = rows.firstWhere((r) => r.title == 'Office Mac');
      final studio = rows.firstWhere((r) => r.title == 'Studio');
      expect(office.subtitles, ['Wi-Fi']);
      expect(studio.subtitles, ['offline']);
      expect(studio.opacity, .5);
      expect(studio.onTap, isNull);
      expect(find.text('~/work/web'), findsOneWidget);
      expect(find.text('~/work/api'), findsOneWidget);
    });

    testWidgets('Resume in <folder>: two rows, All shows the rest, "open" on an open row', (t) async {
      await pumpTabletApp(t, Routes.tHome, liveOverrides(twoComputers(), history: (q) async => _page(q.root!)));
      await _openT2(t);
      expect(find.text('RESUME IN WEB'), findsOneWidget);
      expect(find.text('Login flow'), findsOneWidget);
      expect(find.text('Old one'), findsNothing);
      expect(find.textContaining('12 messages'), findsOneWidget);
      await t.tap(find.text('All'));
      await t.pumpAndSettle();
      expect(find.text('Old one'), findsOneWidget);
      // Terminal hides the resume list.
      await t.tap(find.text('Terminal'));
      await t.pumpAndSettle();
      expect(find.text('Login flow'), findsNothing);
      expect(find.text('Start terminal'), findsOneWidget);
    });

    testWidgets('Start agent sends ui_open {ws} and opens the folder on the new session', (t) async {
      final link = FakeSessionLink();
      await pumpTabletApp(t, Routes.tHome, liveOverrides(twoComputers(), links: {'office': link}, history: (q) async => _page(q.root!)));
      await _openT2(t);
      await t.tap(find.descendant(of: find.byType(NewSessionDialog), matching: find.text('api')));
      await t.pumpAndSettle();
      await t.tap(find.text('Start agent'));
      await t.pump();
      expect(link.last('ui_open'), {'op': 'ui_open', 'ws': 'win-2'});
      final s = twoComputers();
      final office = s.computers.first;
      containerOf(t).read(sessionsSnapshotProvider.notifier).set(SessionsSnapshot(computers: [
        ComputerSessions(
          id: 'office',
          name: 'Office Mac',
          state: office.state,
          playdown: true,
          sessions: [...office.sessions, session('c9', 'New chat', chat: true, ws: 'win-2', root: apiRoot)],
          folders: office.folders,
        ),
        s.computers.last,
      ]));
      await _settleActions(t);
      expect(find.byType(NewSessionDialog), findsNothing);
      expect(locationOf(t), Routes.tFolderOf('office', apiRoot, session: 'c9'));
    });

    testWidgets('Terminal sends open {ws, agent:false}; nothing new in 8 s keeps the dialog and says so', (t) async {
      final link = FakeSessionLink();
      await pumpTabletApp(t, Routes.tHome, liveOverrides(twoComputers(), links: {'office': link}, history: (q) async => _page(q.root!)));
      await _openT2(t);
      await t.tap(find.text('Terminal'));
      await t.pumpAndSettle();
      await t.tap(find.text('Start terminal'));
      await t.pump();
      expect(find.text('Starting…'), findsOneWidget);
      expect(link.last('open'), {'op': 'open', 'ws': 'win-1', 'agent': false});
      await t.pump(const Duration(seconds: 9));
      await _settleActions(t);
      expect(find.byType(NewSessionDialog), findsOneWidget);
      expect(find.text('No new session showed up on Office Mac.').hitTestable(), findsOneWidget);
      expect(locationOf(t), Routes.tHome);
      // It can be tried again; the old message goes away meanwhile.
      await t.tap(find.text('Start terminal'));
      await t.pump();
      expect(link.sent.where((m) => m['op'] == 'open').length, 2);
      expect(find.text('No new session showed up on Office Mac.'), findsNothing);
      await t.pump(const Duration(seconds: 9));
      await _settleActions(t);
    });

    testWidgets('a failed start is said: the computer\'s error, a lost connection', (t) async {
      final link = FakeSessionLink();
      await pumpTabletApp(t, Routes.tHome, liveOverrides(twoComputers(), links: {'office': link}, history: (q) async => _page(q.root!)));
      await _openT2(t);
      await t.tap(find.text('Start agent'));
      await t.pump();
      link.deliver({'ev': 'error', 'msg': 'unknown op'});
      await t.pump(const Duration(seconds: 9));
      await _settleActions(t);
      expect(find.text('No new session showed up on Office Mac. It said: unknown op').hitTestable(), findsOneWidget);

      link.online = false;
      await t.tap(find.text('Start agent'));
      await _settleActions(t);
      expect(find.text(SessionActionError.offline.text).hitTestable(), findsOneWidget);
      expect(find.byType(NewSessionDialog), findsOneWidget);
    });

    testWidgets('resuming an open row opens it; another row sends ui_open {resume}', (t) async {
      final link = FakeSessionLink();
      await pumpTabletApp(t, Routes.tHome, liveOverrides(twoComputers(), links: {'office': link}, history: (q) async => _page(q.root!)));
      await _openT2(t);
      await t.tap(find.text('Fix login').last);
      await t.pumpAndSettle();
      expect(link.last('ui_open'), isNull);
      expect(locationOf(t), Routes.tFolderOf('office', officeRoot, session: 'c1'));

      // On Space now: its folder bar has the "+".
      await t.tap(find.descendant(of: find.byType(PdFolderBar), matching: find.byIcon(Icons.add)));
      await t.pumpAndSettle();
      await t.tap(find.text('Login flow'));
      await t.pump();
      expect(link.last('ui_open'), {'op': 'ui_open', 'ws': 'win-1', 'resume': 'h1'});
      await t.pump(const Duration(seconds: 9));
      await _settleActions(t);
      expect(find.text('No new session showed up on Office Mac.').hitTestable(), findsOneWidget);
      expect(locationOf(t), Routes.tFolderOf('office', officeRoot, session: 'c1'));
    });

    testWidgets('history timeout says so', (t) async {
      await pumpTabletApp(t, Routes.tHome, liveOverrides(twoComputers(), history: (q) => Future.error(HistoryError.timeout)));
      await _openT2(t);
      expect(find.text(HistoryError.timeout.text), findsOneWidget);
    });

    testWidgets('view-only computer: no Start, no Another folder…, the D-5 note', (t) async {
      await pumpTabletApp(t, Routes.tHome, liveOverrides(twoComputers(officeViewOnly: true), history: (q) async => _page(q.root!)));
      await _openT2(t);
      expect(find.text('Start agent'), findsNothing);
      expect(find.text('Another folder…'), findsNothing);
      expect(find.text('View only · Change it on the computer: Settings ▸ Devices'), findsOneWidget);
      final row = t.widget<PdRow>(find.widgetWithText(PdRow, 'Login flow'));
      expect(row.onTap, isNull);
    });

    testWidgets('"+" in a folder\'s tab list opens T2 on that folder', (t) async {
      await pumpTabletApp(
        t,
        Routes.tFolderOf('studio', studioRoot),
        liveOverrides(twoComputers(), history: (q) async => _page(q.root!)),
      );
      await t.tap(find.descendant(of: find.byType(PdTabStrip), matching: find.byIcon(Icons.add)));
      await t.pumpAndSettle();
      await t.tap(find.text('New session').last);
      await t.pumpAndSettle();
      final selected = t.widgetList<PdRow>(find.descendant(of: find.byType(NewSessionDialog), matching: find.byType(PdRow))).where((r) => r.selected);
      expect([for (final r in selected) r.title], ['Studio', 'tool']);
    });
  });

  group('TabletShell', () {
    Future<ProviderContainer> pumpShell(WidgetTester t, Widget shell, {List<dynamic> overrides = const []}) async {
      t.view.physicalSize = tabletSize;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(pdTestApp(shell, overrides: [...overrides.cast()]));
      await t.pumpAndSettle();
      return ProviderScope.containerOf(t.element(find.byType(TabletShell)));
    }

    testWidgets('mock mode: the design\'s folder tabs and badge 2', (t) async {
      await pumpShell(t, const TabletShell(space: true, child: SizedBox.expand()));
      final bar = t.widget<PdFolderBar>(find.byType(PdFolderBar));
      expect([for (final f in bar.tabs) (f.folder, f.computer, f.count)], [
        for (final f in Mock.folderTabs) (f.folder, f.computer, f.count),
      ]);
      expect(t.widget<PdRailItem>(find.widgetWithText(PdRailItem, 'Sessions')).badge, 2);
    });

    testWidgets('homeBadge null hides the badge; an explicit value wins', (t) async {
      await pumpShell(t, const TabletShell(homeBadge: null, child: SizedBox.expand()));
      expect(t.widget<PdRailItem>(find.widgetWithText(PdRailItem, 'Sessions')).badge, isNull);
      await pumpShell(t, const TabletShell(homeBadge: 7, child: SizedBox.expand()));
      expect(t.widget<PdRailItem>(find.widgetWithText(PdRailItem, 'Sessions')).badge, 7);
    });

    testWidgets('Hide bar / Split default to the layout state; callbacks override', (t) async {
      final c = await pumpShell(t, const TabletShell(space: true, child: SizedBox.expand()));
      await t.tap(find.widgetWithText(PdRailItem, 'Hide bar'));
      await t.pumpAndSettle();
      expect(c.read(tabletLayoutProvider).hideFolderBar, isTrue);
      expect(find.byType(PdFolderBar), findsNothing);
      expect(find.widgetWithText(PdRailItem, 'Show bar'), findsOneWidget);

      var split = 0, hide = 0;
      final panels = <RailItem>[];
      await pumpShell(
        t,
        TabletShell(
          space: true,
          barHidden: false,
          onSplit: () => split++,
          onHideBar: () => hide++,
          onPanel: panels.add,
          child: const SizedBox.expand(),
        ),
      );
      await t.tap(find.widgetWithText(PdRailItem, 'Split'));
      await t.tap(find.widgetWithText(PdRailItem, 'Hide bar'));
      await t.tap(find.widgetWithText(PdRailItem, 'Outline'));
      await t.pumpAndSettle();
      expect((split, hide), (1, 1));
      expect(panels, [RailItem.outline]);
    });

    testWidgets('live: active folder marked; prefs untouched by the shell', (t) async {
      final prefs = MemoryPrefsStore();
      await pumpShell(
        t,
        const TabletShell(space: true, activeFolder: FolderKey('office', apiRoot), child: SizedBox.expand()),
        overrides: liveOverrides(twoComputers(), prefs: prefs),
      );
      final bar = t.widget<PdFolderBar>(find.byType(PdFolderBar));
      expect([for (final f in bar.tabs) f.active], [false, true, false]);
      expect(prefs.names, isEmpty);
    });
  });

  group('helpers', () {
    test('folder / session locations: mock ids use the old form, live the new one', () {
      final mock = mockLiveSession(Mock.wave2Build);
      expect(mock.location, '/t/folder/web-app?session=wave-2-build');
      final live = session('c1', 'x');
      expect(live.location, Routes.tFolderOf('office', officeRoot, session: 'c1'));
      expect(session('z', 'y', root: null).location, Routes.tComputers);
      expect(folder(apiRoot).location(), Routes.tFolderOf('office', apiRoot));
      expect(folder(apiRoot).location(session: 'c2'), Routes.tFolderOf('office', apiRoot, session: 'c2'));
    });

    test('folder tab: count only when someone waits', () {
      expect(folder(apiRoot).tab().count, isNull);
      expect(folder(apiRoot, blocked: 3).tab(active: true).count, 3);
      expect(folder(apiRoot, blocked: 3).tab(active: true).active, isTrue);
    });

    test('mock folder of a design tab', () {
      expect([for (final t in Mock.folderTabs) mockFolderIdOfTab(t)], ['web-app', 'playdown', 'playdown-remote']);
    });

    test('agent icon for chats and agent terminals', () {
      expect(session('a', 'a', chat: true).agentIcon, isTrue);
      expect(session('b', 'b', agent: true).agentIcon, isTrue);
      expect(session('c', 'c').agentIcon, isFalse);
    });

    test('computer subtitle', () {
      final s = twoComputers(studioOnline: false);
      expect(computerSubtitle(s.computers.first), 'Wi-Fi');
      expect(computerSubtitle(s.computers.last), 'offline');
    });
  });
}
