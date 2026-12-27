// Pairing screens (PAIR-2 UI, D-3): Add, Scanner (fake camera), progress
// stages, Cancel / Back cancels, Done, Try again. Goldens of the stages for
// review (no design reference: test/goldens/pair_*.png). Owner: W1-D.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/computers/ui/wiring.dart';
import 'package:playdown_mobile/features/computers/data/store.dart';
import 'package:playdown_mobile/features/computers/data/computer_color.dart';
import 'package:playdown_mobile/features/computers/data/computer.dart';
import 'package:playdown_mobile/features/pairing/data/first_load.dart';
import 'package:playdown_mobile/features/pairing/data/pairing.dart';
import 'package:playdown_mobile/features/pairing/data/providers.dart';
import 'package:playdown_mobile/features/pairing/ui/pair_add_screen.dart';
import 'package:playdown_mobile/features/pairing/ui/pair_flow.dart';
import 'package:playdown_mobile/features/pairing/ui/pair_progress_screen.dart';
import 'package:playdown_mobile/features/pairing/ui/pair_routes.dart';
import 'package:playdown_mobile/features/pairing/ui/pair_scan_screen.dart';
import 'package:playdown_mobile/features/pairing/ui/pair_widgets.dart';
import 'package:playdown_mobile/features/pairing/ui/qr_camera.dart';

import '../../../support/golden.dart';
import '../../computers/ui/support.dart';

/// A camera that "sees" whatever the test asks for.
class _Camera {
  ValueChanged<String>? onCode;
  ValueChanged<QrCameraError>? onError;

  Widget build(BuildContext context, {required ValueChanged<String> onCode, required ValueChanged<QrCameraError> onError}) {
    this.onCode = onCode;
    this.onError = onError;
    return const ColoredBox(color: Colors.black);
  }
}

void main() {
  late FakeStarter starter;
  late _Camera camera;

  setUp(() {
    starter = FakeStarter();
    camera = _Camera();
  });

  Future<void> pump(WidgetTester tester, String initial, {Size size = const Size(344, 744)}) => pumpRouter(
    tester,
    testRouter(initial, {
      '/pair': (s) => PairAddScreen(link: pairLinkFromUri(s.uri)),
      '/pair/scan': (_) => const PairScanScreen(),
      '/pair/wait': (_) => const PairProgressScreen(),
      '/t/pair': (s) => PairAddScreen(link: pairLinkFromUri(s.uri)),
      '/t/pair/wait': (_) => const PairProgressScreen(),
    }),
    overrides: [
      pairStarterProvider.overrideWithValue(starter.call),
      qrCameraBuilderProvider.overrideWithValue(camera.build),
      // Mock mode (no store): no platform channel, no files.
    ],
    size: size,
  );

  group('Add', () {
    testWidgets('how-to, Scan QR code, Enter code manually → fields → Connect', (tester) async {
      await pump(tester, '/pair');
      expect(find.text('Add a computer'), findsOneWidget);
      expect(find.textContaining('On the computer: Playdown ▸ Settings ▸ Devices ▸ Pair a device…'), findsOneWidget);
      expect(find.text('Scan QR code'), findsOneWidget);
      expect(find.text('Address'), findsNothing);
      await tester.tap(find.text('Enter code manually'));
      await tester.pumpAndSettle();
      expect(find.text('Address'), findsOneWidget);
      expect(find.text('Code'), findsOneWidget);
      expect(find.text("This device's name"), findsOneWidget);

      await tester.ensureVisible(find.text('Connect'));
      await tester.tap(find.text('Connect'), warnIfMissed: false); // dimmed, ignores taps
      await tester.pumpAndSettle();
      expect(starter.starts, isEmpty, reason: 'address and code are required');

      await tester.enterText(find.byType(TextField).at(0), '10.0.2.1:1, 10.0.2.2');
      await tester.enterText(find.byType(TextField).at(1), 'K7Q2-9XMF');
      await tester.enterText(find.byType(TextField).at(2), 'My Pixel');
      await tester.pump();
      await tester.ensureVisible(find.text('Connect'));
      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();
      expect(starter.starts.single.addrs, ['10.0.2.1:1', '10.0.2.2:7423']);
      expect(starter.starts.single.code, 'K7Q2-9XMF');
      expect(starter.starts.single.deviceName, 'My Pixel');
      expect(find.text('Connecting…'), findsOneWidget);
      expect(find.text('Reaching 10.0.2.1:1 or 10.0.2.2:7423'), findsOneWidget);
    });

    testWidgets('a deep link fills in the address and code', (tester) async {
      await pump(tester, '/pair?c=K7Q2-9XMF&a=100.88.14.7%3A7423&a=192.168.1.20%3A7423&n=Mac');
      String field(int i) => tester.widget<TextField>(find.byType(TextField).at(i)).controller!.text;
      expect(field(0), '100.88.14.7:7423, 192.168.1.20:7423');
      expect(field(1), 'K7Q2-9XMF');
      expect(field(2), 'Android device', reason: 'mock mode: the platform default');
    });

    testWidgets('tablet: Connect goes to /t/pair/wait', (tester) async {
      await pump(tester, '/t/pair', size: const Size(1180, 720));
      await tester.tap(find.text('Enter code manually'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), '10.0.2.2:7499');
      await tester.enterText(find.byType(TextField).at(1), 'K7Q2-9XMF');
      await tester.pump();
      await tester.ensureVisible(find.text('Connect'));
      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();
      expect(find.text('Connecting…'), findsOneWidget);
    });
  });

  group('Scanner', () {
    testWidgets('a pairing QR starts pairing and replaces the scanner', (tester) async {
      await pump(tester, '/pair');
      await tester.tap(find.text('Scan QR code'));
      await tester.pumpAndSettle();
      expect(find.text('Scan the QR code'), findsOneWidget);
      camera.onCode!('playdown://pair?c=K7Q2-9XMF&a=10.0.2.2%3A7499&n=Mac');
      await tester.pumpAndSettle();
      expect(starter.starts.single.addrs, ['10.0.2.2:7499']);
      expect(find.text('Connecting…'), findsOneWidget);
      // Back from the progress screen cancels and returns to Add (not the scanner).
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(starter.last.cancels, 1);
      expect(find.text('Add a computer'), findsOneWidget);
    });

    testWidgets('another QR: back to Add with a note', (tester) async {
      await pump(tester, '/pair');
      await tester.tap(find.text('Scan QR code'));
      await tester.pumpAndSettle();
      camera.onCode!('https://example.com');
      await tester.pumpAndSettle();
      expect(find.text('Add a computer'), findsOneWidget);
      expect(find.text(PairTexts.notPairingQr), findsOneWidget);
      expect(starter.starts, isEmpty);
    });

    testWidgets('camera refused: back to Add, enter the code instead', (tester) async {
      await pump(tester, '/pair');
      await tester.tap(find.text('Scan QR code'));
      await tester.pumpAndSettle();
      camera.onError!(const QrCameraError(permissionDenied: true));
      await tester.pumpAndSettle();
      expect(find.text('Camera permission was not given. You can enter the code manually instead.'), findsOneWidget);
    });
  });

  group('Progress', () {
    Future<void> start(WidgetTester tester) async {
      await pump(tester, '/pair');
      final container = ProviderScope.containerOf(tester.element(find.byType(PairAddScreen)));
      container.read(pairFlowProvider.notifier).start(addrs: ['10.0.2.2:7499'], code: 'K7Q2-9XMF', deviceName: 'P');
      pushPairWait(tester.element(find.byType(PairAddScreen)));
      await tester.pumpAndSettle();
    }

    testWidgets('waiting: digits, the approve line, the Wi-Fi chip and the address', (tester) async {
      await start(tester);
      starter.last.waiting(confirm: '129724', kind: 'lan', addr: '10.0.2.2:7499', name: 'Mac mini');
      await tester.pumpAndSettle();
      expect(find.text('Approve on “Mac mini”'), findsOneWidget);
      expect(find.text('129 724'), findsOneWidget);
      expect(find.text('Press Approve on the computer only if it shows this same number.'), findsOneWidget);
      expect(find.text('Wi-Fi — not encrypted'), findsOneWidget);
      expect(find.text('10.0.2.2:7499'), findsOneWidget);
    });

    testWidgets('Tailscale chip', (tester) async {
      await start(tester);
      starter.last.waiting(kind: 'tailscale', addr: '100.88.14.7:7423');
      await tester.pumpAndSettle();
      expect(find.text('Tailscale — encrypted'), findsOneWidget);
    });

    testWidgets('Cancel: the session is closed, back to Add', (tester) async {
      await start(tester);
      starter.last.waiting();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(starter.last.cancels, 1);
      expect(find.text('Add a computer'), findsOneWidget);
    });

    testWidgets('done: "Paired with X", access, Done → the computers list', (tester) async {
      await start(tester);
      starter.last.succeed(pairResult(name: 'Mac mini'));
      await tester.pumpAndSettle();
      expect(find.text('Paired with Mac mini'), findsOneWidget);
      expect(find.text('Full access.'), findsOneWidget);
      // Its name and colour, filled in; both can be changed.
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Mac mini');
      expect(find.text('Iris'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Studio');
      await tester.tap(find.byKey(const ValueKey('computer-color')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('color-petrol')));
      await tester.pumpAndSettle();
      expect(find.text('Petrol'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('at /computers'), findsOneWidget);
    });

    testWidgets('done: the name and colour are saved; the default colour is the first free one', (tester) async {
      SavedComputer saved(String id, String name) => SavedComputer(
        id: id,
        name: name,
        addrs: [SavedAddr(addr: '10.0.0.$id:7423', kind: 'lan')],
        access: 'full',
        added: DateTime(2026),
      );
      final store = JsonComputerStore.memory();
      await store.add(saved('1', 'Old PC'), 't');
      await store.add(saved('2', 'Mac mini'), 't');
      await pumpRouter(
        tester,
        testRouter('/pair/wait', {'/pair/wait': (_) => const PairProgressScreen()}),
        overrides: [
          computerStoreSeamProvider.overrideWithValue(store),
          computerLinksProvider.overrideWithValue(FakeLinks()),
          pairFlowProvider.overrideWith(
            () => _FixedFlow(const PairDone(computerId: '2', computerName: 'Mac mini', access: 'full')),
          ),
        ],
      );
      expect(find.text('Teal'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Studio');
      await tester.tap(find.byKey(const ValueKey('computer-color')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('color-petrol')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect((store.all.last.displayName, store.all.last.color), ('Studio', ComputerColor.petrol));
      expect(store.all.first.color, ComputerColor.iris);
    });

    testWidgets('error: "Couldn\'t pair", the text, Try again / Back', (tester) async {
      await start(tester);
      starter.last.fail(PairError.timeout);
      await tester.pumpAndSettle();
      expect(find.text("Couldn't pair"), findsOneWidget);
      expect(find.text(const PairError(PairError.timeout).text), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(starter.starts.length, 2);
      starter.last.fail(PairError.declined);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Add a computer'), findsOneWidget);
    });

    testWidgets('opened with nothing running: back to Add', (tester) async {
      await pump(tester, '/pair');
      pushPairWait(tester.element(find.byType(PairAddScreen)));
      await tester.pumpAndSettle();
      expect(find.text('Add a computer'), findsOneWidget);
    });
  });

  group('goldens (review only; no design reference)', () {
    Future<void> golden(WidgetTester tester, String name, PairStage stage, {Widget screen = const PairProgressScreen()}) =>
        goldenScreen(
          tester,
          name,
          screen,
          time: '14:04',
          overrides: [pairFlowProvider.overrideWith(() => _FixedFlow(stage))],
        );

    testWidgets('pair_add', (tester) => goldenScreen(tester, 'pair_add', const PairAddScreen(), time: '14:04'));
    testWidgets(
      'pair_wait',
      (tester) => golden(
        tester,
        'pair_wait',
        const PairApprove(confirm: '129724', addr: '192.168.1.20:7423', kind: 'lan', computerName: 'MacBook Kerja'),
      ),
    );
    testWidgets(
      'pair_preparing',
      (tester) => golden(
        tester,
        'pair_preparing',
        const PairPreparing(
          computerName: 'MacBook Kerja',
          load: FirstLoadState(known: true, folders: 4, foldersDone: 4, sessions: 8, sessionsDone: 3, metersDone: true),
        ),
      ),
    );
    testWidgets('pair_done', (tester) => golden(tester, 'pair_done', const PairDone(computerId: 'x', computerName: 'MacBook Kerja', access: 'full')));
    testWidgets(
      'pair_error',
      (tester) => golden(tester, 'pair_error', PairFailed(const PairError(PairError.invalidOrExpired).text)),
    );
  });

  test('pairLinkFromUri', () {
    expect(pairLinkFromUri(Uri.parse('/?c=K7Q2-9XMF&a=10.0.2.2%3A7499'))?.addrs, ['10.0.2.2:7499']);
    expect(pairLinkFromUri(Uri.parse('/pair')), isNull);
    expect(pairLinkFromUri(Uri.parse('/?c=bad&a=x')), isNull);
  });

}

class _FixedFlow extends PairFlow {
  _FixedFlow(this.stage);

  final PairStage stage;

  @override
  PairStage build() => stage;
}
