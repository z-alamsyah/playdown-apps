// Wave 2 verification pass: fixes found by the adversarial live run.
//
//  - Re-pairing a removed computer: the Removed dialog no longer leaves the
//    pairing screen (the pairing link opened for that computer was lost).
//  - A second pairing link while Add is open replaces the address and code.
//  - P7 / T5 project paths use the computer's home (`hello.home`, S-C7).
//  - Workflow running time counts on from when the row arrived (S-D1 `el`
//    is as of the list; the list is not resent as time passes).
//  - P1 Allow that cannot be sent brings the card back at once.
//  - In a chat, a device that may not answer (view-only, Playdown closed)
//    gets no Allow / Deny at all (desktop Perm.svelte), not inert buttons.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/features/computers/ui/computer_view.dart';
import 'package:playdown_mobile/features/computers/ui/dialogs.dart' show onPairingRoute;
import 'package:playdown_mobile/features/pairing/data/pairing.dart';
import 'package:playdown_mobile/features/pairing/ui/pair_add_screen.dart';
import 'package:playdown_mobile/features/sessions/data/models.dart' as data;
import 'package:playdown_mobile/features/sessions/ui/phone/home_models.dart';
import 'package:playdown_mobile/features/sessions/ui/phone/home_texts.dart';
import 'package:playdown_mobile/ui/chat/chat.dart';

import '../screens/phone_a/w2b_support.dart';

/// A port whose Allow / Deny fail (offline, view-only).
class _FailingPort extends FakePort {
  @override
  Future<void> allow(String computerId, String sessionId, String req) async {
    calls.add('allow $computerId $sessionId $req');
    throw const SessionsActionError('Not connected to the computer.');
  }
}

void main() {
  group('Removed dialog on the pairing screen', () {
    Future<bool> onPairAt(WidgetTester t, String location) async {
      late BuildContext ctx;
      final router = GoRouter(
        initialLocation: location,
        routes: [
          for (final p in ['/', '/computers', '/pair', '/pair/wait', '/t/pair'])
            GoRoute(
              path: p,
              builder: (c, _) {
                ctx = c;
                return const SizedBox();
              },
            ),
        ],
      );
      addTearDown(router.dispose);
      await t.pumpWidget(MaterialApp.router(routerConfig: router));
      await t.pumpAndSettle();
      return onPairingRoute(ctx);
    }

    testWidgets('pairing routes are recognised (phone and tablet)', (t) async {
      expect(await onPairAt(t, '/pair?c=AB&a=10.0.0.2%3A1'), isTrue);
      expect(await onPairAt(t, '/pair/wait'), isTrue);
      expect(await onPairAt(t, '/t/pair'), isTrue);
    });

    testWidgets('other routes are not', (t) async {
      expect(await onPairAt(t, '/'), isFalse);
      expect(await onPairAt(t, '/computers'), isFalse);
    });
  });

  testWidgets('a second pairing link while Add is open replaces address and code', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    final link = ValueNotifier(parsePairLink('playdown://pair?c=AAAA-AAAA&a=10.0.2.2%3A7501&n=One')!);
    addTearDown(link.dispose);
    await t.pumpWidget(
      AppScope(
        child: MaterialApp(
          home: ValueListenableBuilder<PairLink>(
            valueListenable: link,
            builder: (_, l, _) => PairAddScreen(link: l),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('AAAA-AAAA'), findsOneWidget);
    expect(find.text('10.0.2.2:7501'), findsOneWidget);
    link.value = parsePairLink('playdown://pair?c=BBBB-BBBB&a=10.0.2.2%3A7502&n=Two')!;
    await t.pumpAndSettle();
    expect(find.text('BBBB-BBBB'), findsOneWidget);
    expect(find.text('10.0.2.2:7502'), findsOneWidget);
    expect(find.text('AAAA-AAAA'), findsNothing);
  });

  test('P7 / T5 paths use hello.home (S-C7), else the /Users rewrite', () {
    expect(shortPath('/tmp/fake/proj', home: '/tmp/fake'), '~/proj');
    expect(shortPath('/tmp/fake/proj', home: '/tmp/fake/'), '~/proj');
    expect(shortPath('/tmp/fake', home: '/tmp/fake'), '~');
    expect(shortPath('/tmp/fakeX/proj', home: '/tmp/fake'), '/tmp/fakeX/proj');
    expect(shortPath('/Users/me/work/x'), '~/work/x');
    expect(shortPath('/srv/x', home: '/'), '/srv/x');
  });

  group('workflow running time counts on from arrival', () {
    final at = DateTime(2026, 12, 25, 14);

    test('sessions data', () {
      final w = data.WorkflowProgress.fromJson({'nm': 'ship', 'cur': 3, 'of': 7, 'el': 3720000}, asOf: at)!;
      expect(w.preview, 'Workflow ship · phase 3 of 7 · 1h 2m');
      expect(w.previewAt(at.add(const Duration(minutes: 5))), 'Workflow ship · phase 3 of 7 · 1h 7m');
      // A phone clock behind the arrival never counts back.
      expect(w.elapsedAt(at.subtract(const Duration(minutes: 1))), const Duration(milliseconds: 3720000));
    });

    test('phone home preview', () {
      final w = WorkflowProgress(name: 'ship', current: 3, total: 7, elapsed: const Duration(minutes: 62), asOf: at);
      expect(workflowPreview(w), 'Workflow ship · phase 3 of 7 · 1h 2m');
      expect(workflowPreview(w, now: at.add(const Duration(minutes: 10))), 'Workflow ship · phase 3 of 7 · 1h 12m');
    });
  });

  testWidgets('P1: an Allow that cannot be sent brings the card back at once', (t) async {
    final port = _FailingPort();
    await pumpHome(t, data: twoComputers(), port: port);
    expect(find.text('Allow'), findsOneWidget);
    await t.tap(find.text('Allow'));
    await t.pumpAndSettle();
    expect(port.calls.where((c) => c.startsWith('allow')), hasLength(1));
    // Without the fix the card stayed hidden for the 15 s hold.
    expect(find.text('Allow'), findsOneWidget);
  });

  group('pending card in a chat on a read-only device', () {
    Widget host(Widget w) => MaterialApp(home: Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: w)));

    testWidgets('permission: no Allow / Deny, the view-only note instead', (t) async {
      await t.pumpWidget(host(const PermissionCard(prompt: 'Allow Bash: `ls`?', actions: false, note: 'View only: answer on the computer.')));
      expect(find.text('Allow'), findsNothing);
      expect(find.text('Deny'), findsNothing);
      expect(find.text('View only: answer on the computer.'), findsOneWidget);
    });

    testWidgets('permission without callbacks but actions on keeps the buttons (gallery look)', (t) async {
      await t.pumpWidget(host(const PermissionCard(prompt: 'Allow Bash: `ls`?')));
      expect(find.text('Allow'), findsOneWidget);
      expect(find.text('Deny'), findsOneWidget);
    });

    testWidgets('question: answers as text, no buttons', (t) async {
      await t.pumpWidget(host(const QuestionCard(question: 'Which one?', options: ['A', 'B'], actions: false)));
      expect(find.byType(ChatButton), findsNothing);
      expect(find.text('· A'), findsOneWidget);
      expect(find.text('Deny'), findsNothing);
    });
  });
}
