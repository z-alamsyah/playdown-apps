// Desk: tabs from any folder, kept across restarts; the Space / Desk pair.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/di/di.dart';
import 'package:playdown_mobile/app/icons.dart';
import 'package:playdown_mobile/app/router.dart';
import 'package:playdown_mobile/data/link/link.dart' show LinkState;
import 'package:playdown_mobile/features/browser/ui/browser_screen.dart';
import 'package:playdown_mobile/features/files/ui/files_panel_live.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/search/search.dart';
import 'package:playdown_mobile/features/sessions/data/sessions.dart';
import 'package:playdown_mobile/features/sessions/ui/tablet/desk.dart';
import 'package:playdown_mobile/features/terminal/terminal.dart' show TabletTerminalPane;
import 'package:playdown_mobile/screens/tablet_b/desk_screen.dart';
import 'package:playdown_mobile/screens/tablet_b/t3.dart';
import 'package:playdown_mobile/ui/chat/chat.dart' show LiveChatBody;
import 'package:playdown_mobile/ui/chrome/chrome.dart';

import 'w2d_support.dart';

const _web = FolderKey('office', officeRoot);
const _tool = FolderKey('studio', studioRoot);

DeskTab _s(String id, {FolderKey folder = _web, bool chat = false, String? sid}) =>
    DeskTab.session(folder, id, name: id, chat: chat, sid: sid);

Finder _rail(String label) => find.descendant(of: find.byType(PdRail), matching: find.text(label));
Finder _folder(String name) => find.descendant(of: find.byType(PdFolderBar), matching: find.text(name));
Finder _pick(String computer, String id) => find.byKey(ValueKey('desk-pick-$computer-$id'));

List<String> _strip(WidgetTester t, [int pane = 0]) => [
  for (final v in t.widget<PdTabStrip>(find.byType(PdTabStrip).at(pane)).tabs)
    if (v.kind.name != 'add') v.label,
];

PrefsStore _onDesk(List<DeskTab> tabs, {List<DeskTab> right = const []}) => MemoryPrefsStore()
  ..set(PrefKeys.text('tablet.mode'), 'desk')
  ..set(PrefKeys.json('tablet.desk'), {
    'left': [for (final t in tabs) t.toJson()],
    'right': [for (final t in right) t.toJson()],
    'split': right.isNotEmpty,
  });

void main() {
  group('state', () {
    late PrefsStore prefs;
    Deps open() {
      final c = appDeps(liveOverrides(twoComputers(), prefs: prefs));
      addTearDown(c.close);
      c.listen((DeskCubit c) => c.state, (_, _) {});
      return c;
    }

    List<String> ids(Deps c, [int k = 0]) => [for (final t in c.read<DeskCubit>().state.panes[k]) t.id];
    setUp(() => prefs = MemoryPrefsStore());

    test('starts empty on Space; what is put there is back after a restart', () {
      var c = open();
      expect(c.read<WorkModeCubit>().state, WorkMode.space);
      expect(c.read<DeskCubit>().state.tabs, isEmpty);
      final d = c.read<DeskCubit>();
      d.put(_s('t1'));
      d.put(_s('s1', folder: _tool));
      d.put(const DeskTab.file(_web, '$officeRoot/a.ts'));
      d.select(0, _s('s1', folder: _tool).key);
      c.read<WorkModeCubit>().choose(WorkMode.desk);
      c = open();
      expect(c.read<WorkModeCubit>().state, WorkMode.desk);
      expect(ids(c), ['t1', 's1', '$officeRoot/a.ts']);
      expect(c.read<DeskCubit>().state.active!.id, 's1');
      expect(c.read<DeskCubit>().state.active!.folder, _tool);
    });

    test('put next to the one in front, once; a removed one leaves its left neighbour in front', () {
      final c = open(), d = c.read<DeskCubit>();
      for (final id in ['a', 'b', 'c']) {
        d.put(_s(id));
      }
      d.select(0, _s('a').key);
      d.put(_s('d'));
      expect(ids(c), ['a', 'd', 'b', 'c']);
      d.put(_s('c'));
      expect(ids(c), ['a', 'd', 'b', 'c']);
      expect(c.read<DeskCubit>().state.active!.id, 'c');
      d.remove(_s('c').key);
      expect(c.read<DeskCubit>().state.active!.id, 'b');
      d.toggle(_s('b'));
      expect(ids(c), ['a', 'd']);
    });

    test('order, split, the other panel; an empty panel closes', () {
      final c = open(), d = c.read<DeskCubit>();
      for (final id in ['a', 'b', 'c']) {
        d.put(_s(id, chat: true));
      }
      d.move(_s('a').key, 0, 3);
      expect(ids(c), ['b', 'c', 'a']);
      d.move(_s('a').key, 0, 0);
      expect(ids(c), ['a', 'b', 'c']);
      d.move(_s('b').key, 1);
      expect([ids(c), ids(c, 1), c.read<DeskCubit>().state.split], [['a', 'c'], ['b'], true]);
      expect(c.read<DeskCubit>().state.active!.id, 'b');
      d.put(_s('d'));
      expect(ids(c, 1), ['b', 'd'], reason: 'the panel used last');
      d.toggleSplit();
      expect([ids(c), c.read<DeskCubit>().state.split], [['a', 'c', 'b', 'd'], false]);
      expect(c.read<DeskCubit>().state.active!.id, 'd');
      d.toggleSplit();
      expect(c.read<DeskCubit>().state.split, isTrue);
      for (final t in List.of(c.read<DeskCubit>().state.panes[0])) {
        d.remove(t.key);
      }
      expect(c.read<DeskCubit>().state.split, isFalse);
      expect(ids(c), isNotEmpty);
    });

    test('Playdown started again: a terminal goes on in the one of the same name, whenever that comes', () async {
      SessionsSnapshot office(List<LiveSession> sessions) => SessionsSnapshot(
        computers: [ComputerSessions(id: 'office', name: 'Office Mac', state: LinkState.up, playdown: true, sessions: sessions)],
      );
      final c = open(), d = c.read<DeskCubit>();
      final index = c.read<SessionsSnapshotCubit>();
      d.put(DeskTab.of(session('t2', 'build')));
      d.put(DeskTab.of(session('t1', 'Terminal 1')));
      // One was closed and another opened: that is not it.
      index.set(office([session('t1', 'Terminal 1'), session('n0', 'build')]));
      await pumpEventQueue();
      expect(ids(c), ['t2', 't1']);
      index.set(office([session('t2', 'build'), session('t1', 'Terminal 1')]));
      index.set(office([]));
      await pumpEventQueue();
      expect(ids(c), ['t2', 't1']);
      index.set(office([session('n1', 'Terminal 1', root: apiRoot), session('n2', 'Terminal 1', agent: true)]));
      await pumpEventQueue();
      expect(ids(c), ['t2', 't1'], reason: 'another folder, another kind');
      index.set(office([session('n1', 'zsh'), session('n3', 'Terminal 1')]));
      await pumpEventQueue();
      expect(ids(c), ['t2', 'n3']);
      index.set(office([session('n3', 'Terminal 1'), session('n4', 'build'), session('n5', 'build')]));
      await pumpEventQueue();
      expect(ids(c), ['n4', 'n3']);
    });

    test('names follow; renamed and deleted files follow; a removed computer takes its tabs along', () async {
      final c = open(), d = c.read<DeskCubit>();
      d.put(_s('t1'));
      d.put(_s('s1', folder: _tool));
      d.put(const DeskTab.file(_web, '$officeRoot/src/a.ts'));
      d.put(const DeskTab.file(_web, '$officeRoot/b.ts'));
      d.pathChanged(_web, '$officeRoot/src', '$officeRoot/lib');
      d.pathChanged(_web, '$officeRoot/b.ts', null);
      expect(ids(c), ['t1', 's1', '$officeRoot/lib/a.ts']);
      final index = c.read<SessionsSnapshotCubit>();
      index.set(twoComputers(studioOnline: false));
      await pumpEventQueue();
      expect(ids(c), contains('s1'), reason: 'offline tabs stay');
      expect(c.read<DeskCubit>().state.panes[0].first.name, 'Terminal 1');
      index.set(SessionsSnapshot(computers: [twoComputers().computers.first]));
      await pumpEventQueue();
      expect(ids(c), isNot(contains('s1')));
    });
  });

  testWidgets('Desk: empty; a folder shows its sessions, a tap puts one on or takes it off', (t) async {
    await pumpTabletApp(t, Routes.tHome, liveOverrides(twoComputers()));
    await t.tap(_rail('Desk'));
    await t.pumpAndSettle();
    expect(locationOf(t), Routes.tDesk);
    expect(find.text(DeskTexts.empty), findsOneWidget);
    expect(_rail('Files'), findsOneWidget);

    await t.tap(_folder('web'));
    await t.pumpAndSettle();
    await t.tap(_pick('office', 't1'));
    await t.pumpAndSettle();
    await t.tap(_folder('tool'));
    await t.pumpAndSettle();
    expect(_pick('office', 't1'), findsNothing);
    await t.tap(_pick('studio', 's1'));
    await t.pumpAndSettle();
    expect(_strip(t), ['Terminal 1', 'deploy']);
    expect(find.text('1 of 3 on desk'), findsOneWidget);
    expect(find.text('tool · Studio'), findsOneWidget);
    await t.tap(_pick('studio', 's1'));
    await t.pumpAndSettle();
    expect(_strip(t), ['Terminal 1']);

    // Touching the content closes the row.
    await t.tap(find.byType(TabletTerminalPane), warnIfMissed: false);
    await t.pumpAndSettle();
    expect(_pick('studio', 's1'), findsNothing);

    // ✕ asks nothing and the session runs on.
    await t.tap(find.byType(PdCloseGlyph).first);
    await t.pumpAndSettle();
    expect(find.text(DeskTexts.empty), findsOneWidget);
    expect(containerOf(t).read<LiveSessionCubit>(const SessionKey('office', 't1')).state, isNotNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a tapped session opens in the chosen one of the two', (t) async {
    await pumpTabletApp(t, Routes.tHome, liveOverrides(twoComputers()));
    await t.tap(_rail('Desk'));
    await t.pumpAndSettle();
    await t.tap(_rail('Sessions'));
    await t.pumpAndSettle();
    expect(_rail('Files'), findsNothing);
    await t.tap(find.text('Fix login'));
    await t.pumpAndSettle();
    expect(find.byType(DeskScreen), findsOneWidget);
    expect(locationOf(t), Routes.tDesk);
    expect(_strip(t), ['Fix login']);
    expect(find.byType(LiveChatBody), findsOneWidget);

    await t.tap(_rail('Space'));
    await t.pumpAndSettle();
    expect(find.byType(T3Screen), findsOneWidget);
    await t.tap(_rail('Sessions'));
    await t.pumpAndSettle();
    await t.tap(find.text('Fix login'));
    await t.pumpAndSettle();
    expect(find.byType(T3Screen), findsOneWidget);
    // The Desk is as it was.
    await t.tap(_rail('Desk'));
    await t.pumpAndSettle();
    expect(_strip(t), ['Fix login']);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Files and Search follow the tab in front; pinned they stay', (t) async {
    await pumpTabletApp(
      t,
      Routes.tDesk,
      liveOverrides(twoComputers(), prefs: _onDesk([_s('t1'), _s('s1', folder: _tool)])),
    );
    String root() => t.widget<LiveFilesPanel>(find.byType(LiveFilesPanel)).root;
    await t.tap(_rail('Files'));
    await t.pumpAndSettle();
    expect(root(), officeRoot);
    await t.tap(find.text('deploy'));
    await t.pumpAndSettle();
    expect(root(), studioRoot);
    await t.tap(find.byIcon(PdIcons.pin));
    await t.pumpAndSettle();
    await t.tap(find.text('Terminal 1'));
    await t.pumpAndSettle();
    expect(root(), studioRoot);
    await t.tap(find.byIcon(PdIcons.pinned));
    await t.pumpAndSettle();
    expect(root(), officeRoot);
    await t.tap(find.descendant(of: find.byType(PdRail), matching: find.text('Search')));
    await t.pumpAndSettle();
    expect(t.widget<LiveSearchPanel>(find.byType(LiveSearchPanel)).root, officeRoot);
    // Another folder from the chip.
    await t.tap(find.byKey(const ValueKey('desk-scope')));
    await t.pumpAndSettle();
    await t.tap(find.text('tool · Studio').last);
    await t.pumpAndSettle();
    expect(t.widget<LiveSearchPanel>(find.byType(LiveSearchPanel)).root, studioRoot);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Search: this folder, those on the desk, or all; found per folder', (t) async {
    final source = MemorySearchSource({
      '$officeRoot/a.ts': 'one\nneedle',
      '$studioRoot/b.rs': 'needle b',
      '$apiRoot/c.go': 'needle c',
    });
    await pumpTabletApp(t, Routes.tDesk, [
      ...liveOverrides(twoComputers(), prefs: _onDesk([_s('t1'), _s('s1', folder: _tool)])),
      put<SearchSource>(source),
    ]);
    Future<void> searched() async {
      await t.pump();
      await t.pump(const Duration(milliseconds: 250));
      await t.pumpAndSettle();
    }

    await t.tap(_rail('Search'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(EditableText).last, 'needle');
    await searched();
    expect(find.byType(SearchHitRow), findsOneWidget);
    Finder head(FolderKey f) => find.byKey(ValueKey('folder:${f.computer}:${f.root}'));
    await t.tap(find.text('On desk'));
    await searched();
    expect(find.byType(SearchHitRow), findsNWidgets(2), reason: 'the text stays');
    expect(head(_web), findsOneWidget);
    expect(head(_tool), findsOneWidget);
    source.calls.clear();
    await t.tap(find.text('All'));
    await searched();
    expect(find.byType(SearchHitRow), findsNWidgets(3));
    expect(source.calls, ['search:needle'], reason: 'only the folder that is new');
    // By name, and it opens where it is.
    await t.tap(find.text(SearchTexts.findFile));
    await t.pumpAndSettle();
    await t.enterText(find.byType(EditableText).last, 'c.go');
    await searched();
    await t.tap(find.byType(QuickOpenRow));
    await t.pumpAndSettle();
    final tab = containerOf(t).read<DeskCubit>().state.active!;
    expect((tab.folder, tab.id), (const FolderKey('office', apiRoot), '$apiRoot/c.go'));
    await t.enterText(find.byType(EditableText).first, 'nowhere');
    await searched();
    expect(find.text(SearchTexts.noFilesMatch), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('split: the toolbar is about the panel used last', (t) async {
    await pumpTabletApp(
      t,
      Routes.tDesk,
      liveOverrides(twoComputers(), prefs: _onDesk([_s('t1')], right: [_s('s1', folder: _tool)])),
    );
    await t.tap(_rail('Files'));
    await t.pumpAndSettle();
    String root() => t.widget<LiveFilesPanel>(find.byType(LiveFilesPanel)).root;
    expect(root(), officeRoot);
    await t.tapAt(t.getCenter(find.byType(TabletTerminalPane).last));
    await t.pumpAndSettle();
    expect(root(), studioRoot);
    await t.tap(_rail('Split'));
    await t.pumpAndSettle();
    expect(find.byType(PdTabStrip), findsOneWidget);
    expect(_strip(t), ['Terminal 1', 'deploy']);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('offline: the tab stays; online without the session it says so and can go', (t) async {
    await pumpTabletApp(
      t,
      Routes.tDesk,
      liveOverrides(twoComputers(studioOnline: false), prefs: _onDesk([_s('old', folder: _tool)])),
    );
    expect(_strip(t), ['old']);
    expect(find.text(DeskTexts.gone('Studio')), findsNothing);
    await setSnapshot(t, twoComputers());
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(find.text(DeskTexts.gone('Studio')), findsOneWidget);
    expect(find.text(DeskTexts.openAgain), findsNothing, reason: 'a terminal cannot be');
    expect(find.text(DeskTexts.newTerminal), findsOneWidget);
    await t.tap(find.text(DeskTexts.takeOff));
    await t.pumpAndSettle();
    expect(find.text(DeskTexts.empty), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Meters: every computer is a card; a tap shows its meters, the tab in front takes over again', (t) async {
    await pumpTabletApp(
      t,
      Routes.tDesk,
      liveOverrides(twoComputers(studioOnline: false), prefs: _onDesk([_s('t1'), _s('old', folder: _tool)])),
    );
    await t.tap(_rail('Meters'));
    await t.pumpAndSettle();
    Finder card(String id) => find.byKey(ValueKey('desk-load-$id'));
    Finder meters(String id) => find.byKey(ValueKey('desk-meters-$id'));
    expect(card('office'), findsOneWidget);
    expect(find.descendant(of: card('studio'), matching: find.text(DeskTexts.offline)), findsOneWidget);
    expect(t.getSize(card('studio')).height, greaterThan(48));
    final first = meters('office').evaluate().isNotEmpty ? 'office' : 'studio';
    final other = first == 'office' ? 'studio' : 'office';
    await t.tap(card(other));
    await t.pumpAndSettle();
    expect((meters(other).evaluate().length, meters(first).evaluate().length), (1, 0));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a terminal that is gone: a new one takes its tab', (t) async {
    final link = FakeSessionLink();
    await pumpTabletApp(
      t,
      Routes.tDesk,
      liveOverrides(twoComputers(), prefs: _onDesk([_s('old')]), links: {'office': link}),
    );
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    await t.tap(find.text(DeskTexts.newTerminal));
    await t.pump();
    expect(link.last('open'), {'op': 'open', 'ws': 'win-1', 'agent': false});
    final now = twoComputers(), office = now.computers.first;
    containerOf(t).read<SessionsSnapshotCubit>().set(SessionsSnapshot(computers: [
      ComputerSessions(
        id: 'office',
        name: office.name,
        state: LinkState.up,
        playdown: true,
        sessions: [...office.sessions, session('fresh', 'Terminal 9')],
        folders: office.folders,
      ),
      now.computers.last,
    ]));
    await t.pumpAndSettle();
    expect(containerOf(t).read<DeskCubit>().state.active!.id, 'fresh');
    expect(find.byType(TabletTerminalPane), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a chat under a new id (Playdown started again) is found by itself', (t) async {
    await pumpTabletApp(
      t,
      Routes.tDesk,
      liveOverrides(
        twoComputers(),
        prefs: _onDesk([_s('was', chat: true, sid: 'claude-1')]),
        history: (q) async => HistoryPage(
          cwd: officeRoot,
          entries: [HistoryEntry(id: 'claude-1', modified: DateTime(2026), rowId: 'c1')],
        ),
      ),
    );
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(find.byType(LiveChatBody), findsOneWidget);
    expect(containerOf(t).read<DeskCubit>().state.active!.id, 'c1');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a folder opened from elsewhere shows its sessions on the Desk; ?file= opens that file', (t) async {
    await pumpTabletApp(t, Routes.tHome, liveOverrides(twoComputers(), prefs: _onDesk([])));
    final router = routerOf(t);
    router.go(Routes.tFolderOf('office', officeRoot));
    await t.pumpAndSettle();
    expect(_pick('office', 't1'), findsOneWidget);
    router.go(Routes.tFolderOf('office', officeRoot, file: 'src/a.ts'));
    await t.pumpAndSettle();
    expect(_strip(t), ['a.ts']);
    expect(locationOf(t), Routes.tDesk);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the browser over the Desk: its computer is the tab in front; back finds the Desk as it was', (t) async {
    await pumpTabletApp(
      t,
      Routes.tDesk,
      liveOverrides(twoComputers(), prefs: _onDesk([_s('t1'), _s('s1', folder: _tool)])),
    );
    await t.tap(find.text('deploy'));
    await t.pumpAndSettle();
    await t.tap(_rail('Browser'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byType(BrowserScreen), findsOneWidget);
    expect(t.widget<BrowserScreen>(find.byType(BrowserScreen)).computerId, 'studio');
    expect(find.byType(PdFolderBar), findsNothing);
    await t.tap(_rail('Desk'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byType(BrowserScreen), findsNothing);
    expect(_strip(t), ['Terminal 1', 'deploy']);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('without computers (the design) there is only Space', (t) async {
    await pumpTabletApp(t, Routes.tHome, const []);
    expect(_rail('Space'), findsOneWidget);
    expect(_rail('Desk'), findsNothing);
  });
}
