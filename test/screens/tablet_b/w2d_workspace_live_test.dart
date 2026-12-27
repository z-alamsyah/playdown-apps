// T3 workspace frame in live mode (SESS-8): the folder's sessions as tabs,
// `?session=` active, sessions coming and going, Keep running / Stop session,
// view-only, reorder kept, the live folder bar, empty and Playdown-closed
// states. Owner: W2-D.

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/router.dart';
import 'package:playdown_mobile/app/shell/tablet_shell.dart';
import 'package:playdown_mobile/data/link/link.dart' show LinkState;
import 'package:playdown_mobile/data/models.dart' show Dot, WorkspaceTabKind;
import 'package:playdown_mobile/features/files/ui/files_panel_live.dart' show LiveFilesPanel;
import 'package:playdown_mobile/features/meters/meters.dart' show LiveMetersPanel;
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/sessions/data/sessions.dart';
import 'package:playdown_mobile/features/sessions/ui/tablet/workspace_parts.dart';
import 'package:playdown_mobile/features/terminal/terminal.dart' show TabletTerminalPane;
import 'package:playdown_mobile/screens/tablet_b/widgets/side_panels.dart';
import 'package:playdown_mobile/ui/chat/chat.dart' show LiveChatBody;
import 'package:playdown_mobile/ui/chrome/chrome.dart';

import 'w2d_support.dart';

Finder _strip() => find.byType(PdTabStrip);
Finder _inStrip(String text) => find.descendant(of: _strip(), matching: find.text(text));

/// Tab labels of the first tab strip, in order.
List<String> _tabLabels(WidgetTester t) {
  final strip = t.widget<PdTabStrip>(_strip().first);
  return [
    for (final tab in strip.tabs)
      if (tab.kind != WorkspaceTabKind.add && tab.kind != WorkspaceTabKind.folderLabel) tab.label,
  ];
}

/// Label of the active tab of the first strip.
String? _activeLabel(WidgetTester t) {
  for (final tab in t.widget<PdTabStrip>(_strip().first).tabs) {
    if (tab.active) return tab.label;
  }
  return null;
}

String get _web => Routes.tFolderOf('office', officeRoot);

void main() {
  testWidgets('the folder\'s sessions are the tabs; other folders\' are not', (t) async {
    await pumpTabletApp(t, _web, liveOverrides(twoComputers()));
    expect(_tabLabels(t), ['Terminal 1', 'Fix login', 'build']);
    expect(_inStrip('API docs'), findsNothing);
    expect(_inStrip('deploy'), findsNothing);
    // Status dots and kinds: the chat is an agent tab with "UI".
    final tabs = t.widget<PdTabStrip>(_strip()).tabs;
    final chat = tabs.firstWhere((x) => x.label == 'Fix login');
    expect(chat.kind, WorkspaceTabKind.agent);
    expect(chat.badge, 'UI');
    expect(chat.dot, Dot.ask);
    expect(tabs.firstWhere((x) => x.label == 'Terminal 1').kind, WorkspaceTabKind.terminal);
    expect(tabs.firstWhere((x) => x.label == 'Terminal 1').dot, Dot.run);
    // No mock files and no mock panel content in a live folder.
    expect(find.byType(FilesPanel), findsNothing);
  });

  testWidgets('?session= opens with that tab active (a chat shows the live chat)', (t) async {
    await pumpTabletApp(t, Routes.tFolderOf('office', officeRoot, session: 'c1'), liveOverrides(twoComputers()));
    expect(_activeLabel(t), 'Fix login');
    expect(find.byType(LiveChatBody), findsOneWidget);
  });

  testWidgets('a terminal tab shows the live terminal pane', (t) async {
    await pumpTabletApp(t, Routes.tFolderOf('office', officeRoot, session: 't1'), liveOverrides(twoComputers()));
    expect(_activeLabel(t), 'Terminal 1');
    expect(find.byType(TabletTerminalPane), findsOneWidget);
  });

  testWidgets('a new session joins at the end; a closed one leaves; renames show', (t) async {
    await pumpTabletApp(t, _web, liveOverrides(twoComputers()));
    final s = twoComputers();
    final office = s.computers.first;
    await setSnapshot(
      t,
      SessionsSnapshot(computers: [
        ComputerSessions(
          id: office.id,
          name: office.name,
          state: LinkState.up,
          playdown: true,
          sessions: [
            session('t1', 'Renamed', status: 'working'),
            session('c1', 'Fix login', status: 'blocked', chat: true),
            session('t3', 'Terminal 3'),
          ],
          folders: office.folders,
        ),
        s.computers.last,
      ]),
    );
    expect(_tabLabels(t), ['Renamed', 'Fix login', 'Terminal 3']);
  });

  testWidgets('✕ → Keep running hides the tab (kept on this device), Home still lists it', (t) async {
    final prefs = MemoryPrefsStore();
    await pumpTabletApp(t, _web, liveOverrides(twoComputers(), prefs: prefs));
    await t.tap(find.descendant(of: find.ancestor(of: _inStrip('build'), matching: find.byType(PdWorkspaceTabView)), matching: find.byType(PdCloseGlyph)));
    await t.pumpAndSettle();
    expect(find.text('Close "build"?'), findsOneWidget);
    expect(find.text('Stop session'), findsOneWidget);
    await t.tap(find.text('Keep running'));
    await t.pumpAndSettle();
    expect(_tabLabels(t), ['Terminal 1', 'Fix login']);
    expect(SessionsLocal(prefs).isHidden(const SessionKey('office', 'build')), isFalse);
    expect(SessionsLocal(prefs).isHidden(const SessionKey('office', 't2')), isTrue);

    // Still on Home (Idle section).
    await t.tap(find.widgetWithText(PdRailItem, 'Sessions'));
    await t.pumpAndSettle();
    await t.tap(find.text('Show'));
    await t.pumpAndSettle();
    expect(find.text('build'), findsOneWidget);

    // Opening it from Home shows the tab again, active.
    await t.tap(find.text('build'));
    await t.pumpAndSettle();
    expect(locationOf(t), Routes.tFolderOf('office', officeRoot, session: 't2'));
    expect(_tabLabels(t), contains('build'));
    expect(_activeLabel(t), 'build');
    expect(SessionsLocal(prefs).isHidden(const SessionKey('office', 't2')), isFalse);
  });

  testWidgets('✕ → Stop session sends close and the tab goes', (t) async {
    final link = FakeSessionLink();
    await pumpTabletApp(t, _web, liveOverrides(twoComputers(), links: {'office': link}));
    await t.tap(find.descendant(of: find.ancestor(of: _inStrip('Terminal 1'), matching: find.byType(PdWorkspaceTabView)), matching: find.byType(PdCloseGlyph)));
    await t.pumpAndSettle();
    await t.tap(find.text('Stop session'));
    await t.pumpAndSettle();
    expect(link.last('close'), {'op': 'close', 'id': 't1'});
    expect(_tabLabels(t), ['Fix login', 'build']);
  });

  testWidgets('view-only: closing only offers Keep running; "+" has no New session', (t) async {
    await pumpTabletApp(t, _web, liveOverrides(twoComputers(officeViewOnly: true)));
    await t.tap(find.descendant(of: find.ancestor(of: _inStrip('Terminal 1'), matching: find.byType(PdWorkspaceTabView)), matching: find.byType(PdCloseGlyph)));
    await t.pumpAndSettle();
    expect(find.text('Keep running'), findsOneWidget);
    expect(find.text('Stop session'), findsNothing);
    await t.tapAt(const Offset(5, 5)); // barrier
    await t.pumpAndSettle();
    expect(_tabLabels(t), ['Terminal 1', 'Fix login', 'build']);
  });

  testWidgets('reordering is kept for the folder and comes back on the next visit', (t) async {
    final prefs = MemoryPrefsStore();
    await pumpTabletApp(t, _web, liveOverrides(twoComputers(), prefs: prefs));
    // Move "build" (index 2) before "Terminal 1" (slot 0).
    t.widget<PdTabStrip>(_strip()).onReorder!(2, 0);
    await t.pumpAndSettle();
    expect(_tabLabels(t), ['build', 'Terminal 1', 'Fix login']);
    expect(SessionsLocal(prefs).tabOrder(const FolderKey('office', officeRoot)), ['s:t2', 's:t1', 's:c1']);

    // Another folder and back: a new workspace reads the kept order.
    await t.tap(find.descendant(of: find.byType(PdFolderBar), matching: find.text('api')));
    await t.pumpAndSettle();
    expect(_tabLabels(t), ['API docs']);
    await t.tap(find.descendant(of: find.byType(PdFolderBar), matching: find.text('web')));
    await t.pumpAndSettle();
    expect(_tabLabels(t), ['build', 'Terminal 1', 'Fix login']);
  });

  testWidgets('folder bar: every open folder of the connected computers, counts, active tab', (t) async {
    await pumpTabletApp(t, _web, liveOverrides(twoComputers()));
    final bar = t.widget<PdFolderBar>(find.byType(PdFolderBar));
    expect([for (final f in bar.tabs) (f.folder, f.computer, f.count, f.active)], [
      ('web', 'Office Mac', 1, true),
      ('api', 'Office Mac', null, false),
      ('tool', 'Studio', 1, false),
    ]);
    await t.tap(find.descendant(of: find.byType(PdFolderBar), matching: find.text('tool')));
    await t.pumpAndSettle();
    expect(locationOf(t), Routes.tFolderOf('studio', studioRoot));
    expect(_tabLabels(t), ['deploy']);
  });

  testWidgets('an offline computer keeps its last folders on the bar (wave 4)', (t) async {
    // Also when it was already offline when the app opened: the folders
    // come from the phone's copy (cached), after the connected ones.
    await pumpTabletApp(t, _web, liveOverrides(twoComputers(studioOnline: false)));
    final bar = t.widget<PdFolderBar>(find.byType(PdFolderBar));
    expect([for (final f in bar.tabs) f.folder], ['web', 'api', folderNameOf(studioRoot)]);
  });

  testWidgets('rail Home badge = needs-you count across computers', (t) async {
    await pumpTabletApp(t, _web, liveOverrides(twoComputers()));
    expect(t.widget<PdRailItem>(find.widgetWithText(PdRailItem, 'Sessions')).badge, 2);
  });

  testWidgets('Playdown closed (S-C4): no stale tabs, the closed state shows', (t) async {
    await pumpTabletApp(t, _web, liveOverrides(twoComputers(officePlaydown: false)));
    expect(_tabLabels(t), isEmpty);
    expect(find.text('Playdown is closed on Office Mac.'), findsOneWidget);
  });

  testWidgets('empty folder: "No sessions in this project" + New session opens T2 on this folder', (t) async {
    final s = twoComputers();
    final office = s.computers.first;
    final snap = SessionsSnapshot(computers: [
      ComputerSessions(
        id: 'office',
        name: 'Office Mac',
        state: LinkState.up,
        kind: 'lan',
        playdown: true,
        sessions: const [],
        folders: office.folders,
      ),
    ]);
    await pumpTabletApp(
      t,
      _web,
      liveOverrides(snap, history: (q) async => const HistoryPage(cwd: officeRoot, entries: [])),
    );
    expect(find.text('No sessions in this project'), findsOneWidget);
    await t.tap(find.text('New session'));
    await t.pumpAndSettle();
    expect(find.text('What do you need?'.toUpperCase()), findsOneWidget);
    expect(find.text('~/work/web'), findsOneWidget);
  });

  testWidgets('rail Split / Hide bar and panels still toggle in live mode', (t) async {
    await pumpTabletApp(t, _web, liveOverrides(twoComputers()));
    expect(find.byType(PdFolderBar), findsOneWidget);
    await t.tap(find.widgetWithText(PdRailItem, 'Hide bar'));
    await t.pumpAndSettle();
    expect(find.byType(PdFolderBar), findsNothing);
    // T3d: the folder name leads the tab list.
    expect(t.widget<PdTabStrip>(_strip()).tabs.first.label, 'web');
    await t.tap(find.widgetWithText(PdRailItem, 'Show bar'));
    await t.pumpAndSettle();
    // A live folder opens with no side panel; Files is the live panel (wave 4).
    expect(find.byType(TabletPanelSoon), findsNothing);
    await t.tap(find.widgetWithText(PdRailItem, 'Files'));
    await t.pumpAndSettle();
    expect(find.byType(LiveFilesPanel), findsOneWidget);
    expect(find.text('WEB'), findsOneWidget);
    await t.tap(find.widgetWithText(PdRailItem, 'Files'));
    await t.pumpAndSettle();
    expect(find.byType(LiveFilesPanel), findsNothing);
    await t.tap(find.widgetWithText(PdRailItem, 'Meters'));
    await t.pumpAndSettle();
    // Meters is the live panel (wave 5).
    expect(find.byType(LiveMetersPanel), findsOneWidget);
    await t.tap(find.widgetWithText(PdRailItem, 'Split'));
    await t.pumpAndSettle();
    expect(_strip(), findsNWidgets(2));
    expect(t.widget<TabletShell>(find.byType(TabletShell)).splitOn, isTrue);
  });
}
