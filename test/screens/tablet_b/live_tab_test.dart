// The tablet workspace with a live chat tab (chat sync v2) shows the
// engine's turns through LiveChatBody.
// Owner: tablet_b screen builder.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/di/di.dart';
import 'package:playdown_mobile/data/cubits.dart';
import 'package:playdown_mobile/data/sync/chat_sync.dart';
import 'package:playdown_mobile/data/sync/store.dart';
import 'package:playdown_mobile/screens/tablet_b/mock_extra.dart';
import 'package:playdown_mobile/screens/tablet_b/t3.dart';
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

  testWidgets('T3 with a live tab shows the live chat', (t) async {
    await pump(t, T3Screen(folderId: 'live', liveTabs: [WsTab.live(chat, 'Claude')]), const Size(1180, 720));
    expect(find.byType(LiveChatBody), findsOneWidget);
    expect(find.text('message 18'), findsOneWidget);
    expect(find.text('Claude'), findsWidgets); // the tab
  });
}
