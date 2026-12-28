// The live chat screen body with the engine behind it (CHAT-1/2/3/5):
// question / plan / permission cards answer the computer, a device that may
// only look gets no buttons, the background pill and its sheet go to the
// card, the status line, agents' steps and full pictures come from the
// computer, the model pill opens the composer unit's sheet, and a composer
// from the composer unit plugs in.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/data/providers.dart';
import 'package:playdown_mobile/data/sync/store.dart';
import 'package:playdown_mobile/features/composer/model_sheet.dart';
import 'package:playdown_mobile/ui/chat/chat.dart';
import 'package:playdown_mobile/ui/chat/status_mark.dart';

import '../../data/support.dart';

const _chat = ChatRef('pc', 'r1');

const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

Future<ChatStore> _noStore() => Future<ChatStore>.error(StateError('no store in this test'))..ignore();

void _size(WidgetTester t, {Size size = const Size(420, 1000)}) {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

Future<void> _frames(WidgetTester t, [int n = 3]) async {
  for (var i = 0; i < n; i++) {
    await t.pump();
  }
}

class _Rig {
  _Rig(this.link, this.clock, this.desk, this.hub);
  final FakeLink link;
  final FakeClock clock;
  final FakeDesktop desk;
  final ChatSyncHub hub;

  /// The computer sends the chat as it is now.
  void update({Json? meta, List<Json> pending = const []}) => link.deliver(desk.ui(fromIx: desk.offset, meta: meta, pending: pending));
}

Future<_Rig> _pump(
  WidgetTester t, {
  FakeLink? link,
  int turns = 4,
  List<Json> extraTurns = const [],
  List<Override> overrides = const [],
}) async {
  final l = link ?? FakeLink();
  final clock = FakeClock();
  final desk = FakeDesktop('r1', turns);
  extraTurns.forEach(desk.add);
  final hub = ChatSyncHub(store: _noStore(), linkOf: (_) => l, clock: clock);
  addTearDown(hub.dispose);
  await t.pumpWidget(
    ProviderScope(
      overrides: [chatSyncHubProvider.overrideWithValue(hub), ...overrides],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildPdTheme(),
        home: const Scaffold(body: LiveChatBody(chat: _chat)),
      ),
    ),
  );
  await t.pump();
  l.deliver(desk.attachReply(l.last('ui_attach')!));
  await _frames(t);
  return _Rig(l, clock, desk, hub);
}

Json _questions() => {
  'r': 'req-q',
  'n': 'AskUserQuestion',
  'q': [
    {
      'q': 'Which database?',
      'h': 'Storage',
      'o': [
        {'l': 'Postgres', 'd': 'Relational, strict'},
        {'l': 'Mongo', 'd': 'Documents'},
      ],
    },
    {
      'q': 'Which tests?',
      'm': true,
      'o': [
        {'l': 'Unit'},
        {'l': 'E2E'},
      ],
    },
  ],
};

void main() {
  group('pending cards', () {
    testWidgets('multi-question: both questions show; Submit only once each has a pick; answers joined', (t) async {
      _size(t);
      final r = await _pump(t);
      r.update(pending: [_questions()]);
      await _frames(t);

      expect(find.text(PendingTexts.question), findsOneWidget);
      expect(find.text('Which database?'), findsOneWidget);
      expect(find.text('Which tests?'), findsOneWidget);
      expect(find.text('STORAGE'), findsOneWidget);
      expect(find.text('Relational, strict'), findsOneWidget);

      await t.tap(find.text(PendingTexts.submit));
      await t.pump();
      expect(r.link.ops('ui_allow'), isEmpty, reason: 'not every question has a pick');

      await t.tap(find.text('Mongo'));
      await t.tap(find.text('Postgres')); // one pick: replaces
      await t.tap(find.text('Unit'));
      await t.tap(find.text('E2E')); // several picks
      await t.pump();
      await t.tap(find.text(PendingTexts.submit));
      await t.pump();
      final op = r.link.last('ui_allow')!;
      expect(op['req'], 'req-q');
      expect(op['id'], 'r1');
      expect(op['answers'], {'Which database?': 'Postgres', 'Which tests?': 'Unit, E2E'});
    });

    testWidgets('Skip answers No', (t) async {
      _size(t);
      final r = await _pump(t);
      r.update(pending: [_questions()]);
      await _frames(t);
      await t.tap(find.text(PendingTexts.skip));
      await t.pump();
      expect(r.link.last('ui_deny'), {'op': 'ui_deny', 'req': 'req-q', 'id': 'r1'});
    });

    testWidgets('plan: auto-accept sends acceptEdits, ask sends default, No keeps planning', (t) async {
      _size(t);
      final r = await _pump(t);
      r.update(pending: [
        {'r': 'req-p', 'n': 'ExitPlanMode', 'plan': '# The plan\n\n1. Do it'},
      ]);
      await _frames(t);
      expect(find.text(PendingTexts.planTitle), findsOneWidget);
      expect(find.text('The plan'), findsOneWidget);
      await t.tap(find.text(PendingTexts.planAuto));
      await t.tap(find.text(PendingTexts.planAsk));
      await t.tap(find.text(PendingTexts.planNo));
      await t.pump();
      expect([for (final o in r.link.ops('ui_allow')) o['mode']], ['acceptEdits', 'default']);
      expect(r.link.last('ui_deny')!['req'], 'req-p');
    });

    testWidgets('permission: command shown; Yes / Yes, always / No with the reason', (t) async {
      _size(t);
      final r = await _pump(t);
      r.update(pending: [
        {'r': 'req-b', 'n': 'Bash', 'cmd': 'git push', 'always': "don't ask again for git commands"},
      ]);
      await _frames(t);
      expect(find.text('Allow Bash?'), findsOneWidget);
      expect(find.text('\$ git push'), findsOneWidget);

      await t.tap(find.text(PendingTexts.yes));
      await t.tap(find.text("Yes, don't ask again for git commands"));
      await t.pump();
      expect(r.link.ops('ui_allow')[0], {'op': 'ui_allow', 'req': 'req-b', 'id': 'r1'});
      expect(r.link.ops('ui_allow')[1]['always'], isTrue);

      await t.enterText(find.byKey(const ValueKey('reason-req-b')), '  not on main  ');
      // The focused field is brought on screen (a scroll animation); taps wait for it.
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 500));
      }
      await t.tap(find.text(PendingTexts.no));
      await t.pump();
      expect(r.link.last('ui_deny')!['message'], 'not on main');
    });

    testWidgets('a device that may only look: the cards, no buttons, the desktop note', (t) async {
      _size(t);
      final r = await _pump(t, link: FakeLink(viewOnly: true));
      r.update(pending: [
        _questions(),
        {'r': 'req-b', 'n': 'Bash', 'cmd': 'ls'},
      ]);
      await _frames(t);
      expect(find.text('Which database?'), findsOneWidget);
      expect(find.text('Allow Bash?'), findsOneWidget);
      expect(find.text(PendingTexts.submit), findsNothing);
      expect(find.text(PendingTexts.yes), findsNothing);
      expect(find.byKey(const ValueKey('reason-req-b')), findsNothing);
      expect(find.text(PendingTexts.viewOnly), findsNWidgets(2));
      await t.tap(find.text('Mongo'));
      await t.pump();
      expect(r.link.ops('ui_allow'), isEmpty);
    });

    testWidgets('an answered request goes away with its card', (t) async {
      _size(t);
      final r = await _pump(t);
      r.update(pending: [
        {'r': 'req-b', 'n': 'Bash', 'cmd': 'ls'},
      ]);
      await _frames(t);
      expect(find.text('Allow Bash?'), findsOneWidget);
      r.update();
      await _frames(t);
      expect(find.text('Allow Bash?'), findsNothing);
    });
  });

  group('status, error, background', () {
    testWidgets('status line: Working… while busy, then folder · tokens · cost; meta.err shows', (t) async {
      _size(t);
      final r = await _pump(t);
      r.update(meta: {...r.desk.meta, 'busy': true});
      await _frames(t);
      expect(find.text('Working…'), findsOneWidget);
      ChatStatusKind mark() => t.widget<ChatStatusMark>(find.byType(ChatStatusMark)).kind;
      expect(mark(), ChatStatusKind.working);
      r.update(
        meta: {...r.desk.meta, 'busy': true},
        pending: [
          {'r': 'req-b', 'n': 'Bash', 'cmd': 'ls'},
        ],
      );
      await _frames(t);
      expect(find.text('Waiting for your answer'), findsOneWidget);
      expect(mark(), ChatStatusKind.asking);
      r.update(meta: {...r.desk.meta, 'cwd': '/Users/me/shop', 'tok': 12345, 'cost': 0.42, 'err': 'Claude stopped: out of credit'});
      await _frames(t);
      expect(find.byKey(const ValueKey('chat-status')), findsOneWidget);
      expect(mark(), ChatStatusKind.idle);
      expect(find.text('shop · 12.3k tokens · \$0.42'), findsOneWidget);
      expect(find.text('Claude stopped: out of credit'), findsOneWidget);
    });

    testWidgets('background pill → sheet → a row scrolls to its card; the sheet closes when nothing runs', (t) async {
      _size(t, size: const Size(420, 700));
      final r = await _pump(
        t,
        turns: 0,
        extraTurns: [
          {
            'k': 'kbg',
            'd': true,
            'rows': [
              {'t': 'tool', 'n': 'Task', 'v': 'Agent', 'd': 'Explore the repo', 'id': 'toolu_bg', 's': 'run', 'bg': 'background'},
            ],
          },
          for (var i = 0; i < 30; i++) {'k': 'f$i', 'd': true, 'u': 'filler message $i', 'rows': <Json>[]},
        ],
      );
      final meta = {
        ...r.desk.meta,
        'bg': [
          {'id': 'toolu_bg', 'k': 'agent', 'nm': 'Explore the repo', 'ty': 'Explore', 'ln': 'reading', 'el': 65000},
          {'id': 'toolu_cmd', 'k': 'cmd', 'nm': 'pnpm dev', 'el': 5000},
        ],
      };
      r.update(meta: meta);
      await _frames(t);
      expect(find.text('1 agent running · 1 command'), findsOneWidget);
      expect(find.text('Explore the repo'), findsNothing, reason: 'the card is far above');

      await t.tap(find.text('1 agent running · 1 command'));
      await t.pumpAndSettle();
      expect(find.text(BackgroundSheet.title), findsOneWidget);
      expect(find.text('pnpm dev'), findsOneWidget);
      expect(find.text('command'), findsOneWidget);
      expect(find.text('1m'), findsOneWidget);

      await t.tap(find.text('Explore · reading'));
      for (var i = 0; i < 80; i++) {
        await t.pump(const Duration(milliseconds: 16));
      }
      expect(find.text(BackgroundSheet.title), findsNothing);
      expect(find.text('Explore the repo'), findsOneWidget, reason: 'scrolled to the card');
      // On screen near the top, not just built in the cache above or below it.
      final y = t.getTopLeft(find.text('Explore the repo')).dy;
      expect(y, inInclusiveRange(0, 300), reason: 'the card is near the top of the list (y=$y)');

      // Open again; nothing runs any more → the sheet closes itself.
      await t.tap(find.text('1 agent running · 1 command'));
      await t.pumpAndSettle();
      expect(find.text(BackgroundSheet.title), findsOneWidget);
      r.update(meta: r.desk.meta);
      await t.pumpAndSettle();
      expect(find.text(BackgroundSheet.title), findsNothing);
      expect(find.text('1 agent running · 1 command'), findsNothing);
    });
  });

  group('from the computer', () {
    testWidgets('workflow: Show all steps sends ui_steps; the answer lists them', (t) async {
      _size(t, size: const Size(420, 1400));
      final r = await _pump(
        t,
        turns: 0,
        extraTurns: [
          {
            'k': 'kwf',
            'd': true,
            'rows': [
              {
                't': 'tool',
                'n': 'Workflow',
                'id': 'toolu_wf',
                'wf': {
                  'st': 'completed',
                  'nm': 'review',
                  'ag': [
                    {'aid': 'a1', 'l': 'Checker', 's': 'ok', 'tc': 7, 'st': ['Read x']},
                  ],
                },
              },
            ],
          },
        ],
      );
      await t.tap(find.text('Checker'));
      await t.pump();
      await t.tap(find.text('Show all 7 steps'));
      await _frames(t);
      final ask = r.link.last('ui_steps')!;
      expect(ask, {'op': 'ui_steps', 'id': 'r1', 'tool': 'toolu_wf', 'agent': 'a1'});
      expect(find.text('Loading…'), findsOneWidget);

      r.link.deliver({
        'ev': 'ui_steps',
        'id': 'r1',
        'tool': 'toolu_wf',
        'agent': 'a1',
        'count': 3,
        'steps': ['Read a', 'Edit b', 'Run tests'],
      });
      await _frames(t);
      expect(find.text('Run tests'), findsOneWidget);
      expect(find.text('3.'), findsOneWidget);
    });

    testWidgets('picture: the viewer asks ui_pic; no answer in 10 s → error, Try again asks again', (t) async {
      _size(t);
      final r = await _pump(
        t,
        turns: 0,
        extraTurns: [
          {'k': 'kpic', 'd': true, 'u': 'see', 'i': 1, 'ims': ['data:image/png;base64,$_png'], 'rows': <Json>[]},
        ],
      );
      await t.tap(find.byKey(const ValueKey('pic-0')));
      await _frames(t);
      expect(find.byType(PictureViewer), findsOneWidget);
      expect(r.link.last('ui_pic'), {'op': 'ui_pic', 'id': 'r1', 'k': 'kpic', 'n': 0});

      r.clock.advance(const Duration(seconds: 5));
      expect(r.link.ops('ui_pic').length, 2, reason: 'asked once more at 5 s');
      r.clock.advance(const Duration(seconds: 5));
      await _frames(t);
      expect(find.text(PictureTexts.failed), findsOneWidget);

      await t.tap(find.text(PictureTexts.again));
      await _frames(t);
      expect(r.link.ops('ui_pic').length, 3);
      r.link.deliver({'ev': 'ui_pic', 'id': 'r1', 'k': 'kpic', 'n': 0, 'mime': 'image/png', 'data': _png});
      await _frames(t);
      expect(find.text(PictureTexts.zoom), findsOneWidget);
    });
  });

  group('composer hooks', () {
    testWidgets('the model pill opens the composer unit\'s Model sheet', (t) async {
      _size(t);
      final r = await _pump(t);
      r.update(meta: {...r.desk.meta, 'modelName': 'Opus 4.5'});
      await _frames(t);
      await t.tap(find.text('Opus 4.5'));
      await _frames(t, 6);
      expect(find.byType(LiveModelSheet), findsOneWidget);
    });

    testWidgets('a composer from liveComposerBuilderProvider gets the chat and sends through it', (t) async {
      _size(t);
      LiveComposerInput? got;
      final r = await _pump(
        t,
        overrides: [
          liveComposerBuilderProvider.overrideWithValue((context, input) {
            got = input;
            return Text('custom composer · ${input.modelLabel}');
          }),
        ],
      );
      expect(find.text('custom composer · Model'), findsOneWidget);
      expect(got!.chat, _chat);
      expect(got!.enabled, isTrue);
      expect(got!.send('hello there'), isTrue);
      await _frames(t);
      expect(r.link.last('ui_send')!['text'], 'hello there');
      expect(find.text('hello there'), findsOneWidget, reason: 'the bubble shows at once');
      got!.onStop();
      expect(r.link.last('ui_interrupt'), isNotNull);
    });

    testWidgets('slash commands from the computer reach chatCommandsProvider', (t) async {
      _size(t);
      final r = await _pump(t);
      final ui = r.desk.ui(fromIx: r.desk.offset);
      r.link.deliver({
        ...ui,
        'cmds': [
          ['/review', 'Review a PR'],
          ['compact', ''],
        ],
      });
      await _frames(t);
      final container = ProviderScope.containerOf(t.element(find.byType(LiveChatBody)));
      expect(container.read(chatCommandsProvider(_chat)), [
        const SlashCommand('review', 'Review a PR'),
        const SlashCommand('compact'),
      ]);
      expect(container.read(chatMetaProvider(_chat))?['mode'], 'default');
    });
  });
}
