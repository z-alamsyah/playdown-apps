// The live session screen (P4 for a paired computer; SESS-7) against fakes:
// two computers' links (W1-D port), the saved computers, the session
// actions (computer side) and a chat engine on a fake link.
// Owner: W2-C (session screen).

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/di/di.dart';
import 'package:playdown_mobile/app/icons.dart';
import 'package:playdown_mobile/data/cubits.dart';
import 'package:playdown_mobile/data/models.dart' show SessionStatus;
import 'package:playdown_mobile/data/sync/store.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/session/data/cubits.dart';
import 'package:playdown_mobile/features/session/data/session_actions.dart';
import 'package:playdown_mobile/features/session/data/session_shell.dart';
import 'package:playdown_mobile/features/session/ui/sessions_sheet.dart';
import 'package:playdown_mobile/features/sessions/data/local_store.dart' show SessionPrefs;
import 'package:playdown_mobile/features/terminal/terminal.dart' show PhoneTerminalView;
import 'package:playdown_mobile/screens/phone_b/live_session.dart';
import 'package:playdown_mobile/screens/phone_b/p4.dart';
import 'package:playdown_mobile/screens/phone_b/session_view.dart';
import 'package:playdown_mobile/ui/chat/chat.dart';
import 'package:playdown_mobile/ui/chrome/chrome.dart' show PdAppBar, PdSessionCard;

import '../../data/support.dart' show FakeClock, FakeDesktop, FakeLink;
import 'support.dart';

Future<ChatStore> _noStore() => Future<ChatStore>.error(StateError('no store in this test'))..ignore();

void main() {
  late MemStore store;
  late FakeLinks links;
  late FakeActions actions;
  late FakeLink chatLink;
  late MemoryPrefsStore prefs;
  var closed = <String>{};

  final mbRows = [
    row('c1', label: 'Claude', title: 'Wave 2 build', status: 'working', chat: true),
    row('t1', label: 'Terminal 1', ws: 'win-1'),
  ];
  final mbWs = [workspace('main', '/Users/me/proj'), workspace('win-1', '/Users/me/web-app')];

  setUp(() {
    store = MemStore([savedComputer('mb', 'Office Mac'), savedComputer('mini', 'Studio')]);
    links = FakeLinks()
      ..set('mb', up(sessions: mbRows, workspaces: mbWs))
      ..set('mini', up(sessions: [row('c1', label: 'Claude', title: 'Release notes', status: 'blocked', chat: true)]));
    actions = FakeActions();
    chatLink = FakeLink();
    prefs = MemoryPrefsStore();
    closed = {};
  });

  Future<Harness> open(WidgetTester t, String location) async {
    t.view.physicalSize = const Size(360, 760);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final hub = ChatSyncHub(store: _noStore(), linkOf: (_) => chatLink, clock: FakeClock());
    addTearDown(hub.dispose);
    final h = Harness((cid, sid) => P4Screen(sessionId: sid, computerId: cid), initial: location);
    final overrides = <Setup>[
      ...liveSessionOverrides(store, links, playdownClosed: closed),
      put<ShellActions>(actions),
      put<ChatSyncHub>(hub),
      put<PrefsStore>(prefs),
    ];
    await t.pumpWidget(h.app(overrides));
    await t.pumpAndSettle();
    return h;
  }

  Future<void> menu(WidgetTester t) async {
    await t.tap(find.byIcon(PdIcons.more));
    await t.pumpAndSettle();
  }

  Future<void> pick(WidgetTester t, String item) async {
    await t.tap(find.text(item));
    await t.pumpAndSettle();
  }

  testWidgets('a paired computer’s terminal: live header + the live terminal', (t) async {
    await open(t, '/session/mb/t1');
    expect(find.byType(LiveSessionScreen), findsOneWidget);
    expect(find.byType(SessionView), findsNothing);
    expect(find.text('Terminal 1'), findsOneWidget);
    expect(find.text('UI'), findsNothing);
    expect(find.text('Office Mac · web-app'), findsOneWidget);
    expect(find.byType(PhoneTerminalView), findsOneWidget);
    expect(find.byType(LiveChatBody), findsNothing);
  });

  testWidgets('a chat: the live chat under the header, with the UI badge', (t) async {
    await open(t, '/session/mb/c1');
    expect(find.byType(LiveChatBody), findsOneWidget);
    expect(find.text('Wave 2 build'), findsOneWidget);
    expect(find.text('UI'), findsOneWidget);
    expect(find.text('Office Mac · proj'), findsOneWidget);
    expect(chatLink.last('ui_attach')!['id'], 'c1');
  });

  /// A session's card in the sheet.
  Finder card(String key) => find.byKey(ValueKey('open-session-$key'));

  testWidgets('title → a sheet with every open session, where it is and what it does; a tap switches', (t) async {
    final h = await open(t, '/session/mb/t1');
    await t.tap(find.text('Terminal 1'));
    await t.pumpAndSettle();
    expect(find.byType(OpenSessionsSheet), findsOneWidget);
    expect(find.text('Open sessions · 3'), findsOneWidget);
    PdSessionCard of(String key) => t.widget<PdSessionCard>(card(key));
    expect(of('mb/c1').where, 'Office Mac · proj');
    expect(of('mb/c1').status, SessionStatus.working);
    expect(of('mb/t1').current, isTrue);
    expect(of('mini/c1').where, 'Studio');
    // Needs you first, then working, then idle.
    double y(String key) => t.getTopLeft(card(key)).dy;
    expect(y('mini/c1'), lessThan(y('mb/c1')));
    expect(y('mb/c1'), lessThan(y('mb/t1')));
    // At the bottom of the screen.
    expect(t.getRect(find.byType(OpenSessionsSheet)).bottom, 760);
    await t.tap(card('mini/c1'));
    await t.pumpAndSettle();
    expect(h.location, '/session/mini/c1');
    expect(find.byType(OpenSessionsSheet), findsNothing);
    expect(find.text('Release notes'), findsOneWidget);
  });

  testWidgets('a tap beside the sheet, or on the session on screen, closes it without switching', (t) async {
    final h = await open(t, '/session/mb/t1');
    for (final at in [find.byType(PdAppBar), card('mb/t1')]) {
      await t.tap(find.text('Terminal 1'));
      await t.pumpAndSettle();
      await t.tap(at, warnIfMissed: false);
      await t.pumpAndSettle();
      expect(find.byType(OpenSessionsSheet), findsNothing);
      expect(h.location, '/session/mb/t1');
    }
  });

  testWidgets('an offline computer’s sessions are not offered', (t) async {
    links.set('mini', down(sessions: [row('c1', title: 'Release notes', chat: true)]));
    await open(t, '/session/mb/t1');
    await t.tap(find.text('Terminal 1'));
    await t.pumpAndSettle();
    expect(find.text('Open sessions · 2'), findsOneWidget);
    expect(find.text('Release notes'), findsNothing);
  });

  testWidgets('swipe left → next session, swipe right → previous (not over a terminal)', (t) async {
    final h = await open(t, '/session/mb/c1');
    // First session: nothing before it.
    await t.flingFrom(const Offset(60, 400), const Offset(220, 0), 1200);
    await t.pumpAndSettle();
    expect(h.location, '/session/mb/c1');
    await t.flingFrom(const Offset(300, 400), const Offset(-220, 0), 1200);
    await t.pumpAndSettle();
    expect(h.location, '/session/mb/t1');
    // A terminal keeps sideways drags for selection and the program.
    await t.flingFrom(const Offset(300, 400), const Offset(-220, 0), 1200);
    await t.pumpAndSettle();
    expect(h.location, '/session/mb/t1');
    await t.flingFrom(const Offset(60, 400), const Offset(220, 0), 1200);
    await t.pumpAndSettle();
    expect(h.location, '/session/mb/t1');
  });

  testWidgets('swipe right from the last session goes back to the terminal before it', (t) async {
    final h = await open(t, '/session/mini/c1');
    await t.flingFrom(const Offset(60, 400), const Offset(220, 0), 1200);
    await t.pumpAndSettle();
    expect(h.location, '/session/mb/t1');
  });

  testWidgets('⋮ full access: the five items of the mockup', (t) async {
    await open(t, '/session/mb/t1');
    await menu(t);
    for (final item in ['Rename', 'Meters', 'Mute alerts', 'Stop', 'Close session']) {
      expect(find.text(item), findsOneWidget, reason: item);
    }
  });

  testWidgets('⋮ view only: Rename, Stop and Close are hidden', (t) async {
    links.set('mb', up(sessions: mbRows, workspaces: mbWs, viewOnly: true));
    await open(t, '/session/mb/t1');
    await menu(t);
    expect(find.text('Meters'), findsOneWidget);
    expect(find.text('Mute alerts'), findsOneWidget);
    for (final item in ['Rename', 'Stop', 'Close session']) {
      expect(find.text(item), findsNothing, reason: item);
    }
  });

  testWidgets('a view-only stored access hides them before the hello too', (t) async {
    store = MemStore([savedComputer('mb', 'Office Mac', access: 'view')]);
    links.set('mb', LinkStatus(state: LinkState.connecting, sessions: mbRows, workspaces: mbWs));
    await open(t, '/session/mb/t1');
    await menu(t);
    expect(find.text('Rename'), findsNothing);
    expect(find.text('Close session'), findsNothing);
  });

  testWidgets('Rename sends the cleaned name; the next list shows it', (t) async {
    await open(t, '/session/mb/t1');
    await menu(t);
    await pick(t, 'Rename');
    expect(find.text('Rename session'), findsOneWidget);
    await t.enterText(find.byType(TextField), '  my build ');
    await pick(t, 'Rename');
    expect(actions.log, ['rename mb/t1 "my build"']);
    links.set('mb', up(sessions: [mbRows[0], row('t1', label: 'Terminal 1', custom: 'my build', ws: 'win-1')], workspaces: mbWs));
    await t.pumpAndSettle();
    expect(find.text('my build'), findsOneWidget);
  });

  testWidgets('Rename to nothing restores the automatic name; Cancel sends nothing', (t) async {
    await open(t, '/session/mb/t1');
    await menu(t);
    await pick(t, 'Rename');
    await pick(t, 'Cancel');
    expect(actions.log, isEmpty);
    await menu(t);
    await pick(t, 'Rename');
    await t.enterText(find.byType(TextField), '');
    expect(find.text('e.g. verifier'), findsOneWidget);
    await pick(t, 'Rename');
    expect(actions.log, ['rename mb/t1 ""']);
  });

  testWidgets('Stop: Ctrl-C for a terminal, interrupt for a chat', (t) async {
    final h = await open(t, '/session/mb/t1');
    await menu(t);
    await pick(t, 'Stop');
    expect(actions.log, ['stop mb/t1 terminal']);
    h.router.replace('/session/mb/c1');
    await t.pumpAndSettle();
    await menu(t);
    await pick(t, 'Stop');
    expect(actions.log.last, 'stop mb/c1 chat');
  });

  testWidgets('Close asks first (Tauri text), then closes and leaves', (t) async {
    final h = await open(t, '/session/mb/t1');
    await menu(t);
    await pick(t, 'Close session');
    expect(find.text('Close "Terminal 1"?'), findsOneWidget);
    expect(find.text('The process will be killed.'), findsOneWidget);
    await pick(t, 'Cancel');
    expect(actions.log, isEmpty);
    expect(h.location, '/session/mb/t1');
    await menu(t);
    await pick(t, 'Close session');
    await t.tap(find.text('Close session').last);
    await t.pumpAndSettle();
    expect(actions.log, ['close mb/t1']);
    expect(h.location, '/');
    expect(find.text('page home'), findsOneWidget);
  });

  testWidgets('Meters opens this session’s meters page', (t) async {
    await open(t, '/session/mb/t1');
    await menu(t);
    await pick(t, 'Meters');
    expect(find.text('page meters mb/t1'), findsOneWidget);
  });

  testWidgets('the folder button opens the computer (Files arrive in wave 4)', (t) async {
    await open(t, '/session/mb/t1');
    await t.tap(find.byIcon(PdIcons.folder));
    await t.pumpAndSettle();
    expect(find.text('page computer mb'), findsOneWidget);
  });

  testWidgets('Mute alerts: kept per session, the item turns into Unmute alerts', (t) async {
    await open(t, '/session/mb/t1');
    await menu(t);
    await pick(t, 'Mute alerts');
    expect(prefs.get(SessionPrefs.mutes), {'mb': ['r:t1']});
    await menu(t);
    expect(find.text('Unmute alerts'), findsOneWidget);
    await pick(t, 'Unmute alerts');
    expect(prefs.get(SessionPrefs.mutes), isEmpty);
  });

  testWidgets('a chat is muted by its Claude session id', (t) async {
    await open(t, '/session/mb/c1');
    final desk = FakeDesktop('c1', 3, sid: 'sess-1');
    chatLink.deliver(desk.attachReply(chatLink.last('ui_attach')!));
    await t.pumpAndSettle();
    await menu(t);
    await pick(t, 'Mute alerts');
    expect(prefs.get(SessionPrefs.mutes), {'mb': ['s:sess-1']});
  });

  testWidgets('closed on the computer while open → the screen ends', (t) async {
    final h = await open(t, '/session/mb/t1');
    links.set('mb', up(sessions: [mbRows[0]], workspaces: mbWs));
    await t.pumpAndSettle();
    expect(h.location, '/');
  });

  testWidgets('closed on the computer under another session: that one stays; Back passes over the closed one', (t) async {
    final h = await open(t, '/session/mb/t1');
    unawaited(GoRouter.of(t.element(find.byType(LiveSessionScreen))).push('/session/mb/c1'));
    await t.pumpAndSettle();
    links.set('mb', up(sessions: [mbRows[0]], workspaces: mbWs));
    await t.pumpAndSettle();
    // The keyboard comes and goes: the screen below builds again too.
    for (final bottom in [300.0, 0.0]) {
      t.view.viewInsets = FakeViewPadding(bottom: bottom);
      t.view.padding = FakeViewPadding(bottom: bottom > 0 ? 0 : 34);
      await t.pumpAndSettle();
    }
    expect(find.text('Wave 2 build'), findsOneWidget);
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(find.byType(LiveSessionScreen), findsNothing);
    expect(h.location, '/');
  });

  testWidgets('never listed while the computer is up → "no longer open" after the wait', (t) async {
    final h = await open(t, '/session/mb/zz');
    expect(find.text('Loading…'), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(find.text('This session is no longer open on Office Mac.'), findsOneWidget);
    await t.tap(find.text('Back'));
    await t.pumpAndSettle();
    expect(h.location, '/');
  });

  testWidgets('computer offline: the phone’s copy of the chat, "offline" under the title', (t) async {
    links.set('mb', down());
    await open(t, '/session/mb/c9');
    expect(find.byType(LiveChatBody), findsOneWidget);
    expect(find.text('Office Mac · offline'), findsOneWidget);
    // Not left, even after the wait.
    await t.pump(const Duration(seconds: 4));
    expect(find.byType(LiveChatBody), findsOneWidget);
  });

  testWidgets('offline with the last list: the session keeps its name and kind', (t) async {
    links.set('mb', down(sessions: mbRows, workspaces: mbWs));
    await open(t, '/session/mb/t1');
    expect(find.text('Terminal 1'), findsOneWidget);
    expect(find.text('Office Mac · web-app · offline'), findsOneWidget);
    expect(find.byType(PhoneTerminalView), findsOneWidget);
  });

  testWidgets('Playdown closed on the computer: the stale list is not trusted (S-C4)', (t) async {
    closed = {'mini'};
    await open(t, '/session/mini/c1');
    expect(find.text('Release notes'), findsOneWidget);
    expect(find.text('Studio · Playdown is closed'), findsOneWidget);
    expect(find.byType(LiveChatBody), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
    expect(find.byType(LiveChatBody), findsOneWidget, reason: 'not left: it may come back');
    // From another computer, Studio's stale sessions are not offered.
    closed = {'mini'};
    await open(t, '/session/mb/t1');
    await t.tap(find.text('Terminal 1'));
    await t.pumpAndSettle();
    expect(find.text('Open sessions · 2'), findsOneWidget);
  });

  testWidgets('Playdown quits while open: the link drops its list, the title keeps the name (verifier)', (t) async {
    // Playdown is closed there (the cubit is read once per harness), and
    // the link still has the list it had before the S-C4 event.
    closed = {'mini'};
    await open(t, '/session/mini/c1');
    expect(find.text('Release notes'), findsOneWidget);
    // S-C4 on the link: `playdown up:false` clears the lists.
    links.set('mini', up(sessions: const []));
    await t.pumpAndSettle();
    expect(find.text('Release notes'), findsOneWidget, reason: 'not the chat fallback "Claude"');
    expect(find.text('Studio · Playdown is closed'), findsOneWidget);
  });

  testWidgets('a computer the phone does not keep → the mock screen (gallery ids)', (t) async {
    await open(t, '/session/macbook/wave-2-build');
    expect(find.byType(SessionView), findsOneWidget);
    expect(find.byType(LiveSessionScreen), findsNothing);
  });

  test('SessionLiveCubit: live app + a saved computer', () {
    final c = appDeps(liveSessionOverrides(store, links));
    addTearDown(c.close);
    expect(c.read<SessionLiveCubit>('mb').state, isTrue);
    expect(c.read<SessionLiveCubit>('macbook').state, isFalse, reason: 'a mock computer id (gallery, device shots)');
    expect(c.read<SessionLiveCubit>('forgotten').state, isTrue, reason: 'never mock data for a live id');
    final mock = appDeps();
    addTearDown(mock.close);
    expect(mock.read<SessionLiveCubit>('mb').state, isFalse);
  });

  test('switcher: computers in saved order; the current computer even when offline', () async {
    links.set('mb', down(sessions: mbRows, workspaces: mbWs));
    final c = appDeps(liveSessionOverrides(store, links));
    addTearDown(c.close);
    final sub = c.listen((SessionSwitcherCubit c) => c.state, (_, _) {}, key: const SessionKey('mb', 't1'), now: true);
    addTearDown(sub.close);
    await pumpEventQueue();
    final sw = c.read<SessionSwitcherCubit>(const SessionKey('mb', 't1')).state;
    expect(sw.chips.map((x) => x.label), ['Release notes · Studio', 'Wave 2 build', 'Terminal 1']);
    expect(sw.chips.map((x) => x.selected), [false, false, true]);
    expect(c.read<OpenSessionsCubit>().state.map((s) => s.key), [const SessionKey('mini', 'c1')]);
  });
}
