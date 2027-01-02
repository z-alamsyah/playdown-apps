// Live chat UI (chat sync v2): the list never moves what is on screen, a sent
// message turns into its turn without a visible change, a kept chat shows in
// the first frame, and an event that changes nothing builds no row.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/di/di.dart';
import 'package:playdown_mobile/app/icons.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/data/cubits.dart';
import 'package:playdown_mobile/data/sync/store.dart';
import 'package:playdown_mobile/features/session/data/cubits.dart' show ChatAgentCubit;
import 'package:playdown_mobile/ui/chat/chat.dart';

import '../../data/support.dart';

// ------------------------------------------------------------ fixtures

const _t0 = 1766584800000; // 2026-12-24 14:00 UTC

Json _json(int i) => i.isEven
    ? {'k': 'k$i', 'd': true, 'u': 'message $i', 'ts': _t0 + i * 60000, 'rows': <Json>[]}
    : {
        'k': 'k$i',
        'd': true,
        'rows': [
          {'t': 'text', 'x': 'Reply $i, first line.\n\nA second paragraph for reply $i, long enough to wrap once.'},
          {'t': 'tool', 'n': 'Bash', 'v': 'Ran', 'd': 'pnpm test', 's': 'ok'},
        ],
        'te': _t0 + i * 60000 + 28000,
        'ms': 28000,
        'cost': 0.42,
      };

final _memo = <int, SyncTurn>{};
SyncTurn _turn(int i) => _memo.putIfAbsent(i, () => SyncTurn(ix: i, h: 'h$i', json: _json(i)));

ChatView _view(int lo, int hi, {bool loadingOlder = false, List<PendingSend> sends = const [], Json? meta}) => ChatView(
  chat: 'pc/r:r1',
  turns: [for (var i = lo; i <= hi; i++) _turn(i)],
  sends: sends,
  meta: meta,
  n: hi + 1,
  loaded: true,
  seen: true,
  atTop: lo == 0,
  olderAvailable: lo > 0,
  loadingOlder: loadingOlder,
  connected: true,
);

void _size(WidgetTester t) {
  t.view.physicalSize = const Size(360, 700);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

Widget _app(Widget body) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: buildPdTheme(),
  home: Scaffold(body: body),
);

/// A list fed from a notifier, as a screen feeds it from the engine.
Future<ValueNotifier<ChatView>> _pumpList(
  WidgetTester t,
  ChatView first, {
  VoidCallback? onLoadOlder,
  LiveChatController? controller,
}) async {
  final v = ValueNotifier(first);
  addTearDown(v.dispose);
  await t.pumpWidget(
    _app(
      ValueListenableBuilder<ChatView>(
        valueListenable: v,
        builder: (_, view, _) => LiveChatList(view: view, onLoadOlder: onLoadOlder, controller: controller),
      ),
    ),
  );
  return v;
}

/// The list fed straight from an engine.
Widget _engineList(ChatSync sync) => _app(
  StreamBuilder<ChatView>(
    stream: sync.views,
    initialData: sync.view,
    builder: (_, s) => LiveChatList(view: s.data!, onRetry: sync.retry),
  ),
);

/// An engine event reaches the screen through a stream: one pump delivers
/// it (and schedules the frame), the next draws it.
Future<void> _frames(WidgetTester t, [int n = 2]) async {
  for (var i = 0; i < n; i++) {
    await t.pump();
  }
}

ScrollPosition _position(WidgetTester t) => t.state<ScrollableState>(find.byType(Scrollable).first).position;

/// The topmost row that is (at least partly) on screen: its key and where it is.
(Key, Offset) _firstVisible(WidgetTester t) {
  final top = t.getTopLeft(find.byType(CustomScrollView)).dy;
  Key? key;
  var best = double.infinity;
  Offset? at;
  for (final e in find.byType(TurnView).evaluate()) {
    final box = e.renderObject! as RenderBox;
    final o = box.localToGlobal(Offset.zero);
    if (o.dy + box.size.height <= top) continue; // built above the screen (cache)
    if (o.dy < best) {
      best = o.dy;
      at = o;
      key = e.findAncestorWidgetOfExactType<KeyedSubtree>()!.key;
    }
  }
  return (key!, at!);
}

Offset _offsetOf(WidgetTester t, Key key) {
  final e = find.byKey(key).evaluate().single;
  final box = find.descendant(of: find.byKey(key), matching: find.byType(TurnView)).evaluate().single.renderObject!
      as RenderBox;
  expect(e.mounted, isTrue);
  return box.localToGlobal(Offset.zero);
}

/// No store (the engine works without one); not reported as an error.
Future<ChatStore> _noStore() => Future<ChatStore>.error(StateError('no store in this test'))..ignore();

ChatSync _engine(FakeLink link, FakeClock clock) {
  final sync = ChatSync(
    link: link,
    store: _noStore(),
    computer: 'pc',
    rowId: 'r1',
    clock: clock,
  );
  unawaited(sync.open());
  return sync;
}

void main() {
  setUp(() => TurnView.builds = 0);

  testWidgets('prepending older turns keeps the first visible row where it is (pixel-exact)', (t) async {
    _size(t);
    final v = await _pumpList(t, _view(100, 149), onLoadOlder: () {});
    await t.pumpAndSettle();
    // Scroll up into the middle of the window.
    await t.drag(find.byType(CustomScrollView), const Offset(0, 900));
    await t.pumpAndSettle();
    final (key, before) = _firstVisible(t);

    // A page is asked for: the spinner row comes at the far top.
    v.value = _view(100, 149, loadingOlder: true);
    await t.pump();
    expect(_offsetOf(t, key), before);

    // 50 older turns arrive (and the spinner goes) in one view.
    v.value = _view(50, 149);
    await t.pump();
    expect(_offsetOf(t, key), before);
    await t.pumpAndSettle();
    expect(_offsetOf(t, key), before);

    // Also at the bottom: nothing moves.
    await t.drag(find.byType(CustomScrollView), const Offset(0, -20000));
    await t.pumpAndSettle();
    final (bKey, bBefore) = _firstVisible(t);
    v.value = _view(0, 149);
    await t.pump();
    expect(_offsetOf(t, bKey), bBefore);
  });

  testWidgets('near the top asks for older turns; spinner only while a page is on its way, nothing at ix 0', (t) async {
    _size(t);
    var asked = 0;
    final v = await _pumpList(t, _view(140, 149), onLoadOlder: () => asked++);
    await t.pump();
    expect(asked, 1, reason: '10 turns do not fill 1.5 screens above');
    expect(find.byType(CircularProgressIndicator), findsNothing);

    v.value = _view(140, 149, loadingOlder: true);
    await t.pump();
    await t.drag(find.byType(CustomScrollView), const Offset(0, 5000));
    await t.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(asked, 1, reason: 'not again while a page is on its way');

    v.value = _view(0, 149);
    await t.pumpAndSettle();
    await t.drag(find.byType(CustomScrollView), const Offset(0, 40000));
    await t.pumpAndSettle();
    expect(find.text('message 0'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('follows the bottom; scrolled up nothing moves and Latest jumps down', (t) async {
    _size(t);
    final c = LiveChatController();
    final v = await _pumpList(t, _view(0, 30), controller: c);
    await t.pumpAndSettle();
    var p = _position(t);
    expect(p.pixels, p.maxScrollExtent);

    // A new turn while at the bottom: still at the bottom, in the same frame.
    v.value = _view(0, 31);
    await t.pump();
    p = _position(t);
    expect(p.pixels, p.maxScrollExtent);
    expect(find.text('Reply 31, first line.', findRichText: true), findsOneWidget);
    expect(find.text('Latest'), findsNothing);

    // Scrolled up: a new turn does not move what is read.
    await t.drag(find.byType(CustomScrollView), const Offset(0, 600));
    await t.pumpAndSettle();
    expect(c.following, isFalse);
    final (key, before) = _firstVisible(t);
    v.value = _view(0, 33);
    await t.pump();
    expect(_offsetOf(t, key), before);
    await t.pump();
    expect(find.text('Latest'), findsOneWidget);

    await t.tap(find.text('Latest'));
    await t.pump();
    p = _position(t);
    expect(p.pixels, p.maxScrollExtent);
    expect(c.following, isTrue);
    await t.pump();
    expect(find.text('Latest'), findsNothing);
  });

  testWidgets('scrolled up only a little nothing moves either, and back at the bottom it follows', (t) async {
    _size(t);
    final v = await _pumpList(t, _view(0, 30));
    await t.pumpAndSettle();
    final mouse = TestPointer(1, PointerDeviceKind.mouse)..hover(t.getCenter(find.byType(CustomScrollView)));
    await t.sendEventToBinding(mouse.scroll(const Offset(0, -30)));
    await t.pump();
    final (key, before) = _firstVisible(t);
    v.value = _view(0, 31);
    await t.pump();
    expect(_offsetOf(t, key), before);

    await t.sendEventToBinding(mouse.scroll(const Offset(0, 5000)));
    await t.pump();
    v.value = _view(0, 32);
    await t.pump();
    expect(_position(t).pixels, _position(t).maxScrollExtent);
  });

  testWidgets('a sent message becomes its turn with no visible change (no frame with both or neither)', (t) async {
    _size(t);
    final link = FakeLink();
    final clock = FakeClock();
    final desk = FakeDesktop('r1', 12);
    final sync = _engine(link, clock);
    addTearDown(sync.close);
    await t.pump();
    link.deliver(desk.attachReply(link.last('ui_attach')!));
    await t.pumpWidget(_engineList(sync));
    await t.pumpAndSettle();

    final p = sync.send('hello there')!;
    await _frames(t);
    final bubble = find.text('hello there');
    expect(bubble, findsOneWidget);
    expect(find.byType(SendStatus), findsOneWidget);
    Rect box() => t.getRect(find.ancestor(of: bubble, matching: find.byType(SnapBox)).first);
    final text = t.getRect(bubble), rect = box();

    // The desktop's turn with the same cid arrives.
    desk.add(desk.userTurn('hello there', cid: p.cid));
    link.deliver(desk.ui(fromIx: desk.n - 1));
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 16));
      expect(bubble, findsOneWidget, reason: 'frame $i: exactly one bubble');
      expect(t.getRect(bubble), text, reason: 'frame $i: same place');
      expect(box(), rect, reason: 'frame $i: same bubble');
    }
    expect(find.byType(SendStatus), findsNothing);
    expect(sync.view.sends, isEmpty);
    expect(sync.view.turns.last.cid, p.cid);
  });

  testWidgets('Not sent · Retry under a refused message; Retry sends the same cid', (t) async {
    _size(t);
    final link = FakeLink();
    final clock = FakeClock();
    final desk = FakeDesktop('r1', 6);
    final sync = _engine(link, clock);
    addTearDown(sync.close);
    await t.pump();
    link.deliver(desk.attachReply(link.last('ui_attach')!));
    await t.pumpWidget(_engineList(sync));
    await t.pumpAndSettle();

    final p = sync.send('again')!;
    link.deliver(desk.ack(p.cid, why: 'busy'));
    await _frames(t);
    expect(find.text('Not sent · '), findsOneWidget);
    await t.tap(find.text('Retry'));
    await _frames(t);
    expect(link.ops('ui_send').map((o) => o['cid']), [p.cid, p.cid]);
    expect(find.text('Retry'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('no row is built again on an event that changes nothing on it', (t) async {
    _size(t);
    final link = FakeLink();
    final clock = FakeClock();
    final desk = FakeDesktop('r1', 60);
    final sync = _engine(link, clock);
    addTearDown(sync.close);
    await t.pump();
    link.deliver(desk.attachReply(link.last('ui_attach')!));
    await t.pumpWidget(_engineList(sync));
    await t.pumpAndSettle();
    expect(TurnView.builds, greaterThan(0));

    // The same update again: nothing changes.
    TurnView.builds = 0;
    link.deliver(desk.ui(fromIx: desk.n - 1));
    await _frames(t);
    expect(TurnView.builds, 0);

    // Only the meta changes (Claude starts working): the view is new, no row is.
    link.deliver(desk.ui(fromIx: desk.n, meta: {...desk.meta, 'busy': true}));
    await _frames(t);
    expect(TurnView.builds, 0);

    // The newest turn streams: that row only.
    desk.grow(' and more');
    link.deliver(desk.ui(fromIx: desk.n - 1, meta: {...desk.meta, 'busy': true}));
    await _frames(t);
    expect(TurnView.builds, 1);
  });

  testWidgets('scrolling through a long chat keeps the parsed-row caches bounded', (t) async {
    _size(t);
    final v = await _pumpList(t, _view(0, 599));
    await t.pumpAndSettle();
    final p = _position(t);
    // From the bottom to the top in screen-sized steps: every row is built once.
    while (p.pixels > p.minScrollExtent) {
      p.jumpTo(math.max(p.minScrollExtent, p.pixels - 600));
      await t.pump();
    }
    v.value = _view(0, 600); // one more build, which trims
    await t.pump();
    expect(LiveChatList.cachedForTest, lessThanOrEqualTo(LiveChatList.cacheMax));
    expect(TurnView.builds, greaterThan(LiveChatList.cacheMax));
  });

  testWidgets('a chat kept on the phone shows in the first frame, no Loading…', (t) async {
    _size(t);
    final file = StoreFile();
    addTearDown(file.delete);
    final link = FakeLink(online: false);
    final clock = FakeClock();
    late final Future<ChatStore> store;
    late final ChatSyncHub hub;
    await t.runAsync(() async {
      // Last time: 60 turns of this chat were kept.
      final seed = await file.open();
      final key = ChatKeys.row('pc', 'r1');
      seed.putTurns(key, [for (var i = 0; i < 60; i++) SyncTurn(ix: i, h: 'h$i', json: _json(i))]);
      seed.saveChat(key, n: 60, computer: 'pc', rid: 'r1');
      await seed.flush();
      await seed.close();
      store = file.open();
      hub = ChatSyncHub(store: store, linkOf: (_) => link, clock: clock);
      // What the session list does before it opens the screen.
      final sync = hub.acquire(const ChatRef('pc', 'r1'));
      while (!sync.view.loaded) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    addTearDown(() async {
      await t.runAsync(() async {
        await hub.dispose();
        await (await store).close();
      });
    });

    await t.pumpWidget(
      AppScope(
        setups: [put<ChatSyncHub>(hub)],
        child: _app(const LiveChatBody(chat: ChatRef('pc', 'r1'))),
      ),
    );
    // First frame: the newest kept turns, at the bottom.
    expect(find.text('message 58'), findsOneWidget);
    expect(find.text('Loading…'), findsNothing);
    hub.release(const ChatRef('pc', 'r1'));
  });

  testWidgets('a chat with nothing kept says Loading… until the computer answers', (t) async {
    _size(t);
    final link = FakeLink();
    final clock = FakeClock();
    final desk = FakeDesktop('r1', 8);
    final hub = ChatSyncHub(
      store: _noStore(),
      linkOf: (_) => link,
      clock: clock,
    );
    addTearDown(hub.dispose);
    await t.pumpWidget(
      AppScope(
        setups: [put<ChatSyncHub>(hub)],
        child: _app(const LiveChatBody(chat: ChatRef('pc', 'r1'))),
      ),
    );
    await t.pump();
    expect(find.text('Loading…'), findsOneWidget);
    link.deliver(desk.attachReply(link.last('ui_attach')!));
    await _frames(t);
    expect(find.text('Loading…'), findsNothing);
    expect(find.text('message 6'), findsOneWidget);
  });

  testWidgets('composer: Send clears and keeps focus; busy = Stop, or a Send that waits', (t) async {
    _size(t);
    final link = FakeLink();
    final clock = FakeClock();
    final desk = FakeDesktop('r1', 4);
    final hub = ChatSyncHub(
      store: _noStore(),
      linkOf: (_) => link,
      clock: clock,
    );
    addTearDown(hub.dispose);
    await t.pumpWidget(
      AppScope(
        setups: [put<ChatSyncHub>(hub)],
        child: _app(const LiveChatBody(chat: ChatRef('pc', 'r1'))),
      ),
    );
    await t.pump();
    link.deliver(desk.attachReply(link.last('ui_attach')!));
    await _frames(t);

    await t.tap(find.byType(TextField));
    await t.enterText(find.byType(TextField), 'run the tests');
    await t.pump();
    await t.tap(find.byIcon(PdIcons.up));
    await _frames(t);
    expect(link.last('ui_send')!['text'], 'run the tests');
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    expect(t.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus, isTrue);
    expect(find.text('run the tests'), findsOneWidget, reason: 'the bubble shows at once');

    // Claude works: ■ Stop with nothing typed.
    link.deliver(desk.ui(fromIx: desk.n, meta: {...desk.meta, 'busy': true}));
    await _frames(t);
    expect(find.byIcon(PdIcons.stop), findsOneWidget);
    await t.tap(find.byIcon(PdIcons.stop));
    expect(link.last('ui_interrupt'), isNotNull);

    // With text: Send; the message waits on the phone.
    await t.enterText(find.byType(TextField), 'next');
    await t.pump();
    expect(find.byIcon(PdIcons.stop), findsNothing);
    final sends = link.ops('ui_send').length;
    await t.tap(find.byIcon(PdIcons.up));
    await t.pump();
    expect(link.ops('ui_send').length, sends);
    String typed() => t.widget<TextField>(find.byType(TextField)).controller!.text;
    expect(typed(), isEmpty);
    expect(find.text('Sends when Claude is done · '), findsOneWidget);

    // Cancel gives the text back; sent again, it goes when Claude is done.
    await t.tap(find.text('Cancel'));
    await _frames(t);
    expect(find.textContaining('Sends when'), findsNothing);
    expect(typed(), 'next');
    await t.tap(find.byIcon(PdIcons.up));
    await _frames(t);
    desk.add(desk.userTurn('run the tests', cid: link.last('ui_send')!['cid'] as String));
    link.deliver(desk.ui(fromIx: desk.n - 1, meta: desk.meta));
    await _frames(t);
    expect(link.ops('ui_send').length, sends + 1);
    expect(link.last('ui_send')!['text'], 'next');
    expect(find.textContaining('Sends when'), findsNothing);
  });

  testWidgets('a chat with another agent names that one', (t) async {
    _size(t);
    final link = FakeLink();
    final desk = FakeDesktop('r1', 2);
    final hub = ChatSyncHub(store: _noStore(), linkOf: (_) => link, clock: FakeClock());
    addTearDown(hub.dispose);
    await t.pumpWidget(
      AppScope(
        setups: [
          put<ChatSyncHub>(hub),
          (deps) => deps.keyed<ChatAgentCubit, ChatRef>((deps, _) => ChatAgentCubit.by(deps, (_) => 'OpenCode')),
        ],
        child: _app(const LiveChatBody(chat: ChatRef('pc', 'r1'))),
      ),
    );
    await t.pump();
    link.deliver(desk.attachReply(link.last('ui_attach')!));
    await _frames(t);
    expect(find.text('Message OpenCode…'), findsOneWidget);
    link.deliver(desk.ui(fromIx: desk.n, meta: {...desk.meta, 'busy': true, 'starting': true}));
    await _frames(t);
    expect(find.text('Starting OpenCode…'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'next');
    await t.pump();
    await t.tap(find.byIcon(PdIcons.up));
    await _frames(t);
    expect(find.text('Sends when OpenCode is done · '), findsOneWidget);
    expect(find.textContaining('Claude'), findsNothing);
  });
}
