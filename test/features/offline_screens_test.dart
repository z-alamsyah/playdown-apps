// Screens of an offline computer: what this device kept, marked as such,
// look only, with Reconnect.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/router.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/data/models.dart' show SessionKind, SessionStatus;
import 'package:playdown_mobile/data/offline/offline_store.dart';
import 'package:playdown_mobile/data/providers.dart';
import 'package:playdown_mobile/data/sync/store.dart';
import 'package:playdown_mobile/features/computers/ui/providers.dart';
import 'package:playdown_mobile/features/editor/data/editor_link.dart';
import 'package:playdown_mobile/features/editor/ui/p8_live.dart';
import 'package:playdown_mobile/features/files/ui/files_panel_live.dart';
import 'package:playdown_mobile/features/files/ui/p7c_live.dart';
import 'package:playdown_mobile/features/meters/meters.dart';
import 'package:playdown_mobile/features/sessions/data/models.dart' as data;
import 'package:playdown_mobile/features/sessions/ui/phone/home_models.dart';
import 'package:playdown_mobile/screens/tablet_b/t3.dart';
import 'package:playdown_mobile/ui/chat/chat.dart';
import 'package:playdown_mobile/ui/chrome/chrome.dart';

import '../data/support.dart';
import '../screens/phone_a/w2b_support.dart' as phone;
import '../screens/tablet_b/w2d_support.dart' as tablet;
import 'editor/fixtures.dart' as editor;
import 'files/ui/support.dart' as files;
import 'meters/fakes.dart';

final _seen = DateTime.now().subtract(const Duration(minutes: 20));

class _Retries extends ComputerActions {
  _Retries(super.ref, this.log);

  final List<String> log;

  @override
  void retry(String id) => log.add(id);
}

/// Computer "Studio" is offline, last seen 20 minutes ago; Reconnect goes to
/// [retries].
List<Override> _offline(String id, List<String> retries) => [
  offlineComputerProvider.overrideWith((ref, c) => c == id ? OfflineComputer('Studio', _seen) : null),
  computerActionsProvider.overrideWith((ref) => _Retries(ref, retries)),
];

Widget _app(Widget body, List<Override> overrides) => ProviderScope(
  overrides: overrides,
  child: MaterialApp(debugShowCheckedModeBanner: false, theme: buildPdTheme(), home: Scaffold(body: body)),
);

void _size(WidgetTester t, Size size) {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

void main() {
  testWidgets('P1: the last sessions under their offline computer; they open', (t) async {
    final d = phone.twoComputers();
    d.computers = [d.computers.first, const HomeComputer(id: phone.studioId, name: 'Studio', offline: true)];
    d.sessions = [
      for (final s in d.sessions)
        if (s.computerId == phone.officeId) s,
      for (final (id, title, chat) in [('c3', 'Release', true), ('t9', 'Terminal 9', false)])
        HomeSession(
          computerId: phone.studioId,
          id: id,
          title: title,
          kind: chat ? SessionKind.agent : SessionKind.terminal,
          status: SessionStatus.idle,
          chat: chat,
          root: '/home/me/site',
          cached: true,
        ),
    ];
    final log = await phone.pumpHome(t, data: d, port: phone.FakePort());
    expect(find.textContaining('Studio is offline'), findsOneWidget);
    expect(find.text(PdOfflineBar.reconnect), findsOneWidget);
    expect(find.text('Terminal 9'), findsOneWidget, reason: 'not hidden in Idle');
    await t.tap(find.text('Release'));
    await t.pumpAndSettle();
    expect(log.pushed.single, startsWith('/session/studio/c3'));
  });

  testWidgets('T1: the last sessions under their offline computer; one opens in its folder', (t) async {
    final retries = <String>[];
    final office = tablet.twoComputers().computers.first;
    await tablet.pumpTabletApp(t, Routes.tHome, [
      ...tablet.liveOverrides(
        data.SessionsSnapshot(
          computers: [
            office,
            data.ComputerSessions(
              id: 'studio',
              name: 'Studio',
              state: LinkState.down,
              failed: true,
              sessions: [
                for (final (id, name, chat) in [('s1', 'deploy', false), ('s2', 'Release', true)])
                  data.LiveSession(
                    key: data.SessionKey('studio', id),
                    label: name,
                    rawStatus: 'idle',
                    chat: chat,
                    ws: 'w-a',
                    computerName: 'Studio',
                    root: tablet.studioRoot,
                    folderName: 'tool',
                    folderPath: '~/oss/tool',
                    cached: true,
                  ),
              ],
              folders: [tablet.folder(tablet.studioRoot, computer: 'studio', computerName: 'Studio', cached: true)],
              foldersCached: true,
            ),
          ],
        ),
      ),
      ..._offline('studio', retries),
    ]);
    expect(find.textContaining('Studio is offline'), findsOneWidget);
    await t.tap(find.text(PdOfflineBar.reconnect));
    expect(retries, ['studio']);
    await t.tap(find.text('Release'));
    await t.pumpAndSettle();
    expect(tablet.locationOf(t), Routes.tFolderOf('studio', tablet.studioRoot, session: 's2'));
    expect(find.byType(T3Screen), findsOneWidget);
    // Nothing of this chat was kept: the bar does not claim to show it.
    expect(find.textContaining('Studio is offline. Last seen'), findsOneWidget);
  });

  testWidgets('chat: the bar; a message fails with Retry, which also reconnects', (t) async {
    _size(t, const Size(380, 780));
    final retries = <String>[];
    final link = FakeLink();
    final desk = FakeDesktop('r1', 4);
    final hub = ChatSyncHub(
      store: Future<ChatStore>.error(StateError('no store'))..ignore(),
      linkOf: (_) => link,
      clock: FakeClock(),
    );
    addTearDown(hub.dispose);
    await t.pumpWidget(
      _app(const LiveChatBody(chat: ChatRef('pc', 'r1')), [
        chatSyncHubProvider.overrideWithValue(hub),
        ..._offline('pc', retries),
      ]),
    );
    await t.pump();
    link.deliver(desk.attachReply(link.last('ui_attach')!));
    link
      ..offline = true
      ..goOffline();
    hub.acquire(const ChatRef('pc', 'r1')).send('Lanjut dong');
    for (var i = 0; i < 4; i++) {
      await t.pump();
    }
    expect(find.textContaining('Studio is offline. This is what it showed at'), findsOneWidget);
    expect(find.text('Lanjut dong'), findsOneWidget);
    await t.tap(find.textContaining('Retry'));
    await t.pump();
    expect(retries, ['pc']);
    expect(link.ops('ui_send'), isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('files: phone list and tablet tree stay, with the bar', (t) async {
    final retries = <String>[];
    final port = files.p7cFixture();
    final store = MemoryOfflineStore();
    List<Override> over() => [
      ...files.filesOverrides(port, nav: files.RecordingNav()),
      offlineStoreProvider.overrideWithValue(store),
      ..._offline(files.kComputer, retries),
    ];
    await files.setPhoneSize(t);
    await t.pumpWidget(
      files.phoneApp(const P7cLiveScreen(computerId: files.kComputer, root: files.kRoot, path: 'src/chats'), over()),
    );
    await t.pumpAndSettle();
    port.setOnline(false);
    await t.pumpAndSettle();
    expect(find.textContaining('Studio is offline. Last updated'), findsOneWidget);
    expect(find.text('api.ts'), findsOneWidget);
    await t.tap(find.text(PdOfflineBar.reconnect));
    expect(retries, [files.kComputer]);

    port.setOnline(true);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(
      files.phoneApp(
        const Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: 260, child: LiveFilesPanel(computerId: files.kComputer, root: files.kRoot)),
        ),
        over(),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('src'));
    await t.pumpAndSettle();
    port.setOnline(false);
    await t.pumpAndSettle();
    expect(find.textContaining('Studio is offline'), findsOneWidget);
    expect(find.text('chats'), findsOneWidget);
    expect(find.text('README.md'), findsOneWidget);
  });

  testWidgets('editor: the kept text, look only', (t) async {
    _size(t, const Size(380, 780));
    final store = MemoryOfflineStore();
    await store.put('pc', OfflineKeys.text(editor.listPath), {'text': editor.listTs, 'stamp': 'v0'}, at: _seen);
    await t.pumpWidget(
      _app(const LiveP8Screen(computerId: 'pc', root: editor.root, path: editor.listPath), [
        editorLinkProvider.overrideWith((ref, _) => editor.FakeEditorLink(online: false)),
        openFilesStoreProvider.overrideWithValue(store),
        ..._offline('pc', []),
      ]),
    );
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.textContaining('Studio is offline'), findsOneWidget);
    final text = t.widgetList<RichText>(find.byType(RichText)).map((r) => r.text.toPlainText()).join('\n');
    expect(text, contains('listChats'));
    expect(ProviderScope.containerOf(t.element(find.byType(LiveP8Screen))).read(editorReadOnlyProvider('pc')), isTrue);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('meters panel: the last numbers with their time', (t) async {
    _size(t, const Size(260, 720));
    final store = MemoryOfflineStore();
    final at = _seen.millisecondsSinceEpoch;
    const gib = 1024 * 1024 * 1024;
    await store.put('A', OfflineKeys.meters, {
      'sys': [
        {'cpu_busy': .37, 'cores': 10, 'mem_total': 32 * gib, 'mem_used': 21 * gib, 'pressure': 'normal'},
        at,
      ],
      'terms': [
        [
          {
            'id': 't1',
            'context_size': 200000,
            'context_used': 170000,
            'cost_usd': .5,
            'five_hour': {'used_percentage': 72},
            'seven_day': {'used_percentage': 41},
          },
        ],
        at,
      ],
    });
    await t.pumpWidget(
      _app(const LiveMetersPanel(computerId: 'A', sessionId: 't1'), [
        metersLiveProvider.overrideWithValue(true),
        meterPortProvider.overrideWithValue(FakeMeterPort(isOnline: false)),
        meterVisibleProvider.overrideWithValue(ValueNotifier(true)),
        offlineStoreProvider.overrideWithValue(store),
        ..._offline('A', []),
      ]),
    );
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('Studio is offline. Last updated'), findsOneWidget);
    expect(find.text('37%'), findsOneWidget);
    expect(find.text('66%'), findsOneWidget);
    expect(find.textContaining('72%'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  // ---- on the way to the computer ----

  bool line() => find.byType(LinearProgressIndicator).evaluate().isNotEmpty;

  testWidgets('files: the line while the computer is reached, over what was there', (t) async {
    var arriving = false;
    final port = files.p7cFixture();
    await files.setPhoneSize(t);
    await t.pumpWidget(
      files.phoneApp(const P7cLiveScreen(computerId: files.kComputer, root: files.kRoot, path: 'src/chats'), [
        ...files.filesOverrides(port, nav: files.RecordingNav()),
        offlineStoreProvider.overrideWithValue(MemoryOfflineStore()),
        offlineComputerProvider.overrideWith((ref, _) => null),
        arrivingComputerProvider.overrideWith((ref, _) => arriving),
      ]),
    );
    await t.pumpAndSettle();
    expect(line(), isFalse);
    arriving = true;
    ProviderScope.containerOf(t.element(find.byType(P7cLiveScreen))).invalidate(arrivingComputerProvider);
    await t.pump();
    await t.pump(PdFetching.delay);
    await t.pump();
    expect(line(), isTrue);
    expect(find.text('api.ts'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('offline and trying again: a spinner in the bar, no Reconnect', (t) async {
    final port = files.p7cFixture();
    await files.setPhoneSize(t);
    await t.pumpWidget(
      files.phoneApp(const P7cLiveScreen(computerId: files.kComputer, root: files.kRoot, path: 'src/chats'), [
        ...files.filesOverrides(port, nav: files.RecordingNav()),
        offlineStoreProvider.overrideWithValue(MemoryOfflineStore()),
        ..._offline(files.kComputer, []),
        arrivingComputerProvider.overrideWith((ref, _) => true),
      ]),
    );
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining('Studio is offline'), findsOneWidget);
    expect(find.descendant(of: find.byType(PdOfflineBar), matching: find.byType(CircularProgressIndicator)), findsOneWidget);
    expect(find.text(PdOfflineBar.reconnect), findsNothing);
    expect(line(), isFalse);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('meters: the last numbers and the line until the first reading', (t) async {
    _size(t, const Size(260, 720));
    final store = MemoryOfflineStore();
    const gib = 1024 * 1024 * 1024;
    Map<String, Object?> sys(double cpu) => {
      'cpu_busy': cpu,
      'cores': 10,
      'mem_total': 32 * gib,
      'mem_used': 21 * gib,
      'pressure': 'normal',
    };
    await store.put('A', OfflineKeys.meters, {
      'sys': [sys(.37), _seen.millisecondsSinceEpoch],
    });
    final port = FakeMeterPort(isOnline: true)
      ..answers['sys_sample'] = ((_) => sys(.52))
      ..hold.add('sys_sample');
    await t.pumpWidget(
      _app(const LiveMetersPanel(computerId: 'A', sessionId: 't1'), [
        metersLiveProvider.overrideWithValue(true),
        meterPortProvider.overrideWithValue(port),
        meterVisibleProvider.overrideWithValue(ValueNotifier(true)),
        offlineStoreProvider.overrideWithValue(store),
        offlineComputerProvider.overrideWith((ref, _) => null),
        arrivingComputerProvider.overrideWith((ref, _) => false),
      ]),
    );
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 400));
    await t.pump();
    expect(find.text('37%'), findsOneWidget);
    expect(line(), isTrue);
    port
      ..hold.clear()
      ..release();
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    expect(find.text('52%'), findsOneWidget);
    expect(line(), isFalse);
    await t.pumpWidget(const SizedBox());
  });
}
