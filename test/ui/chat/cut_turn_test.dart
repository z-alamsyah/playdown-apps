// A very long turn comes in part (companion proto 10): its last rows and a
// line that brings the others. Copying the reply brings them first.

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/di/di.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/data/cubits.dart';
import 'package:playdown_mobile/data/sync/store.dart';
import 'package:playdown_mobile/features/composer/drafts.dart';
import 'package:playdown_mobile/ui/chat/chat.dart';

import '../../data/support.dart';

const _rows = 8, _cut = 5;

class _Rig {
  final link = FakeLink(proto: 10);
  final desk = FakeDesktop('r1', 0);
  final copied = <String>[];

  Json get _whole => desk.stamped(0);
  void answer({bool whole = true}) => link.deliver({
    'ev': 'ui_page',
    'id': 'r1',
    'before': 1,
    'n': 1,
    'from': 0,
    if (whole) 'whole': true,
    'turns': [_whole],
  });
}

Future<_Rig> _pump(WidgetTester t) async {
  t.view.physicalSize = const Size(420, 1000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final r = _Rig();
  r.desk.add({
    'k': 'a',
    'd': true,
    'u': 'the question',
    'rows': [
      for (var i = 0; i < _rows; i++) {'t': 'text', 'x': 'step $i'},
    ],
    'te': 1766584828000,
    'ms': 28000,
  });
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') r.copied.add((call.arguments as Map)['text'] as String);
    return null;
  });
  addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
  final hub = ChatSyncHub(
    store: Future<ChatStore>.error(StateError('no store'))..ignore(),
    linkOf: (_) => r.link,
    clock: FakeClock(),
  );
  addTearDown(hub.dispose);
  await t.pumpWidget(
    AppScope(
      setups: [put<ChatSyncHub>(hub), put<DraftStore>(MemoryDraftStore())],
      child: MaterialApp(
        theme: buildPdTheme(),
        home: const Scaffold(body: LiveChatBody(chat: ChatRef('pc', 'r1'))),
      ),
    ),
  );
  await t.pump();
  final turn = r._whole;
  r.link.deliver({
    'ev': 'ui',
    'id': 'r1',
    'part': true,
    'n': 1,
    'win': r.desk.win,
    'turns': [
      {...turn, 'rows': (turn['rows'] as List).sublist(_cut), 'cut': _cut},
    ],
    'meta': r.desk.meta,
    'pending': <Json>[],
  });
  await t.pumpAndSettle();
  return r;
}

void main() {
  testWidgets('the last rows and a line for the others; a tap brings them', (t) async {
    final r = await _pump(t);
    expect(find.text('step 7'), findsOneWidget);
    expect(find.text('step 4'), findsNothing);
    expect(find.text('the question'), findsOneWidget);
    await t.tap(find.text('Show 5 earlier steps'));
    await t.pump();
    expect(find.text('Loading…'), findsOneWidget);
    expect(r.link.last('ui_page'), allOf(containsPair('before', 1), containsPair('n', 1), containsPair('whole', true)));
    r.answer();
    await t.pumpAndSettle();
    for (var i = 0; i < _rows; i++) {
      expect(find.text('step $i'), findsOneWidget);
    }
    expect(find.byType(EarlierSteps), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('not connected: it says so and stays', (t) async {
    final r = await _pump(t);
    r.link.online = false;
    await t.tap(find.text('Show 5 earlier steps'));
    await t.pump();
    expect(find.text('Not connected.'), findsOneWidget);
    expect(find.text('Show 5 earlier steps'), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
  });

  testWidgets('copying the reply copies all of it', (t) async {
    final r = await _pump(t);
    await t.tap(find.byType(CopyButton).last);
    await t.pump();
    expect(r.copied, isEmpty);
    r.answer();
    await t.pump();
    await t.pump();
    expect(r.copied.single, [for (var i = 0; i < _rows; i++) 'step $i'].join('\n\n'));
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('copying it without a connection copies nothing, and says so', (t) async {
    final r = await _pump(t);
    r.link.online = false;
    await t.tap(find.byType(CopyButton).last);
    await t.pump();
    await t.pump();
    expect(r.copied, isEmpty);
    expect(find.textContaining('Nothing was copied'), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
  });
}
