// Your messages and Claude's replies: copy buttons, the menu of a held
// message, Fork, the message pinned at the top, "Updating…".

import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/di/di.dart';
import 'package:playdown_mobile/app/icons.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/data/cubits.dart';
import 'package:playdown_mobile/data/sync/store.dart';
import 'package:playdown_mobile/features/composer/drafts.dart';
import 'package:playdown_mobile/features/session/ui/message_menu.dart';
import 'package:playdown_mobile/features/sessions/data/actions.dart';
import 'package:playdown_mobile/features/sessions/data/models.dart' show SessionKey, SessionsSnapshot;
import 'package:playdown_mobile/features/settings/theme/palettes.dart';
import 'package:playdown_mobile/features/settings/theme/themed_color.dart';
import 'package:playdown_mobile/ui/chat/chat.dart';
import 'package:playdown_mobile/ui/chrome/chrome.dart';

import '../../data/support.dart';

const _chat = ChatRef('pc', 'r1');

Future<ChatStore> _noStore() => Future<ChatStore>.error(StateError('no store in this test'))..ignore();

/// A computer that opens (or not) the forked session.
class _Actions extends SessionActions {
  _Actions(this.result)
    : super(
        linkOf: (_) => throw UnimplementedError(),
        snapshot: () => const SessionsSnapshot(),
        snapshots: const Stream.empty(),
        local: null,
      );

  final SessionKey? result;
  final List<(String, String, String)> asked = [];

  @override
  Future<SessionKey?> fork(String computer, {String? ws, required String row, required String turnKey}) async {
    asked.add((computer, row, turnKey));
    return result;
  }
}

class _Rig {
  _Rig(this.link, this.clock, this.desk, this.drafts, this.copied);
  final FakeLink link;
  final FakeClock clock;
  final FakeDesktop desk;
  final DraftStore drafts;
  final List<String> copied;
}

Json _reply(String key, String text, {bool done = true}) => {
  'k': key,
  if (done) 'd': true,
  'u': 'question of $key',
  'ts': 1766584800000,
  'rows': [
    {'t': 'text', 'x': text},
    {'t': 'tool', 'n': 'Bash', 'v': 'Ran', 'd': 'pnpm test', 's': 'ok'},
    {'t': 'text', 'x': 'The end.'},
  ],
  if (done) ...{'te': 1766584828000, 'ms': 28000},
};

Future<_Rig> _pump(
  WidgetTester t, {
  required List<Json> turns,
  bool viewOnly = false,
  Json meta = const {'fork': true},
  _Actions? actions,
  List<Setup> overrides = const [],
  Size size = const Size(420, 1000),
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final copied = <String>[];
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text'] as String);
    return null;
  });
  addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
  final link = FakeLink(viewOnly: viewOnly);
  final clock = FakeClock();
  final desk = FakeDesktop('r1', 0);
  turns.forEach(desk.add);
  final hub = ChatSyncHub(store: _noStore(), linkOf: (_) => link, clock: clock);
  addTearDown(hub.dispose);
  final drafts = MemoryDraftStore();
  await t.pumpWidget(
    AppScope(
      setups: [
        put<ChatSyncHub>(hub),
        put<DraftStore>(drafts),
        if (actions != null) put<SessionActions>(actions),
        ...overrides,
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildPdTheme(),
        home: const Scaffold(body: LiveChatBody(chat: _chat)),
      ),
    ),
  );
  await t.pump();
  link.deliver(desk.attachReply(link.last('ui_attach')!));
  link.deliver(desk.ui(fromIx: desk.offset, meta: meta));
  await t.pumpAndSettle();
  return _Rig(link, clock, desk, drafts, copied);
}

List<String> _menu(WidgetTester t) => [
  for (final e in find.descendant(of: find.byType(PdMenu), matching: find.byType(Text)).evaluate())
    (e.widget as Text).data!,
];

void main() {
  testWidgets('copy buttons: under your message, and under a finished reply (its text only)', (t) async {
    final r = await _pump(t, turns: [_reply('a', 'First **part**.')]);
    expect(find.byIcon(PdIcons.copy), findsNWidgets(2));
    await t.tap(find.byType(CopyButton).first);
    await t.pump();
    expect(r.copied, ['question of a']);
    expect(find.byIcon(PdIcons.check), findsOneWidget);
    await t.pump(const Duration(milliseconds: 1600));
    expect(find.byIcon(PdIcons.check), findsNothing);
    await t.tap(find.byType(CopyButton).last);
    await t.pump();
    expect(r.copied.last, 'First **part**.\n\nThe end.');
    await t.pump(const Duration(milliseconds: 1600));
  });

  testWidgets('no copy button under a reply still being written', (t) async {
    await _pump(t, turns: [_reply('a', 'So far', done: false)]);
    expect(find.byType(CopyButton), findsOneWidget);
  });

  testWidgets('hold your message: Fork, Copy, in the order of the desktop', (t) async {
    final r = await _pump(t, turns: [_reply('a', 'Hi')]);
    await t.longPress(find.text('question of a'));
    await t.pumpAndSettle();
    expect(_menu(t), [MessageMenuTexts.fork, MessageMenuTexts.copy]);
    await t.tap(find.text(MessageMenuTexts.copy));
    await t.pumpAndSettle();
    expect(r.copied, ['question of a']);
    expect(find.byType(PdMenu), findsNothing);
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('hold a reply: Copy message; on a link or a path, those first', (t) async {
    final r = await _pump(t, turns: [_reply('a', 'Plain words here.\n\n[docs](https://example.com/a)\n\n`src/lib/a.ts`')]);
    await t.longPress(find.textContaining('Plain words', findRichText: true));
    await t.pumpAndSettle();
    expect(_menu(t), [MessageMenuTexts.copy]);
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();

    await t.longPressAt(t.getTopLeft(find.textContaining('docs', findRichText: true)) + const Offset(8, 8));
    await t.pumpAndSettle();
    expect(_menu(t), [MessageMenuTexts.openBrowser, MessageMenuTexts.copyLink, MessageMenuTexts.copy]);
    await t.tap(find.text(MessageMenuTexts.copyLink));
    await t.pumpAndSettle();
    expect(r.copied.last, 'https://example.com/a');

    await t.longPressAt(t.getTopLeft(find.text('src/lib/a.ts')) + const Offset(8, 8));
    await t.pumpAndSettle();
    expect(_menu(t), [MessageMenuTexts.openPath, MessageMenuTexts.copyPath, MessageMenuTexts.copy]);
    await t.tap(find.text(MessageMenuTexts.copyPath));
    await t.pumpAndSettle();
    expect(r.copied.last, endsWith('src/lib/a.ts'));
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('hold the path of a page: Open in Browser too; a PDF only where the browser shows it', (t) async {
    await _pump(t, turns: [_reply('a', '`docs/plan.html`\n\n`docs/plan.pdf`')]);
    Future<List<String>> on(String path) async {
      await t.longPressAt(t.getTopLeft(find.text(path)) + const Offset(8, 8));
      await t.pumpAndSettle();
      final got = _menu(t);
      await t.tapAt(const Offset(5, 5));
      await t.pumpAndSettle();
      return got;
    }

    const page = [MessageMenuTexts.openPath, MessageMenuTexts.openBrowser, MessageMenuTexts.copyPath, MessageMenuTexts.copy];
    expect(await on('docs/plan.html'), page);
    expect(await on('docs/plan.pdf'), [MessageMenuTexts.openPath, MessageMenuTexts.copyPath, MessageMenuTexts.copy]);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final ios = await on('docs/plan.pdf');
    debugDefaultTargetPlatformOverride = null;
    expect(ios, page);
  });

  testWidgets('a device that may only look: no Fork', (t) async {
    await _pump(t, turns: [_reply('a', 'Hi')], viewOnly: true);
    await t.longPress(find.text('question of a'));
    await t.pumpAndSettle();
    expect(_menu(t), [MessageMenuTexts.copy]);
  });

  testWidgets('Fork: asks the computer; the message waits in the new composer', (t) async {
    final actions = _Actions(const SessionKey('pc', 'new1'));
    final r = await _pump(t, turns: [_reply('a', 'Hi')], actions: actions);
    await t.longPress(find.text('question of a'));
    await t.pumpAndSettle();
    await t.tap(find.text(MessageMenuTexts.fork));
    await t.pumpAndSettle();
    expect(actions.asked, [('pc', 'r1', 'a')]);
    expect(r.drafts.read(draftKey(const ChatRef('pc', 'new1'))), 'question of a');
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('Fork: an older Playdown is not asked; no new session says so', (t) async {
    final old = _Actions(null);
    await _pump(t, turns: [_reply('a', 'Hi')], meta: const {}, actions: old);
    await t.longPress(find.text('question of a'));
    await t.pumpAndSettle();
    await t.tap(find.text(MessageMenuTexts.fork));
    await t.pump();
    await t.pump();
    expect(find.text(MessageMenuTexts.update), findsOneWidget);
    expect(old.asked, isEmpty);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('Fork: nothing opened on the computer says so', (t) async {
    await _pump(t, turns: [_reply('a', 'Hi')], actions: _Actions(null));
    await t.longPress(find.text('question of a'));
    await t.pumpAndSettle();
    await t.tap(find.text(MessageMenuTexts.fork));
    await t.pump();
    await t.pump();
    await t.pump();
    expect(find.text(MessageMenuTexts.failed), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('hold a message that was not sent: Retry, Copy, Delete', (t) async {
    final r = await _pump(t, turns: [_reply('a', 'Hi')]);
    r.link.offline = true;
    r.link.goOffline();
    final sync = t.element(find.byType(LiveChatBody)).deps.read<ChatSync>(_chat);
    sync.send('while away');
    await t.pumpAndSettle();
    await t.longPress(find.text('while away'));
    await t.pumpAndSettle();
    expect(_menu(t), [MessageMenuTexts.retry, MessageMenuTexts.copy, MessageMenuTexts.delete]);
    await t.tap(find.text(MessageMenuTexts.delete));
    await t.pumpAndSettle();
    expect(find.text('while away'), findsNothing);
    expect(sync.view.sends, isEmpty);
  });

  group('pinned message', () {
    final long = List.generate(30, (i) => 'Paragraph $i.').join('\n\n');

    double pinTop(WidgetTester t) => t.getTopLeft(find.byType(PinnedMessage)).dy;

    testWidgets('it has the colours of the theme, also after a change', (t) async {
      addTearDown(() => PdPaletteRuntime.apply(null));
      const bubble = ValueKey('bubble');
      Future<Color> back() async {
        await t.pumpWidget(MaterialApp(home: PinnedMessage('hi', key: UniqueKey(), bubbleKey: bubble)));
        return ((t.widget(find.byKey(bubble)) as Container).decoration! as BoxDecoration).color!;
      }

      expect((await back()).computeLuminance(), lessThan(.2));
      PdPaletteRuntime.apply(PdPalettes.light);
      expect((await back()).computeLuminance(), greaterThan(.6));
    });

    testWidgets('your last message stays at the top, the next one pushes it out, a tap goes to it', (t) async {
      await _pump(t, turns: [_reply('a', long), _reply('b', long)], size: const Size(400, 600));
      final top = t.getTopLeft(find.byType(CustomScrollView)).dy;
      PinnedMessage pin() => t.widget(find.byType(PinnedMessage));
      expect(PinnedMessage.oneLine(' first\n\nsecond  line '), 'first second line');
      // At the end: the message of the last turn.
      expect(pin().text, 'question of b');
      expect(pinTop(t), top);

      // Up to where that message is on screen: the one before it.
      final p = t.state<ScrollableState>(find.byType(Scrollable).first).position;
      final b = find.byWidgetPredicate((w) => w is TurnBubble && w.text == 'question of b');
      double bubble() => t.getTopLeft(b).dy - top;
      p.jumpTo(p.pixels - 300); // away from the end, which it follows
      await t.pumpAndSettle();
      for (var i = 0; i < 60 && (b.evaluate().isEmpty || bubble() < 200); i++) {
        p.jumpTo(p.pixels - 40);
        await t.pumpAndSettle();
      }
      expect(pin().text, 'question of a');
      expect(pinTop(t), top);
      // Just under the top: pushed out.
      p.jumpTo(p.pixels + bubble() - 20);
      await t.pumpAndSettle();
      expect(pin().text, 'question of a');
      expect(pinTop(t), lessThan(top));

      p.jumpTo(p.maxScrollExtent);
      await t.pumpAndSettle();
      expect(pin().text, 'question of b');
      await t.tap(find.descendant(of: find.byType(PinnedMessage), matching: find.text('question of b')));
      await t.pumpAndSettle();
      expect(bubble(), inInclusiveRange(0, 300));
    });

    testWidgets('nothing is pinned while your message is on screen; commands never are', (t) async {
      await _pump(t, turns: [_reply('a', 'Short')]);
      expect(find.byType(PinnedMessage), findsNothing);
    });
  });

  testWidgets('back online: "Updating…" and the line until the answer; a quick answer shows nothing', (t) async {
    final r = await _pump(t, turns: [_reply('a', 'Hi')]);
    bool line() => find.byType(LinearProgressIndicator).evaluate().isNotEmpty;
    expect(line(), isFalse);
    r.link.goOffline();
    r.link.goOnline();
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(line(), isFalse);
    await t.pump(const Duration(milliseconds: 300));
    expect(line(), isTrue);
    expect(find.text(ChatStatusBar.updating), findsOneWidget);
    r.link.deliver(r.desk.attachReply(r.link.last('ui_attach')!));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    await t.pump();
    expect(line(), isFalse);
    expect(find.text(ChatStatusBar.updating), findsNothing);

    r.link.goOffline();
    r.link.goOnline();
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    r.link.deliver(r.desk.attachReply(r.link.last('ui_attach')!));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(line(), isFalse);
  });

  testWidgets('PdFetching: never stays for good', (t) async {
    await t.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: PdFetching(active: true, builder: (_, on) => Text(on ? 'on' : 'off')),
      ),
    );
    expect(find.text('off'), findsOneWidget);
    await t.pump(PdFetching.delay);
    expect(find.text('on'), findsOneWidget);
    await t.pump(PdFetching.least);
    expect(find.text('on'), findsOneWidget);
    await t.pump(PdFetching.most);
    expect(find.text('off'), findsOneWidget);
  });

}
