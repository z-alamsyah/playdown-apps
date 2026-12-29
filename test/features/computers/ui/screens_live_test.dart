// P6, P7 and T5 on live data (fake store + fake links): status lines,
// counts, Retry, Removed, ⋮ actions, Open another folder, view-only hiding.
// Owner: W1-D.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/di/di.dart';
import 'package:playdown_mobile/app/router.dart' show Routes;
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/features/computers/data/computer_color.dart';
import 'package:playdown_mobile/features/computers/data/computer.dart';
import 'package:playdown_mobile/features/computers/ui/computer_view.dart' show ComputerTexts;
import 'package:playdown_mobile/screens/phone_c/p6.dart';
import 'package:playdown_mobile/screens/phone_c/p7.dart';
import 'package:playdown_mobile/screens/tablet_a/t5.dart';
import 'package:playdown_mobile/ui/chrome/chrome.dart';

import 'support.dart';

void main() {
  late FakeStore store;
  late FakeLinks links;
  late List<(String, String)> unpaired;

  final today = DateTime.now();
  final at1310 = DateTime(today.year, today.month, today.day, 13, 10);

  setUp(() {
    unpaired = [];
    store = FakeStore(
      [
        saved(),
        saved(
          id: 'mini',
          name: 'Mac mini',
          access: 'view',
          lastOnline: at1310,
          addrs: const [SavedAddr(addr: '10.0.2.2:7499', kind: 'lan')],
        ),
      ],
      {'mb': 'tok-mb', 'mini': 'tok-mini'},
    );
    links = FakeLinks()
      ..set(
        'mb',
        up(
          sessions: [
            {'id': 's1', 'label': 'zsh', 'status': 'blocked', 'ws': 'win-1'},
            {'id': 's2', 'label': 'Build', 'status': 'working', 'kind': 'claude-ui', 'ws': 'win-1'},
          ],
          workspaces: [ws('win-1', '/Users/me/work/web-app', sessions: 2, blocked: 1)],
        ),
      )
      ..set('mini', const LinkStatus(state: LinkState.down, error: 'refused'));
  });

  List<Setup> overrides() => liveOverrides(
    store,
    links,
    unpair: (c, t) async {
      unpaired.add((c.id, t));
      return true;
    },
  );

  group('P6', () {
    Future<void> pump(WidgetTester tester) => pumpRouter(
      tester,
      testRouter('/computers', {'/computers': (_) => const P6Screen()}),
      overrides: [...overrides()],
    );

    testWidgets('live cards: status, counts, offline dim + Retry', (tester) async {
      await pump(tester);
      expect(find.text('MacBook Kerja'), findsOneWidget);
      expect(find.text('Connected · Tailscale · Full access'), findsOneWidget);
      expect(find.text('2 sessions · 1 needs you · 1 project'), findsOneWidget);
      expect(find.text('Offline since 13:10 · View only'), findsOneWidget);
      expect(find.text('CPU '), findsNothing, reason: 'meters arrive in wave 5');
      await tester.tap(find.text('Retry'));
      expect(links.retried, ['mini']);
    });

    testWidgets('reconnect: the card updates without a rebuild from outside', (tester) async {
      await pump(tester);
      links.set('mini', up(addr: '10.0.2.2:7499', kind: 'lan', viewOnly: true));
      await tester.pumpAndSettle();
      expect(find.text('Wi-Fi, not encrypted · View only'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
    });

    testWidgets('removed: dialog once, card says Removed with Forget', (tester) async {
      await pump(tester);
      links.set('mini', const LinkStatus(state: LinkState.refused, error: 'revoked'));
      await tester.pumpAndSettle();
      expect(find.text('Removed from Mac mini'), findsOneWidget);
      expect(
        find.text('That computer no longer lists this device. Pair again from Settings ▸ Devices ▸ Pair a device.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Back to computers'));
      await tester.pumpAndSettle();
      expect(find.text('Removed from Mac mini'), findsNothing);
      expect(find.text('Removed'), findsOneWidget);
      await tester.tap(find.text('Forget'));
      await tester.pumpAndSettle();
      expect(find.text('Forget this computer?'), findsOneWidget);
      await tester.tap(find.text('Forget').last);
      await tester.pumpAndSettle();
      expect(store.forgotten, ['mini']);
      expect(find.text('Mac mini'), findsNothing);
    });

    testWidgets('no computers: how to pair; FAB opens /pair', (tester) async {
      store = FakeStore();
      await pump(tester);
      expect(find.text('No computers yet'), findsOneWidget);
      await tester.tap(find.text('Add computer'));
      await tester.pumpAndSettle();
      expect(find.text('at /pair'), findsOneWidget);
    });
  });

  group('P7', () {
    Future<void> pump(WidgetTester tester, String id) => pumpRouter(
      tester,
      testRouter('/computers/$id', {'/computers/:cid': (s) => P7Screen(computerId: s.pathParameters['cid']!)}),
      overrides: [...overrides()],
    );

    testWidgets('header and Projects from workspaces; Open another folder → workspace_open', (tester) async {
      await pump(tester, 'mb');
      expect(find.text('MacBook Kerja'), findsOneWidget);
      expect(find.text('Connected · Tailscale · Full access'), findsOneWidget);
      expect(find.text('web-app'), findsOneWidget);
      expect(find.text('~/work/web-app'), findsOneWidget);
      expect(find.text('2 sessions · 1 needs you'), findsOneWidget);
      expect(find.text('New'), findsOneWidget);

      await tester.tap(find.text('Open another folder…'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '/Users/me/work/api');
      await tester.pump();
      await tester.tap(find.text('Open'));
      await tester.pump();
      expect(find.text('Opening…'), findsOneWidget);
      links.set('mb', up(workspaces: [ws('win-1', '/Users/me/work/web-app'), ws('win-3', '/Users/me/work/api')]));
      await tester.pumpAndSettle();
      expect(find.text('Open another folder'), findsNothing, reason: 'dialog closed');
      expect(find.text('api'), findsOneWidget);
      expect(links.rpcs.single.$2, 'workspace_open');
    });

    testWidgets('Open another folder: error text stays in the dialog', (tester) async {
      links.onRpc = (_, _, _) => Future.error(const LinkError('no such folder'));
      await pump(tester, 'mb');
      await tester.tap(find.text('Open another folder…'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '/nope');
      await tester.pump();
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('There is no folder /nope on MacBook Kerja.'), findsOneWidget);
    });

    testWidgets('a closed folder seen before shows as recent with Open', (tester) async {
      await pump(tester, 'mb');
      links.set('mb', up(workspaces: const []));
      await tester.pumpAndSettle();
      expect(find.text('~/work/web-app · recent'), findsOneWidget);
      await tester.tap(find.text('Open'));
      await tester.pump();
      expect(links.rpcs.single.$3, {'path': '/Users/me/work/web-app'});
      links.set('mb', up(workspaces: [ws('win-3', '/Users/me/work/web-app')]));
      await tester.pumpAndSettle();
      expect(find.text('~/work/web-app · recent'), findsNothing);
      expect(find.text('~/work/web-app'), findsOneWidget);
    });

    testWidgets('view-only: New, Open and Open another folder are hidden', (tester) async {
      links.set('mb', up(viewOnly: true, workspaces: [ws('win-1', '/Users/me/work/web-app')]));
      await pump(tester, 'mb');
      expect(find.text('Connected · Tailscale · View only'), findsOneWidget);
      expect(find.text('Files'), findsOneWidget);
      expect(find.text('New'), findsNothing);
      expect(find.text('Open another folder…'), findsNothing);
    });

    testWidgets('⋮ Edit computer (local name and colour), Keep connected, Companion, Access read-only', (tester) async {
      await pump(tester, 'mb');
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.text('Companion 0.7.0'), findsOneWidget);
      expect(find.text('Access: Full access'), findsOneWidget);
      await tester.tap(find.text('Edit computer'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Work laptop');
      // The colours are behind the row, not laid out in the dialog.
      expect(find.byKey(const ValueKey('color-rose')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('computer-color')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('color-rose')));
      await tester.pumpAndSettle();
      expect(find.text('Rose'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(store.all.first.alias, 'Work laptop');
      expect(store.all.first.color, ComputerColor.rose);
      expect(find.text('Work laptop'), findsOneWidget);

      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep connected: On'));
      await tester.pumpAndSettle();
      expect(store.all.first.keepConnected, isFalse);
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.text('Keep connected: Off'), findsOneWidget);
    });

    testWidgets('⋮ Use Wi-Fi too: warns, turns on, off without a question', (tester) async {
      await pump(tester, 'mb');
      Future<void> tapEntry(String label) async {
        await tester.tap(find.byTooltip('More'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      await tapEntry('Use Wi-Fi too: Off');
      expect(find.text('Also connect over Wi-Fi?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(store.all.first.wifiToo, isFalse);
      await tapEntry('Use Wi-Fi too: Off');
      await tester.tap(find.text('Turn on'));
      await tester.pumpAndSettle();
      expect(store.all.first.wifiToo, isTrue);
      await tapEntry('Use Wi-Fi too: On');
      expect(store.all.first.wifiToo, isFalse);
    });

    testWidgets('offline with Wi-Fi off: says why and offers it; a Wi-Fi only computer has no such choice', (tester) async {
      links.set('mb', const LinkStatus(state: LinkState.down, error: 'refused'));
      await pump(tester, 'mb');
      expect(find.text(ComputerTexts.wifiHeld), findsOneWidget);
      await tester.tap(find.text('Use Wi-Fi…'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Turn on'));
      await tester.pumpAndSettle();
      expect(store.all.first.wifiToo, isTrue);
      expect(find.text(ComputerTexts.wifiHeld), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await pump(tester, 'mini');
      expect(find.text(ComputerTexts.wifiHeld), findsNothing);
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Use Wi-Fi'), findsNothing);
    });

    testWidgets('⋮ Forget: confirm, self-unpair, forget, back to the list', (tester) async {
      await pump(tester, 'mb');
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Forget'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Forget').last);
      await tester.pumpAndSettle();
      expect(unpaired, [('mb', 'tok-mb')]);
      expect(store.forgotten, ['mb']);
      expect(links.removed, ['mb']);
      expect(find.text('at /computers'), findsOneWidget);
    });

    testWidgets('a computer that is gone (forgotten elsewhere) goes back to the list', (tester) async {
      await pump(tester, 'gone');
      expect(find.text('at /computers'), findsOneWidget);
    });

    testWidgets('Sessions tab lists the live sessions', (tester) async {
      await pump(tester, 'mb');
      await tester.tap(find.text('Sessions'));
      await tester.pumpAndSettle();
      expect(find.text('zsh'), findsOneWidget);
      expect(find.text('Build'), findsOneWidget);
    });

    testWidgets('removed while looking at it: the dialog, then the list', (tester) async {
      await pump(tester, 'mb');
      links.set('mb', const LinkStatus(state: LinkState.refused, error: 'revoked'));
      await tester.pumpAndSettle();
      expect(find.text('Removed from MacBook Kerja'), findsOneWidget);
      await tester.tap(find.text('Back to computers'));
      await tester.pumpAndSettle();
      expect(find.text('at /computers'), findsOneWidget);
    });
  });

  group('T5', () {
    Future<void> pump(WidgetTester tester) => pumpRouter(
      tester,
      testRouter('/t/computers', {
        '/t/computers': (_) => const T5Screen(),
        // T3 (new form: computer id + root); the old one-id form falls to `/:a/:b/:c`.
        '/t/folder/:cid/:root': (s) => Scaffold(body: Center(child: Text('at ${s.uri}'))),
      }),
      overrides: [...overrides()],
      size: const Size(1180, 720),
    );

    testWidgets('list + detail lines; offline detail has Retry; Add opens /t/pair', (tester) async {
      await pump(tester);
      expect(find.text('Tailscale · Full access'), findsOneWidget);
      expect(find.text('Offline · View only'), findsOneWidget);
      expect(find.text('Connected through Tailscale · Full access · Companion 0.7.0'), findsOneWidget);
      expect(find.text('2 sessions · 1 needs you'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);

      await tester.tap(find.descendant(of: find.byType(PdCard), matching: find.text('Mac mini')).first);
      await tester.pumpAndSettle();
      expect(find.text('Offline since 13:10 · View only'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      expect(links.retried, ['mini']);

      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      expect(find.text('at /t/pair'), findsOneWidget);
    });

    testWidgets('Open on a project card opens the live folder (computer id + root), not a mock', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Open').first);
      await tester.pumpAndSettle();
      // Before: /t/folder/win-1 (the window label as a mock folder id → mock data).
      expect(find.text('at ${Routes.tFolderOf('mb', '/Users/me/work/web-app')}'), findsOneWidget);
    });

    testWidgets('a session card opens its live folder with its tab active', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Sessions').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('zsh'));
      await tester.pumpAndSettle();
      expect(find.text('at ${Routes.tFolderOf('mb', '/Users/me/work/web-app', session: 's1')}'), findsOneWidget);
    });

    testWidgets('Wi-Fi switch: asks before turning on; offline says why', (tester) async {
      links.set('mb', const LinkStatus(state: LinkState.down, error: 'refused'));
      await pump(tester);
      expect(find.text(ComputerTexts.wifiHeld), findsOneWidget);
      final row = find.ancestor(of: find.text(ComputerTexts.wifiTooRow), matching: find.byType(PdSettingsRow));
      final sw = find.descendant(of: row, matching: find.byType(PdSwitch));
      await tester.tap(sw);
      await tester.pumpAndSettle();
      expect(store.all.first.wifiToo, isFalse);
      await tester.tap(find.text('Turn on'));
      await tester.pumpAndSettle();
      expect(store.all.first.wifiToo, isTrue);
      expect(find.text(ComputerTexts.wifiHeld), findsNothing);
      await tester.tap(sw);
      await tester.pumpAndSettle();
      expect(store.all.first.wifiToo, isFalse);
    });

    testWidgets('keep connected switch writes the store; Edit and Forget work', (tester) async {
      await pump(tester);
      await tester.tap(find.byType(PdSwitch).first);
      await tester.pumpAndSettle();
      expect(store.all.first.keepConnected, isFalse);

      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(store.updates.last.$2, '', reason: 'blank = back to the computer name');

      await tester.tap(find.text('Forget'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Forget').last);
      await tester.pumpAndSettle();
      expect(store.forgotten, ['mb']);
      expect(find.text('Connected through Tailscale · Full access · Companion 0.7.0'), findsNothing);
    });
  });
}
