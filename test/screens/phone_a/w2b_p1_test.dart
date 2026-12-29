// P1 with live-like data through a fake sessions port (SESS-2, SESS-3,
// SESS-4): sections and counts across two computers, where lines, previews,
// Allow / Deny rules (simple request, chat, online, full access), the
// answered hold, card taps, search, the filter sheet and chips (saved in
// the prefs), the nav badge, the Playdown-closed note and view-only hiding.
//
// Owner: W2-B (phone home + new session).

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/icons.dart';
import 'package:playdown_mobile/app/shell/phone_shell.dart';
import 'package:playdown_mobile/data/models.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/sessions/ui/phone/home_filter.dart';
import 'package:playdown_mobile/features/sessions/ui/phone/home_models.dart';
import 'package:playdown_mobile/screens/phone_a/p1.dart';
import 'package:playdown_mobile/ui/chrome/chrome.dart';

import 'w2b_support.dart';

void main() {
  testWidgets('sections and counts across two computers; where lines; previews', (tester) async {
    await pumpHome(tester, data: twoComputers(), port: FakePort());
    expect(find.text('Needs you'), findsOneWidget);
    expect(find.text('Working'), findsOneWidget);
    expect(find.text('Idle'), findsOneWidget);
    expect(whereLine('Office Mac · main'), findsNWidgets(2)); // c1, c2 (t1 is in collapsed Idle)
    expect(whereLine('Studio · site'), findsNWidgets(2));
    expect(whereLine('Office Mac · win-1'), findsOneWidget);
    // Previews from the pending request and the workflow.
    expect(find.byWidgetPredicate((w) => w is PdPreviewText && w.text == 'Allow Bash: `pnpm test`?'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is PdPreviewText && w.text == 'Asks: "Ship it?"'), findsOneWidget);
    expect(
      find.byWidgetPredicate((w) => w is PdPreviewText && w.text == 'Workflow dg-wave · phase 3 of 7 · 1h 2m' && w.muted),
      findsOneWidget,
    );
    expect(find.byType(PdProgressBar), findsOneWidget);
    // Nav badge = needs-you on every computer.
    expect(tester.widget<PhoneShell>(find.byType(PhoneShell)).sessionsBadge, 2);
    // Idle collapsed until Show.
    expect(find.text('Terminal 1'), findsNothing);
    await tester.tap(find.text('Show'));
    await tester.pumpAndSettle();
    expect(find.text('Terminal 1'), findsOneWidget);
  });

  testWidgets('Allow / Deny only on a simple request of a chat', (tester) async {
    await pumpHome(tester, data: twoComputers(), port: FakePort());
    // c1 (simple Bash request) has the buttons; c3 (a question) has not.
    expect(find.text('Allow'), findsOneWidget);
    expect(find.text('Deny'), findsOneWidget);
  });

  testWidgets('Allow sends ui_allow with the request id and hides the card', (tester) async {
    final port = FakePort();
    var now = DateTime(2026, 12, 25, 14);
    final data = twoComputers();
    await pumpHome(tester, data: data, port: port, clock: () => now);
    await tester.tap(find.text('Allow'));
    await tester.pumpAndSettle();
    expect(port.calls, contains('allow office c1 p1'));
    expect(find.text('Fix login'), findsNothing);
    expect(find.text('Needs you'), findsOneWidget); // c3 still there

    // The computer has not confirmed after the hold: the card comes back.
    now = now.add(answeredHold);
    bumpData(tester);
    await tester.pumpAndSettle();
    expect(find.text('Fix login'), findsOneWidget);
  });

  testWidgets('a new request on the same session shows the card again at once', (tester) async {
    final port = FakePort();
    final data = twoComputers();
    await pumpHome(tester, data: data, port: port);
    await tester.tap(find.text('Deny'));
    await tester.pumpAndSettle();
    expect(port.calls, contains('deny office c1 p1'));
    expect(find.text('Fix login'), findsNothing);
    data.sessions = [
      for (final s in data.sessions)
        if (s.id == 'c1')
          HomeSession(
            computerId: s.computerId,
            id: s.id,
            title: s.title,
            kind: s.kind,
            status: s.status,
            chat: true,
            root: s.root,
            pending: const PendingAsk(req: 'p2', tool: 'Edit', detail: 'a.ts'),
          )
        else
          s,
    ];
    bumpData(tester);
    await tester.pumpAndSettle();
    expect(find.text('Fix login'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is PdPreviewText && w.text == 'Allow Edit: `a.ts`?'), findsOneWidget);
  });

  testWidgets('no Allow / Deny when the computer is view-only or offline', (tester) async {
    for (final c in const [
      HomeComputer(id: officeId, name: 'Office Mac', online: true, viewOnly: true),
      HomeComputer(id: officeId, name: 'Office Mac', online: false),
    ]) {
      final data = twoComputers()..computers = [c, twoComputers().computers[1]];
      await pumpHome(tester, data: data, port: FakePort());
      expect(find.text('Fix login'), findsOneWidget);
      expect(find.text('Allow'), findsNothing);
    }
  });

  testWidgets('a card opens its session on its computer (P4 route identity)', (tester) async {
    final log = await pumpHome(tester, data: twoComputers(), port: FakePort());
    await tester.tap(find.text('Release'));
    await tester.pumpAndSettle();
    expect(log.pushed.last, '/session/studio/c3');
    expect(find.text('SESSION studio c3'), findsOneWidget);
  });

  testWidgets('search finds by name, folder and computer', (tester) async {
    await pumpHome(tester, data: twoComputers(), port: FakePort());
    await tester.enterText(find.byType(TextField), 'build');
    await tester.pumpAndSettle();
    expect(find.text('Wave build'), findsOneWidget);
    expect(find.text('build'), findsWidgets);
    expect(find.text('Fix login'), findsNothing);
    expect(find.text('Release'), findsNothing);
    await tester.enterText(find.byType(TextField), 'studio');
    await tester.pumpAndSettle();
    expect(find.text('Release'), findsOneWidget);
    expect(find.text('Wave build'), findsNothing);
    await tester.enterText(find.byType(TextField), 'nothing here');
    await tester.pumpAndSettle();
    expect(find.text('No sessions match.'), findsOneWidget);
  });

  testWidgets('filter to one computer; the chip removes it; the filter is saved', (tester) async {
    final prefs = MemoryPrefsStore();
    await pumpHome(tester, data: twoComputers(), port: FakePort(), prefs: prefs);
    await tester.tap(find.text('Filter'));
    await tester.pumpAndSettle();
    // Live data: nothing picked, Needs you + Working ticked → 5 sessions.
    expect(find.text('Show 5 sessions'), findsOneWidget);
    await tester.tap(inSheet('Studio'));
    await tester.pumpAndSettle();
    expect(find.text('Show 2 sessions'), findsOneWidget);
    await tester.tap(find.text('Show 2 sessions'));
    await tester.pumpAndSettle();
    expect(find.text('Filter · 1'), findsOneWidget);
    expect(find.text('Release'), findsOneWidget);
    expect(find.text('Fix login'), findsNothing);
    await prefs.flush();
    expect(prefs.get(homeFilterKey)?.computers, {studioId});

    // ✕ on the "Studio" chip.
    await tester.tap(find.byType(PdCloseGlyph));
    await tester.pumpAndSettle();
    expect(find.text('Filter'), findsOneWidget);
    expect(find.text('Fix login'), findsOneWidget);
  });

  testWidgets('filter sheet: folders nested, offline computer dimmed with its cached folders', (tester) async {
    final data = twoComputers()
      ..computers = [
        twoComputers().computers[0],
        const HomeComputer(id: studioId, name: 'Studio'),
      ];
    await pumpHome(tester, data: data, port: FakePort());
    await tester.tap(find.text('Filter'));
    await tester.pumpAndSettle();
    expect(find.text('offline'), findsOneWidget);
    // Office (first) is expanded: its folders with paths and counts.
    expect(find.text('~/proj/main · 3'), findsOneWidget);
    expect(find.text('~/old · 0'), findsOneWidget);
    // Expand Studio: its last known folder.
    final studioRow = find.ancestor(of: inSheet('Studio'), matching: find.byType(PdCheckRow));
    await tester.tap(find.descendant(of: studioRow, matching: find.byIcon(PdIcons.right)));
    await tester.pumpAndSettle();
    expect(inSheet('site'), findsOneWidget);
    await tester.tap(inSheet('site'));
    await tester.pumpAndSettle();
    expect(find.text('Show 2 sessions'), findsOneWidget);
    // Reset: every status, nothing picked.
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(find.text('Show 6 sessions'), findsOneWidget);
  });

  testWidgets('ticking Idle in the filter opens the Idle section', (tester) async {
    await pumpHome(tester, data: twoComputers(), port: FakePort());
    await tester.tap(find.text('Filter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Idle').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show 6 sessions'));
    await tester.pumpAndSettle();
    expect(find.text('Terminal 1'), findsOneWidget);
    expect(find.text('Hide'), findsOneWidget);
  });

  testWidgets('card time from since; Playdown closed note; empty state', (tester) async {
    final now = DateTime(2026, 12, 25, 14, 10);
    final data = twoComputers()
      ..computers = [
        twoComputers().computers[0],
        const HomeComputer(id: studioId, name: 'Studio', online: true, playdownClosed: true),
      ]
      ..sessions = [
        HomeSession(
          computerId: officeId,
          id: 't2',
          title: 'build',
          kind: SessionKind.terminal,
          status: SessionStatus.working,
          root: '/Users/me/proj/win-1',
          since: now.subtract(const Duration(minutes: 2)),
        ),
      ];
    await pumpHome(tester, data: data, port: FakePort(), clock: () => now);
    expect(find.text('2m'), findsOneWidget);
    expect(find.text('Playdown is closed on Studio.'), findsOneWidget);
    expect(tester.widget<PhoneShell>(find.byType(PhoneShell)).sessionsBadge, isNull);

    data.sessions = const [];
    bumpData(tester);
    await tester.pumpAndSettle();
    expect(find.text('No sessions.'), findsOneWidget);
  });

  testWidgets('every computer view-only: no New session FAB', (tester) async {
    final data = twoComputers()
      ..computers = const [
        HomeComputer(id: officeId, name: 'Office Mac', online: true, viewOnly: true),
        HomeComputer(id: studioId, name: 'Studio', online: true, viewOnly: true),
      ];
    await pumpHome(tester, data: data, port: FakePort());
    expect(find.byType(PdFab), findsNothing);
    expect(find.byType(P1Screen), findsOneWidget);
  });
}
