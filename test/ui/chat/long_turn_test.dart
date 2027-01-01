// A turn with many rows (Claude can use 100+ tools in one): only what is on
// screen of it is built, and a new word at its end builds nothing above it.

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/data/cubits.dart';
import 'package:playdown_mobile/data/sync/store.dart';
import 'package:playdown_mobile/ui/chat/chat.dart';
import 'package:playdown_mobile/ui/chat/look.dart';

import '../../data/support.dart';

Json _tool(int i) => {'t': 'tool', 'n': 'Read', 'v': 'Read', 'd': 'src/file_$i.rs', 's': 'ok'};

Json _long(int tools, {String tail = 'word', bool done = false}) => {
  'k': 'k1',
  'd': done,
  'u': 'Do the long thing',
  'rows': [
    for (var i = 0; i < tools; i++) _tool(i),
    {'t': 'text', 'x': tail},
  ],
  if (done) ...{'te': 1766584800000, 'ms': 28000},
};

const _short = <String, dynamic>{
  'k': 'k0',
  'd': true,
  'u': 'First',
  'rows': [
    {'t': 'text', 'x': 'Fine.'},
  ],
};

void _size(WidgetTester t) {
  t.view.physicalSize = const Size(400, 700);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

Future<void> _show(WidgetTester t, ChatView v, [LiveChatController? c]) => t.pumpWidget(
  MaterialApp(theme: buildPdTheme(), home: Scaffold(body: LiveChatList(view: v, controller: c))),
);

/// The engine's views for the window [turns] (JSON as the computer sends it).
({ChatSync sync, void Function(List<Json> turns, String h) push}) _engine() {
  final link = FakeLink();
  final sync = ChatSync(
    link: link,
    store: Future<ChatStore>.error(StateError('no store'))..ignore(),
    computer: 'pc',
    rowId: 'r1',
    clock: FakeClock(),
  );
  unawaited(sync.open());
  return (
    sync: sync,
    push: (turns, h) {
      final wire = [for (final (i, x) in turns.indexed) {...x, 'ix': i, 'h': i == turns.length - 1 ? h : 'h$i'}];
      link.deliver({
        'ev': 'ui',
        'id': 'r1',
        'meta': <String, dynamic>{'busy': true},
        'pending': <dynamic>[],
        'offset': 0,
        'from': 0,
        'n': turns.length,
        'turns': wire,
        'win': [for (final w in wire) [w['ix'], w['h']]],
      });
    },
  );
}

void main() {
  testWidgets('only the end of a long turn is built when the chat opens, and it is at the bottom', (t) async {
    _size(t);
    final e = _engine();
    await t.pump();
    e.push([_short, _long(150)], 'a');
    await _show(t, e.sync.view);
    await t.pump();
    expect(find.text('word'), findsOneWidget);
    expect(find.text('src/file_149.rs'), findsOneWidget);
    expect(find.byType(LiveToolRow).evaluate().length, lessThan(50));
    final p = t.state<ScrollableState>(find.byType(Scrollable).first).position;
    expect(p.pixels, moreOrLessEquals(p.maxScrollExtent, epsilon: .5));
  });

  testWidgets('a new word at the end builds one piece, and no tool card again', (t) async {
    _size(t);
    final e = _engine();
    await t.pump();
    e.push([_short, _long(150)], 'a');
    await _show(t, e.sync.view);
    await t.pump();
    final cards = {for (final x in find.byType(LiveToolRow).evaluate()) x.widget};
    TurnView.builds = 0;
    e.push([_short, _long(150, tail: 'word more')], 'b');
    await _show(t, e.sync.view);
    await t.pump();
    expect(find.text('word more'), findsOneWidget);
    expect(TurnView.builds, 1);
    expect({for (final x in find.byType(LiveToolRow).evaluate()) x.widget}, cards);
  });

  testWidgets('a turn that grows past a piece stays in order and followed', (t) async {
    _size(t);
    final e = _engine();
    await t.pump();
    for (var n = 1; n <= 40; n++) {
      e.push([_short, _long(n, tail: 'tail $n', done: n == 40)], 'g$n');
      await _show(t, e.sync.view);
      await t.pump();
      expect(find.text('tail $n'), findsOneWidget);
      final p = t.state<ScrollableState>(find.byType(Scrollable).first).position;
      expect(p.pixels, moreOrLessEquals(p.maxScrollExtent, epsilon: .5), reason: '$n');
    }
    final ys = <int, double>{
      for (final x in find.byType(LiveToolRow).evaluate())
        int.parse(((x.widget as LiveToolRow).row['d'] as String).replaceAll(RegExp(r'\D'), '')):
            (x.renderObject! as RenderBox).localToGlobal(Offset.zero).dy,
    };
    final order = ys.keys.toList()..sort();
    for (var i = 1; i < order.length; i++) {
      // The same step everywhere: no gap or overlap between two pieces.
      expect(ys[order[i]]! - ys[order[i - 1]]!, moreOrLessEquals(ys[order[1]]! - ys[order[0]]!, epsilon: 1.01));
    }
  });

  testWidgets('going to your message of a long turn lands on it', (t) async {
    _size(t);
    final e = _engine();
    await t.pump();
    e.push([_short, _long(150)], 'a');
    final c = LiveChatController();
    await _show(t, e.sync.view, c);
    await t.pump();
    final go = c.revealTurn(1);
    for (var i = 0; i < 80; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(await go, isTrue);
    expect(t.getTopLeft(find.text('Do the long thing').last).dy, inInclusiveRange(0, 200));
    expect(find.text('src/file_0.rs'), findsOneWidget);
  });

  testWidgets('going to a card glides the last part of the way', (t) async {
    ChatLook.glides = true;
    addTearDown(() => ChatLook.glides = false);
    _size(t);
    final e = _engine();
    await t.pump();
    e.push([_short, _long(150)], 'a');
    final c = LiveChatController();
    await _show(t, e.sync.view, c);
    await t.pump();
    final p = t.state<ScrollableState>(find.byType(Scrollable).first).position;
    var there = false;
    unawaited(c.revealTurn(1, glide: true).then((_) => there = true));
    final steps = <double>[];
    for (var i = 0; i < 120 && !there; i++) {
      final was = p.pixels;
      await t.pump(const Duration(milliseconds: 16));
      if (p.pixels != was) steps.add((p.pixels - was).abs());
    }
    expect(there, isTrue);
    expect(t.getTopLeft(find.text('Do the long thing').last).dy, inInclusiveRange(0, 200));
    expect(steps.where((s) => s < 60).length, greaterThan(8), reason: 'it slows down: $steps');
    expect(find.text('Latest'), findsOneWidget);
  });

  testWidgets('who scrolls during the glide stays where they are', (t) async {
    ChatLook.glides = true;
    addTearDown(() => ChatLook.glides = false);
    _size(t);
    final e = _engine();
    await t.pump();
    e.push([_short, _long(60)], 'a');
    final c = LiveChatController();
    await _show(t, e.sync.view, c);
    await t.pump();
    unawaited(c.revealTurn(1, glide: true));
    final p = t.state<ScrollableState>(find.byType(Scrollable).first).position;
    for (var i = 0; i < 200 && p.activity?.velocity == 0; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
    await t.pump(const Duration(milliseconds: 32));
    p.jumpTo(p.pixels + 90);
    final at = p.pixels;
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(p.pixels, at);
  });
}
