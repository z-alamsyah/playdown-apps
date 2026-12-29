// Wave 3 verification pass: what the live run found on the tablet and the
// phone terminal.
//
// - The tablet shell lifts the content above the on-screen keyboard (the
//   composer and a terminal prompt were covered: no Scaffold there).
// - A computer that drops off keeps its folder's tabs (and the active one)
//   in the workspace, and that folder stays on the folder bar, so a companion
//   blip does not lose the user's place; the tabs follow the list again when
//   it is back.
// - The phone key row fits the default nine keys (through ^C) on a 411 px
//   wide phone.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/router.dart';
import 'package:playdown_mobile/data/link/link.dart' show LinkState;
import 'package:playdown_mobile/data/models.dart' show WorkspaceTabKind;
import 'package:playdown_mobile/features/sessions/data/sessions.dart';
import 'package:playdown_mobile/features/terminal/ui/key_row.dart';
import 'package:playdown_mobile/ui/chat/chat.dart' show LiveChatBody;
import 'package:playdown_mobile/ui/chrome/chrome.dart';

import '../screens/tablet_b/w2d_support.dart';

Finder _strip() => find.byType(PdTabStrip);

List<String> _tabLabels(WidgetTester t) => [
  for (final tab in t.widget<PdTabStrip>(_strip().first).tabs)
    if (tab.kind != WorkspaceTabKind.add && tab.kind != WorkspaceTabKind.folderLabel) tab.label,
];

String? _activeLabel(WidgetTester t) {
  for (final tab in t.widget<PdTabStrip>(_strip().first).tabs) {
    if (tab.active) return tab.label;
  }
  return null;
}

/// [s] with Office Mac's link down (sessions gone, folders cached).
SessionsSnapshot _officeDown(SessionsSnapshot s) {
  final office = s.computers.first;
  return SessionsSnapshot(computers: [
    ComputerSessions(
      id: office.id,
      name: office.name,
      state: LinkState.down,
      failed: true,
      folders: [
        for (final f in office.folders)
          LiveFolder(key: f.key, name: f.name, path: f.path, computerName: f.computerName, cached: true),
      ],
      foldersCached: true,
    ),
    s.computers.last,
  ]);
}

void main() {
  testWidgets('tablet: the keyboard lifts the content, the composer stays above it', (t) async {
    await pumpTabletApp(t, Routes.tFolderOf('office', officeRoot, session: 'c1'), liveOverrides(twoComputers()));
    final chat = find.byType(LiveChatBody);
    expect(chat, findsOneWidget);
    expect(t.getRect(chat).bottom, closeTo(tabletSize.height, 1));

    t.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(t.view.resetViewInsets);
    await t.pumpAndSettle();
    expect(t.getRect(chat).bottom, closeTo(tabletSize.height - 300, 1));
    // The rail keeps its full height.
    expect(t.getRect(find.byType(PdRail)).bottom, closeTo(tabletSize.height, 1));
  });

  testWidgets('tablet: an outage keeps the tabs and the active tab; the folder stays on the bar', (t) async {
    await pumpTabletApp(t, Routes.tFolderOf('office', officeRoot, session: 'c1'), liveOverrides(twoComputers()));
    expect(_tabLabels(t), ['Terminal 1', 'Fix login', 'build']);
    expect(_activeLabel(t), 'Fix login');

    await setSnapshot(t, _officeDown(twoComputers()));
    expect(_tabLabels(t), ['Terminal 1', 'Fix login', 'build']);
    expect(_activeLabel(t), 'Fix login');
    expect(find.byType(LiveChatBody), findsOneWidget);
    final bar = t.widget<PdFolderBar>(find.byType(PdFolderBar));
    expect(bar.tabs.where((f) => f.folder == 'web' && f.computer == 'Office Mac' && f.active), hasLength(1));

    // Back: the list rules again, the user is still on the chat.
    await setSnapshot(t, twoComputers());
    expect(_tabLabels(t), ['Terminal 1', 'Fix login', 'build']);
    expect(_activeLabel(t), 'Fix login');
  });

  testWidgets('tablet: Playdown closed (link up) still clears the tabs', (t) async {
    await pumpTabletApp(t, Routes.tFolderOf('office', officeRoot, session: 'c1'), liveOverrides(twoComputers()));
    await setSnapshot(t, twoComputers(officePlaydown: false));
    expect(_tabLabels(t), isEmpty);
  });

  testWidgets('phone: the default key row shows every key through ^C on a 411 px screen', (t) async {
    const keys = ['esc', 'tab', 'ctrl', 'alt', '↑', '↓', '←', '→', '^C'];
    t.view.physicalSize = const Size(411, 300);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: TerminalKeyRow(
              keys: keys,
              onKey: (_) {},
              actions: const [TerminalRowAction('paste'), TerminalRowAction('A−'), TerminalRowAction('A+')],
            ),
          ),
        ),
      ),
    );
    final last = find.byWidgetPredicate((w) => w is TerminalKeyButton && w.label == '^C');
    expect(t.getRect(last).right, lessThanOrEqualTo(411));
  });
}
