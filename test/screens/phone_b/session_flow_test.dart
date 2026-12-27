// Interaction tests for the phone session screen (P4 and its states).
// Owner: W2-C (session screen).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:playdown_mobile/app/icons.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/data/mock/fixtures.dart';
import 'package:playdown_mobile/screens/phone_b/mock_extra.dart';
import 'package:playdown_mobile/screens/phone_b/p4.dart';
import 'package:playdown_mobile/screens/phone_b/p5b.dart';
import 'package:playdown_mobile/ui/chrome/chrome.dart';

import '../../support/golden.dart';

Future<void> _pumpP4(WidgetTester t) async {
  t.view.physicalSize = const Size(344, 744);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(pdTestApp(const P4Screen()));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('Mode sheet: tap a mode → active, sheet closes', (t) async {
    await _pumpP4(t);
    await t.tap(find.byKey(const ValueKey('composer-mode')));
    await t.pumpAndSettle();
    expect(find.text(Mock.modeSub), findsOneWidget);
    await t.tap(find.text('Accept edits'));
    await t.pumpAndSettle();
    expect(find.text(Mock.modeSub), findsNothing);
    expect(find.bySemanticsLabel('Mode: Accept edits'), findsOneWidget); // composer button
  });

  testWidgets('Mode sheet: Bypass permissions asks to confirm first', (t) async {
    await _pumpP4(t);
    await t.tap(find.byKey(const ValueKey('composer-mode')));
    await t.pumpAndSettle();
    await t.tap(find.text('Bypass permissions'));
    await t.pumpAndSettle();
    expect(find.text(PhoneBMock.bypassTitle), findsOneWidget);
    await t.tap(find.text(PhoneBMock.bypassCancel));
    await t.pumpAndSettle();
    expect(find.text(Mock.modeSub), findsOneWidget, reason: 'cancel keeps the sheet open');
    await t.tap(find.text('Bypass permissions'));
    await t.pumpAndSettle();
    await t.tap(find.text(PhoneBMock.bypassConfirm));
    await t.pumpAndSettle();
    expect(find.text(Mock.modeSub), findsNothing);
    expect(find.bySemanticsLabel('Mode: Bypass permissions'), findsOneWidget); // composer button
  });

  testWidgets('Model sheet: pick a model, earlier versions, effort + Auto', (t) async {
    await _pumpP4(t);
    await t.tap(find.text('Opus 5.5'));
    await t.pumpAndSettle();
    expect(find.text('EFFORT · HIGH'), findsOneWidget);
    // The track is 4px tall, 18px below the slider top, inset 30px.
    final slider = t.getRect(find.byType(PdStepSlider));
    await t.tapAt(Offset(slider.right - 31, slider.top + 20));
    await t.pumpAndSettle();
    expect(find.text('EFFORT · MAX'), findsOneWidget);
    await t.tap(find.text(Mock.effortAuto));
    await t.pumpAndSettle();
    expect(find.text('EFFORT · HIGH'), findsOneWidget);
    await t.tap(find.text(Mock.earlierVersions));
    await t.pumpAndSettle();
    expect(find.text(PhoneBMock.earlierModels.first.label), findsOneWidget);
    await t.tap(find.text('Sonnet 5.5'));
    await t.pumpAndSettle();
    expect(find.text('Sonnet 5.5'), findsOneWidget); // composer pill, sheet closed
    expect(find.text(Mock.modelTitle), findsNothing);
  });

  testWidgets('+ sheet: Project file inserts an @path, Photos adds a chip', (t) async {
    await _pumpP4(t);
    await t.tap(find.byIcon(PdIcons.plus));
    await t.pumpAndSettle();
    await t.tap(find.text('Project file'));
    await t.pumpAndSettle();
    expect(find.text(PhoneBMock.fileMention), findsOneWidget);
    await t.tap(find.byIcon(PdIcons.plus));
    await t.pumpAndSettle();
    await t.tap(find.text('Photos'));
    await t.pumpAndSettle();
    expect(find.text(PhoneBMock.photoAttachment), findsOneWidget);
  });

  testWidgets('Voice: mic → recording; ■ keeps the text; send posts it', (t) async {
    await _pumpP4(t);
    await t.tap(find.byIcon(PdIcons.mic));
    await t.pumpAndSettle();
    expect(find.text(Mock.voiceListening), findsOneWidget);
    await t.tap(find.byIcon(PdIcons.stop));
    await t.pumpAndSettle();
    expect(find.text(Mock.voiceListening), findsNothing);
    expect(find.text('${Mock.voiceTranscript}${Mock.voiceTentative}'), findsOneWidget);
    await t.tap(find.byIcon(PdIcons.up));
    await t.pumpAndSettle();
    expect(find.text('${Mock.voiceTranscript}${Mock.voiceTentative}'.trim()), findsOneWidget); // bubble
  });

  testWidgets('Title tap opens the open-session chips; chat tap closes them', (t) async {
    await _pumpP4(t);
    await t.tap(find.text('Wave 2 build'));
    await t.pumpAndSettle();
    expect(find.text(Mock.openSessionsLabel.toUpperCase()), findsOneWidget);
    await t.tapAt(const Offset(170, 500));
    await t.pumpAndSettle();
    expect(find.text(Mock.openSessionsLabel.toUpperCase()), findsNothing);
  });

  testWidgets('⋮ → Meters opens the session meters page (P5b) and back', (t) async {
    t.view.physicalSize = const Size(344, 744);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final router = GoRouter(
      initialLocation: '/session/macbook/wave-2-build',
      routes: [
        GoRoute(
          path: '/session/:cid/:sid',
          builder: (_, s) => P4Screen(sessionId: s.pathParameters['sid']!, computerId: s.pathParameters['cid']),
          routes: [
            GoRoute(
              path: 'meters',
              builder: (_, s) => P5bScreen(sessionId: s.pathParameters['sid']!, computerId: s.pathParameters['cid']),
            ),
          ],
        ),
      ],
    );
    await t.pumpWidget(ProviderScope(child: MaterialApp.router(theme: buildPdTheme(), routerConfig: router)));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(PdIcons.more));
    await t.pumpAndSettle();
    expect(find.text('Close session'), findsOneWidget);
    await t.tap(find.text('Meters'));
    await t.pumpAndSettle();
    expect(find.text(Mock.thisSession), findsOneWidget);
    expect(find.text(Mock.metersSubtitle), findsOneWidget);
    await t.tap(find.byIcon(PdIcons.back));
    await t.pumpAndSettle();
    expect(find.text(Mock.thisSession), findsNothing);
    expect(find.text('Wave 2 build'), findsOneWidget);
  });
  testWidgets('⋮ → Rename (Tauri texts): new title; empty goes back to the automatic one', (t) async {
    await _pumpP4(t);
    await t.tap(find.byIcon(PdIcons.more));
    await t.pumpAndSettle();
    await t.tap(find.text('Rename'));
    await t.pumpAndSettle();
    expect(find.text('Rename session'), findsOneWidget);
    await t.enterText(find.byType(TextField).last, 'verifier');
    await t.tap(find.widgetWithText(PdButton, 'Rename'));
    await t.pumpAndSettle();
    expect(find.text('verifier'), findsOneWidget);
    await t.tap(find.byIcon(PdIcons.more));
    await t.pumpAndSettle();
    await t.tap(find.text('Rename'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, '');
    await t.tap(find.widgetWithText(PdButton, 'Rename'));
    await t.pumpAndSettle();
    expect(find.text('Wave 2 build'), findsOneWidget);
  });

  testWidgets('⋮ → Close session asks with the name first', (t) async {
    await _pumpP4(t);
    await t.tap(find.byIcon(PdIcons.more));
    await t.pumpAndSettle();
    await t.tap(find.text('Close session'));
    await t.pumpAndSettle();
    expect(find.text('Close "Wave 2 build"?'), findsOneWidget);
    expect(find.text('The process will be killed.'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(find.text('Close "Wave 2 build"?'), findsNothing);
  });

  testWidgets('⋮ → Mute alerts turns into Unmute alerts', (t) async {
    await _pumpP4(t);
    await t.tap(find.byIcon(PdIcons.more));
    await t.pumpAndSettle();
    await t.tap(find.text('Mute alerts'));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(PdIcons.more));
    await t.pumpAndSettle();
    expect(find.text('Unmute alerts'), findsOneWidget);
  });

  testWidgets('a chip and a swipe switch to the session (route identity)', (t) async {
    t.view.physicalSize = const Size(344, 744);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final router = GoRouter(
      initialLocation: '/session/macbook/wave-2-build',
      routes: [
        GoRoute(
          path: '/session/:cid/:sid',
          builder: (_, s) => P4Screen(sessionId: s.pathParameters['sid']!, computerId: s.pathParameters['cid']),
        ),
      ],
    );
    String loc() => router.routerDelegate.currentConfiguration.uri.toString();
    await t.pumpWidget(ProviderScope(child: MaterialApp.router(theme: buildPdTheme(), routerConfig: router)));
    await t.pumpAndSettle();
    await t.tap(find.text('Wave 2 build'));
    await t.pumpAndSettle();
    await t.tap(find.text('Release notes · Mac mini'));
    await t.pumpAndSettle();
    expect(loc(), '/session/macmini/release-notes');
    expect(find.text('Release notes'), findsOneWidget);
    // Swipe left → next mock session, right → previous.
    await t.flingFrom(const Offset(300, 300), const Offset(-220, 0), 1200);
    await t.pumpAndSettle();
    expect(loc(), '/session/macmini/claude-mini');
    await t.flingFrom(const Offset(40, 300), const Offset(220, 0), 1200);
    await t.pumpAndSettle();
    expect(loc(), '/session/macmini/release-notes');
  });
}
