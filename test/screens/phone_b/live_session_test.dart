// P4 with a live chat (chat sync v2) shows the engine's turns through
// LiveChatBody under the session app bar.
// Owner: phone_b screen builder.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/di/di.dart';
import 'package:playdown_mobile/data/cubits.dart';
import 'package:playdown_mobile/data/sync/chat_sync.dart';
import 'package:playdown_mobile/data/sync/store.dart';
import 'package:playdown_mobile/screens/phone_b/p4.dart';
import 'package:playdown_mobile/ui/chat/chat.dart';

import '../../data/support.dart';
import '../../support/golden.dart';

Future<ChatStore> _noStore() => Future<ChatStore>.error(StateError('no store in this test'))..ignore();

void main() {
  const chat = ChatRef('pc', 'r1');

  Future<FakeLink> pump(WidgetTester t, Widget screen, Size size) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final link = FakeLink();
    final hub = ChatSyncHub(store: _noStore(), linkOf: (_) => link, clock: FakeClock());
    addTearDown(hub.dispose);
    await t.pumpWidget(pdTestApp(screen, overrides: [put<ChatSyncHub>(hub)]));
    await t.pump();
    final desk = FakeDesktop('r1', 20, sid: 'sess-1');
    link.deliver(desk.attachReply(link.last('ui_attach')!));
    await t.pump();
    await t.pump();
    return link;
  }

  testWidgets('P4 with a live chat shows it under the app bar', (t) async {
    final link = await pump(t, const P4Screen(chat: chat, title: 'Claude'), const Size(360, 760));
    expect(find.byType(LiveChatBody), findsOneWidget);
    expect(find.text('message 18'), findsOneWidget);
    expect(find.text('Claude'), findsOneWidget);
    expect(link.last('ui_attach')!['v'], 2);
  });
}
