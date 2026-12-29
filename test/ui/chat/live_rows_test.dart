// Rows of a live chat (CHAT-2/3/5): tool rows that open (diff, todos, an
// agent's rows, command and output), the workflow card with its phases and
// agents' steps, pictures and their viewer, day dividers, copy.

import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/data/sync/chat_sync.dart' show PictureError;
import 'package:playdown_mobile/data/sync/models.dart';
import 'package:playdown_mobile/ui/chat/chat.dart';

const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

final _now = DateTime(2026, 12, 24, 14);
int _at(DateTime t) => t.millisecondsSinceEpoch;

SyncTurn _turn(int ix, Json json) => SyncTurn(ix: ix, h: 'h$ix-${json.hashCode}', json: json);

ChatView _view(List<Json> turns, {Map<String, ChatSteps> steps = const {}, Map<String, StepsAsk> asks = const {}, bool atTop = true}) =>
    ChatView(
      chat: 'pc/r:r1',
      turns: [for (var i = 0; i < turns.length; i++) _turn(i, turns[i])],
      n: turns.length,
      loaded: true,
      seen: true,
      atTop: atTop,
      connected: true,
      steps: steps,
      stepAsks: asks,
    );

void _size(WidgetTester t) {
  t.view.physicalSize = const Size(420, 1400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

Future<ValueNotifier<ChatView>> _pump(WidgetTester t, ChatView first, ChatUiState ui) async {
  final v = ValueNotifier(first);
  addTearDown(v.dispose);
  await t.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildPdTheme(),
      home: Scaffold(
        body: ValueListenableBuilder<ChatView>(
          valueListenable: v,
          builder: (_, view, _) => LiveChatList(view: view, ui: ui, now: () => _now),
        ),
      ),
    ),
  );
  await t.pump();
  return v;
}

ChatUiState _ui(WidgetTester t) {
  final ui = ChatUiState();
  addTearDown(ui.dispose);
  return ui;
}

Json _reply(List<Json> rows, {int? te}) => {'k': 'r${rows.hashCode}', 'd': true, 'rows': rows, 'te': ?te};

void main() {
  group('tool rows', () {
    testWidgets('an Edit row opens to a coloured diff; a tap closes it again', (t) async {
      _size(t);
      final ui = _ui(t);
      await _pump(
        t,
        _view([
          _reply([
            {
              't': 'tool',
              'n': 'Edit',
              'd': 'lib/app.dart',
              's': 'ok',
              'diff': [
                ['@', '@@ -1,2 +1,2 @@'],
                ['-', 'old line'],
                ['+', 'new line'],
                [' ', 'same'],
                ['+', 'another new line'],
                ['-', 'another old line'],
              ],
            },
          ]),
        ]),
        ui,
      );
      expect(find.text('Edit'), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
      expect(find.byKey(const ValueKey('diff-2-a')), findsNothing, reason: 'closed by default');

      await t.tap(find.text('Edit'));
      await t.pump();
      expect(find.byIcon(Icons.expand_more), findsOneWidget);
      // Several lines of one kind (a real diff) draw without a key clash.
      expect(t.takeException(), isNull);
      expect(find.byKey(const ValueKey('diff-0-h')), findsOneWidget);
      expect(find.byKey(const ValueKey('diff-1-d')), findsOneWidget);
      expect(find.byKey(const ValueKey('diff-2-a')), findsOneWidget);
      expect(find.byKey(const ValueKey('diff-4-a')), findsOneWidget);
      expect(find.byKey(const ValueKey('diff-5-d')), findsOneWidget);
      expect(find.text('+ new line'), findsOneWidget);
      expect(find.text('- old line'), findsOneWidget);

      await t.tap(find.text('Edit'));
      await t.pump();
      expect(find.byKey(const ValueKey('diff-2-a')), findsNothing);
    });

    testWidgets('TodoWrite is open by default; marks ✓ ▸ ○', (t) async {
      _size(t);
      await _pump(
        t,
        _view([
          _reply([
            {
              't': 'tool',
              'n': 'TodoWrite',
              'v': 'Update todos',
              'todos': [
                ['completed', 'Read the code'],
                ['in_progress', 'Write the tests'],
                ['pending', 'Ship it'],
              ],
            },
          ]),
        ]),
        _ui(t),
      );
      expect(find.text('Update todos'), findsOneWidget);
      expect(find.text('Write the tests'), findsOneWidget);
      expect(find.text('✓'), findsOneWidget);
      expect(find.text('▸'), findsOneWidget);
      expect(find.text('○'), findsOneWidget);
    });

    testWidgets('an Agent row holds its own rows; Bash shows \$ cmd and its output; no body no chevron', (t) async {
      _size(t);
      await _pump(
        t,
        _view([
          _reply([
            {
              't': 'tool',
              'n': 'Task',
              'v': 'Agent',
              'd': 'Explore the repo',
              's': 'run',
              'kids': [
                {'t': 'text', 'x': 'Looking around.'},
                {'t': 'tool', 'n': 'Bash', 'd': 'ls', 'cmd': 'ls -la', 'out': 'total 0'},
              ],
            },
            {'t': 'tool', 'n': 'Read', 'd': 'README.md'},
          ]),
        ]),
        _ui(t),
      );
      expect(find.byIcon(Icons.chevron_right), findsOneWidget, reason: 'Read has nothing to open');
      await t.tap(find.text('Agent'));
      await t.pump();
      expect(find.byKey(const ValueKey('tool-kids')), findsOneWidget);
      expect(find.text('Looking around.'), findsOneWidget);
      expect(find.text('Bash'), findsOneWidget);
      await t.tap(find.text('Bash'));
      await t.pump();
      expect(find.text('\$ ls -la'), findsOneWidget);
      expect(find.text('total 0'), findsOneWidget);
    });
  });

  group('workflow card', () {
    Json wfTurn({String st = 'running', List<Json>? agents, int more = 0}) => _reply([
      {
        't': 'tool',
        'n': 'Workflow',
        'id': 'toolu_wf',
        'wf': {
          'st': st,
          'nm': 'review-pr',
          'tid': 'T-9',
          'ph': [
            ['Plan', 'done'],
            ['Implement', 'now'],
            ['Verify', 'pending'],
          ],
          'cur': 1,
          'nx': 'Verify',
          'more': more,
          'tk': 24000,
          'tu': 12,
          'ms': 65000,
          'ag':
              agents ??
              [
                {
                  'aid': 'a1',
                  'l': 'Implementer',
                  'ty': 'Explore',
                  's': 'run',
                  'tc': 9,
                  'tk': 3000,
                  'st': ['Read app.dart', 'Edit app.dart'],
                },
              ],
        },
      },
    ]);

    testWidgets('header, doing line, phases (tap shows the chips), summary', (t) async {
      _size(t);
      await _pump(t, _view([wfTurn(st: 'completed')]), _ui(t));
      expect(find.byKey(const ValueKey('wf-toolu_wf')), findsOneWidget);
      expect(find.text('Workflow'), findsOneWidget);
      expect(find.text('review-pr · T-9'), findsOneWidget);
      expect(find.text('1 agent · 1m · 24k tokens'), findsOneWidget);
      expect(find.textContaining('Phase 2 of 3'), findsOneWidget);
      expect(find.textContaining(' · Implement · next: Verify', findRichText: true), findsOneWidget);
      expect(find.text('Completed · 1 running · 12 tool uses · 24k tokens · 1m'), findsOneWidget);

      expect(find.text('✓ Plan'), findsNothing);
      await t.tap(find.textContaining('Phase 2 of 3', findRichText: true));
      await t.pump();
      expect(find.text('✓ Plan'), findsOneWidget);
      expect(find.text('● Implement'), findsOneWidget);
      expect(find.text('Verify'), findsOneWidget);
    });

    testWidgets('a running agent is open: its steps; "Show all 9 steps" asks, then lists them numbered', (t) async {
      _size(t);
      final ui = _ui(t);
      final asked = <(String, String, int?, bool)>[];
      ui.onLoadSteps = (tool, agent, {int? tc, bool again = false}) => asked.add((tool, agent, tc, again));
      final v = await _pump(t, _view([wfTurn()]), ui);
      expect(find.text('Implementer: Edit app.dart'), findsOneWidget, reason: 'what runs now');
      expect(find.text('Read app.dart'), findsOneWidget);
      expect(find.text('Started in the background · 1 running · 12 tool uses · 24k tokens · 1m'), findsOneWidget);

      await t.tap(find.text('Show all 9 steps'));
      await t.pump();
      expect(asked.first, ('toolu_wf', 'a1', 9, true));
      expect(find.byKey(const ValueKey('steps-toolu_wf:a1')), findsOneWidget);
      expect(find.text('Loading…'), findsOneWidget);
      expect(find.text('Hide steps'), findsOneWidget);

      // Lost: the engine gave up.
      v.value = _view([wfTurn()], asks: {'toolu_wf:a1': StepsAsk(tries: 3, at: _now, failed: true)});
      await t.pump();
      expect(find.text('Could not load the steps. Close the list and open it again.'), findsOneWidget);

      // The answer: the newest steps, numbered from where they start.
      v.value = _view([
        wfTurn(),
      ], steps: {'toolu_wf:a1': const ChatSteps(count: 402, steps: ['s1', 's2'], tc: 9)});
      await t.pump();
      expect(find.text('401.'), findsOneWidget);
      expect(find.text('s2'), findsOneWidget);
      expect(find.text('The oldest 400 steps are left out.'), findsOneWidget);

      await t.tap(find.text('Hide steps'));
      await t.pump();
      expect(find.byKey(const ValueKey('steps-toolu_wf:a1')), findsNothing);
    });

    testWidgets('offline: Show all says Not connected to Playdown; many agents fold', (t) async {
      _size(t);
      final ui = _ui(t)..isOnline = (() => false);
      ui.onLoadSteps = (tool, agent, {int? tc, bool again = false}) => fail('nothing is asked offline');
      final agents = [
        for (var i = 0; i < 6; i++) {'aid': 'a$i', 'l': 'Agent $i', 's': i == 5 ? 'run' : 'ok', 'tc': 4, 'st': ['x$i']},
      ];
      await _pump(t, _view([wfTurn(agents: agents, more: 2)]), ui);
      expect(find.text('Show 3 earlier agents'), findsOneWidget);
      expect(find.text('Agent 0'), findsNothing);
      await t.tap(find.text('Show all 4 steps'));
      await t.pump();
      expect(ui.flash.value, 'Not connected to Playdown');

      await t.tap(find.text('Show 3 earlier agents'));
      await t.pump();
      expect(find.text('Agent 0'), findsOneWidget);
      expect(find.text('2 older agents not shown'), findsOneWidget);
      await t.pump(const Duration(seconds: 4)); // the flash goes away
      expect(ui.flash.value, isNull);
    });
  });

  group('pictures, day dividers, copy', () {
    testWidgets('a picture turn shows its thumbnail; tap opens the viewer; the full picture loads', (t) async {
      _size(t);
      final ui = _ui(t);
      final asks = <(String, int)>[];
      final full = Completer<Uint8List>();
      ui.onLoadPicture = (k, n) {
        asks.add((k, n));
        return full.future;
      };
      await _pump(
        t,
        _view([
          {'k': 'kp', 'd': true, 'u': 'look', 'i': 2, 'ims': ['data:image/png;base64,$_png', ''], 'ts': _at(_now)},
        ]),
        ui,
      );
      expect(find.byKey(const ValueKey('pic-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('pic-1')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('pic-1')), matching: find.byIcon(Icons.image_outlined)), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('pic-0')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      expect(find.byType(PictureViewer), findsOneWidget);
      expect(asks, [('kp', 0)]);
      expect(find.text(PictureTexts.loading), findsOneWidget);
      expect(find.byKey(const ValueKey('thumb')), findsOneWidget);

      full.complete(base64Decode(_png));
      await t.pump();
      await t.pump();
      expect(find.text(PictureTexts.zoom), findsOneWidget);
      expect(find.byKey(const ValueKey('full')), findsOneWidget);

      await t.tap(find.byIcon(Icons.close));
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      expect(find.byType(PictureViewer), findsNothing);
    });

    testWidgets('the viewer: a failed load says so and Try again asks again; offline says not connected', (t) async {
      _size(t);
      var calls = 0;
      await t.pumpWidget(
        MaterialApp(
          theme: buildPdTheme(),
          home: PictureViewer(
            load: () {
              calls++;
              return Future.error(PictureError(calls == 1 ? 'timeout' : 'offline'));
            },
          ),
        ),
      );
      await t.pump();
      expect(find.text(PictureTexts.failed), findsOneWidget);
      await t.tap(find.text(PictureTexts.again));
      await t.pump();
      expect(calls, 2);
      expect(find.text(PictureTexts.offline), findsOneWidget);
    });

    testWidgets('day dividers: Yesterday before the first held turn at the top, Today when the day changes', (t) async {
      _size(t);
      await _pump(
        t,
        _view([
          {'k': 'a', 'd': true, 'u': 'old one', 'ts': _at(DateTime(2026, 12, 23, 9))},
          {'k': 'b', 'd': true, 'u': 'same day', 'ts': _at(DateTime(2026, 12, 23, 10))},
          {'k': 'c', 'd': true, 'u': 'new day', 'ts': _at(DateTime(2026, 12, 24, 8))},
        ]),
        _ui(t),
      );
      expect(find.text('Yesterday'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(find.byKey(const ValueKey('day')), findsNWidgets(2));
      // Order: Yesterday above old one, Today between same day and new day.
      final y = t.getTopLeft(find.text('Yesterday')).dy;
      final o = t.getTopLeft(find.text('old one')).dy;
      final s = t.getTopLeft(find.text('same day')).dy;
      final td = t.getTopLeft(find.text('Today')).dy;
      final n = t.getTopLeft(find.text('new day')).dy;
      expect(y < o && s < td && td < n, isTrue);
    });

    testWidgets('no divider for the first held turn when older turns are not loaded', (t) async {
      _size(t);
      await _pump(
        t,
        _view([
          {'k': 'a', 'd': true, 'u': 'old one', 'ts': _at(DateTime(2026, 12, 20, 9))},
        ], atTop: false),
        _ui(t),
      );
      expect(find.byKey(const ValueKey('day')), findsNothing);
    });

    testWidgets('long-press copies your message and shows ✓ for 1.5 s', (t) async {
      _size(t);
      final copied = <String>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text'] as String);
        return null;
      });
      addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      final ui = _ui(t);
      await _pump(
        t,
        _view([
          {'k': 'a', 'd': true, 'u': 'copy me please', 'ts': _at(_now)},
        ]),
        ui,
      );
      expect(find.byIcon(Icons.check), findsNothing);
      await t.longPress(find.text('copy me please'));
      await t.pump();
      expect(copied, ['copy me please']);
      expect(find.byIcon(Icons.check), findsOneWidget);
      await t.pump(const Duration(milliseconds: 1600));
      expect(find.byIcon(Icons.check), findsNothing);
    });

    testWidgets('a command turn shows /name and the rest', (t) async {
      _size(t);
      await _pump(
        t,
        _view([
          {'k': 'a', 'd': true, 'u': '/review the PR', 'c': 'review', 'ts': _at(_now)},
        ]),
        _ui(t),
      );
      expect(find.textContaining('/review', findRichText: true), findsOneWidget);
      expect(find.textContaining('the PR', findRichText: true), findsOneWidget);
    });
  });
}
