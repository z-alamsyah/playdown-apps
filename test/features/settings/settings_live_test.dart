// P9 / T6 / T6b live (SET-1…4): wired to a memory computer store, fake
// links and fake platform channels.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/features/computers/data/computer.dart';
import 'package:playdown_mobile/features/computers/data/store.dart';
import 'package:playdown_mobile/features/computers/ui/wiring.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/settings/settings.dart';
import 'package:playdown_mobile/features/terminal/terminal_prefs.dart';
import 'package:playdown_mobile/platform/device_name.dart';
import 'package:playdown_mobile/platform/fake_platform.dart';
import 'package:playdown_mobile/platform/notify.dart' show systemNotificationsProvider;
import 'package:playdown_mobile/platform/platform.dart';
import 'package:playdown_mobile/ui/chrome/chrome.dart';
import '../../support/riverpod_resume.dart';

class FakeLinks implements ComputerLinks {
  final Map<String, LinkStatus> statuses = {};
  final _ctl = StreamController<(String, LinkStatus)>.broadcast();

  void set(String id, LinkStatus s) {
    statuses[id] = s;
    _ctl.add((id, s));
  }

  @override
  LinkStatus status(String id) => statuses[id] ?? const LinkStatus();

  @override
  Stream<LinkStatus> changes(String id) => _ctl.stream.where((e) => e.$1 == id).map((e) => e.$2);

  @override
  void retry(String id) {}

  @override
  Future<Object?> rpc(String id, String cmd, Map<String, Object?> args, {Duration timeout = const Duration(seconds: 30)}) async =>
      null;

  @override
  void remove(String id) {}
}

SavedComputer pc(String id, String name) => SavedComputer(
  id: id,
  name: name,
  addrs: const [SavedAddr(addr: '10.0.2.2:7499', kind: 'lan')],
  access: 'full',
  added: DateTime(2026, 12, 1),
);

const ws = [
  Workspace(ws: 'w1', root: '/Users/me/work/web-app', name: 'web-app', open: true, sessions: 2, blocked: 0),
  Workspace(ws: 'w2', root: '/Users/me/oss/playdown', name: 'playdown', open: true, sessions: 1, blocked: 0),
];

class Harness {
  Harness() {
    links.set('a', const LinkStatus(state: LinkState.up, proto: 4, workspaces: ws));
    links.set('b', const LinkStatus(state: LinkState.up, proto: 4));
    links.set('c', const LinkStatus(state: LinkState.down, error: 'offline'));
  }

  final prefs = MemoryPrefsStore();
  final platform = FakePdPlatform(notify: false, askAnswer: NotifyAsk.granted);
  final settings = FakeSettingsPlatform(unrestricted: false);
  final links = FakeLinks();
  final store = JsonComputerStore.memory(computers: [pc('a', 'MacBook Kerja'), pc('b', 'Mac mini'), pc('c', 'Linux box')]);
  late final Directory dir = Directory.systemTemp.createTempSync('w5b');
  AppVersion? version = const AppVersion('1.1.0', '1000014');
  WallpaperAccent? wall;

  /// False = iOS (D-15): alerts are in-app banners only.
  bool systemNotifications = true;

  List<Override> get overrides => [
    systemNotificationsProvider.overrideWithValue(systemNotifications),
    prefsStoreProvider.overrideWithValue(prefs),
    pdPlatformProvider.overrideWithValue(platform),
    appSupportDirProvider.overrideWith((ref) async => dir),
    settingsPlatformProvider.overrideWithValue(settings),
    computerStoreSeamProvider.overrideWithValue(store),
    computerLinksProvider.overrideWithValue(links),
    appVersionReaderProvider.overrideWithValue(() async => version),
    wallpaperAccentSourceProvider.overrideWithValue(FixedAccentSource(wall)),
  ];

  Widget app(Widget home, {Size size = const Size(360, 1400)}) => ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: buildPdTheme(),
      home: home,
      builder: (context, child) => MediaQuery(data: MediaQueryData(size: size), child: child!),
    ),
  );
}

Finder switchIn(String title) => find.descendant(
  of: find.ancestor(of: find.text(title), matching: find.byType(PdSettingsRow)).first,
  matching: find.byType(PdSwitch),
);

bool switchValue(WidgetTester t, String title) => t.widget<PdSwitch>(switchIn(title)).value;

/// Lets real file IO finish (the permission ask writes a flag file).
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pumpAndSettle();
  }
}

Future<void> big(WidgetTester tester, {Size size = const Size(360, 1400)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  tearDown(() => PdPaletteRuntime.apply(null));

  group('P9 live', () {
    testWidgets('no permission: the card shows, the three toggles are dimmed; Turn on grants it', (tester) async {
      await big(tester);
      final h = Harness();
      await tester.pumpWidget(h.app(const P9LiveScreen()));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('p9-notify-off')), findsOneWidget);
      expect(tester.widget<PdSwitch>(switchIn('Needs you')).onChanged, isNull);
      await tester.tap(find.text('Turn on'));
      await settle(tester);
      expect(h.platform.askCount, 1);
      expect(find.byKey(const ValueKey('p9-notify-off')), findsNothing);
      expect(tester.widget<PdSwitch>(switchIn('Needs you')).onChanged, isNotNull);
    });

    testWidgets('Android will not ask again: Turn on opens the notification settings; resume rechecks', (tester) async {
      await big(tester);
      final h = Harness()..platform.askAnswer = NotifyAsk.permanentlyDenied;
      await tester.pumpWidget(h.app(const P9LiveScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Turn on'));
      await settle(tester);
      expect(h.platform.settingsOpened, 1);
      expect(find.byKey(const ValueKey('p9-notify-off')), findsOneWidget);
      // Turned on in the system settings, then back to the app.
      h.platform.notify = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
      expect(find.byKey(const ValueKey('p9-notify-off')), findsNothing);
    });

    testWidgets('toggles are preferences and survive a reopen', (tester) async {
      await big(tester);
      final h = Harness()..platform.notify = true;
      await tester.pumpWidget(h.app(const P9LiveScreen()));
      await tester.pumpAndSettle();
      expect(switchValue(tester, 'Needs you'), isTrue);
      expect(switchValue(tester, 'Finished'), isTrue);
      expect(switchValue(tester, 'Details on the lock screen'), isFalse);
      await tester.tap(switchIn('Finished'));
      await tester.tap(switchIn('Details on the lock screen'));
      await tester.pumpAndSettle();
      expect(h.prefs.get(SettingsPrefs.notifyFinished), isFalse);
      expect(h.prefs.get(SettingsPrefs.lockScreenDetails), isTrue);
      expect(switchValue(tester, 'Finished'), isFalse);
      // A new screen over the same store.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(h.app(const P9LiveScreen()));
      await tester.pumpAndSettle();
      expect(switchValue(tester, 'Finished'), isFalse);
      expect(switchValue(tester, 'Details on the lock screen'), isTrue);
    });

    testWidgets('a tap on a switch row text toggles it; the row reads as a toggle with its state', (tester) async {
      await big(tester);
      final sem = tester.ensureSemantics();
      final h = Harness()..platform.notify = true;
      await tester.pumpWidget(h.app(const P9LiveScreen()));
      await tester.pumpAndSettle();
      expect(tester.getSemantics(find.text('Finished')), containsSemantics(hasToggledState: true, isToggled: true, hasEnabledState: true, isEnabled: true));
      expect(tester.getSemantics(find.text('Details on the lock screen')), containsSemantics(hasToggledState: true, isToggled: false));
      await tester.tap(find.text('Finished'));
      await tester.tap(find.text('Details on the lock screen'));
      await tester.pumpAndSettle();
      expect(h.prefs.get(SettingsPrefs.notifyFinished), isFalse);
      expect(h.prefs.get(SettingsPrefs.lockScreenDetails), isTrue);
      expect(tester.getSemantics(find.text('Finished')), containsSemantics(hasToggledState: true, isToggled: false));
      expect(tester.getSemantics(find.text('Details on the lock screen')), containsSemantics(hasToggledState: true, isToggled: true));
      // A tap on the switch itself still toggles exactly once.
      await tester.tap(switchIn('Finished'));
      await tester.pumpAndSettle();
      expect(h.prefs.get(SettingsPrefs.notifyFinished), isTrue);
      // Keep connected (rotated-icon row) toggles from its title too.
      final before = switchValue(tester, 'Keep connected in the background');
      await tester.tap(find.text('Keep connected in the background'));
      await settle(tester);
      expect(switchValue(tester, 'Keep connected in the background'), isNot(before));
      sem.dispose();
    });

    testWidgets('dimmed switch rows ignore a tap on the text and read as disabled', (tester) async {
      await big(tester);
      final sem = tester.ensureSemantics();
      final h = Harness();
      await tester.pumpWidget(h.app(const P9LiveScreen()));
      await tester.pumpAndSettle();
      expect(tester.getSemantics(find.text('Finished')), containsSemantics(hasToggledState: true, isToggled: true, hasEnabledState: true, isEnabled: false));
      await tester.tap(find.text('Finished'));
      await tester.pumpAndSettle();
      expect(h.prefs.has(SettingsPrefs.notifyFinished), isFalse);
      expect(switchValue(tester, 'Finished'), isTrue);
      sem.dispose();
    });

    testWidgets('keep connected: live count, battery note and link', (tester) async {
      await big(tester);
      final h = Harness()..platform.notify = true;
      await tester.pumpWidget(h.app(const P9LiveScreen()));
      await tester.pumpAndSettle();
      expect(find.text('2 of 3 computers connected now'), findsOneWidget);
      h.links.set('b', const LinkStatus(state: LinkState.down, error: 'x'));
      await tester.pumpAndSettle();
      expect(find.text('1 of 3 computers connected now'), findsOneWidget);
      expect(find.byKey(const ValueKey('p9-battery')), findsOneWidget);
      await tester.tapOnText(find.textRange.ofSubstring('Open battery settings'));
      await tester.pump();
      expect(h.settings.opened, 1);
      // Off: no battery note.
      await tester.tap(switchIn('Keep connected in the background'));
      await tester.pumpAndSettle();
      expect(h.prefs.get(SettingsPrefs.keepConnected), isFalse);
      expect(find.byKey(const ValueKey('p9-battery')), findsNothing);
    });

    testWidgets('battery not optimised / no battery settings: no note', (tester) async {
      await big(tester);
      final h = Harness()..settings.unrestricted = true;
      await tester.pumpWidget(h.app(const P9LiveScreen()));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('p9-battery')), findsNothing);
      final h2 = Harness()..settings.hasBatterySettings = false;
      await tester.pumpWidget(h2.app(const P9LiveScreen()));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('p9-battery')), findsNothing);
    });

    testWidgets('turning keep connected on without the permission asks for it', (tester) async {
      await big(tester);
      final h = Harness();
      await h.prefs.set(SettingsPrefs.keepConnected, false);
      await tester.pumpWidget(h.app(const P9LiveScreen()));
      await tester.pumpAndSettle();
      await tester.tap(switchIn('Keep connected in the background'));
      await settle(tester);
      expect(h.prefs.get(SettingsPrefs.keepConnected), isTrue);
      expect(h.platform.askCount, 1);
    });

    testWidgets('theme tiles store the choice; the wallpaper row only with wallpaper colours', (tester) async {
      await big(tester);
      final h = Harness();
      await tester.pumpWidget(h.app(const P9LiveScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Wallpaper colours'), findsNothing);
      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();
      expect(h.prefs.get(SettingsPrefs.theme), ThemeChoice.light);
      expect(tester.widget<PdThemeTile>(find.widgetWithText(PdThemeTile, 'Light')).selected, isTrue);
      expect(tester.widget<PdThemeTile>(find.widgetWithText(PdThemeTile, 'Auto')).selected, isFalse);

      final h2 = Harness()..wall = const WallpaperAccent(
        darkAccent: Color(0xFFB4C5FF),
        onDarkAccent: Color(0xFF1A2D60),
        lightAccent: Color(0xFF4A5C92),
        onLightAccent: Color(0xFFFFFFFF),
      );
      await tester.pumpWidget(h2.app(const P9LiveScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Wallpaper colours'), findsOneWidget);
      await tester.tap(switchIn('Wallpaper colours'));
      await tester.pumpAndSettle();
      expect(h2.prefs.get(SettingsPrefs.wallpaperColours), isTrue);
    });

    testWidgets('about shows the installed version', (tester) async {
      await big(tester);
      final h = Harness();
      await tester.pumpWidget(h.app(const P9LiveScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Playdown 1.1.0'), findsOneWidget);
      expect(find.text('Build 1000014'), findsOneWidget);
      await tester.tap(find.text('Open-source licences'));
      await tester.pumpAndSettle();
      expect(find.byType(LicensePage), findsOneWidget);
    });

    testWidgets('muted projects: page lists every project, switches persist as (computer, root)', (tester) async {
      allowRiverpodResume();
      await big(tester);
      final h = Harness();
      await tester.pumpWidget(h.app(const P9LiveScreen()));
      await tester.pumpAndSettle();
      expect(find.text('None'), findsOneWidget);
      await tester.tap(find.text('Muted projects'));
      await tester.pumpAndSettle();
      expect(find.byType(MutedProjectsPage), findsOneWidget);
      expect(find.text('MacBook Kerja'), findsOneWidget);
      expect(find.text('web-app'), findsOneWidget);
      expect(find.text('~/work/web-app'), findsOneWidget);
      await tester.tap(find.descendant(of: find.byKey(const ValueKey('mute:a:/Users/me/work/web-app')), matching: find.byType(PdSwitch)));
      await tester.pumpAndSettle();
      expect(MutedProjects(h.prefs).isMuted('a', '/Users/me/work/web-app/'), isTrue);
      expect(h.prefs.get(SettingsPrefs.mutedProjects), {
        'a': ['/Users/me/work/web-app'],
      });
      // Back: the row says 1 muted.
      await tester.tap(find.byIcon(Icons.arrow_back).first);
      await tester.pumpAndSettle();
      expect(find.text('1 muted'), findsOneWidget);
    });

    testWidgets('Terminal & editor page writes the prefs the terminal and the editor read', (tester) async {
      await big(tester);
      final h = Harness();
      await tester.pumpWidget(h.app(const P9LiveScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Terminal & editor'));
      await tester.pumpAndSettle();
      expect(find.byType(PhoneTerminalEditorPage), findsOneWidget);
      expect(find.text('13 px'), findsNWidgets(2));
      await tester.tap(find.text('Bar'));
      await tester.tap(switchIn('Vibrate on bell'));
      await tester.tap(find.text('4'));
      await tester.tap(switchIn('Save automatically'));
      await tester.pumpAndSettle();
      expect(h.prefs.get(TerminalPrefs.cursor), TerminalCursor.bar);
      expect(h.prefs.get(TerminalPrefs.vibrateOnBell), isFalse);
      expect(h.prefs.get(SettingsEditorPrefs.tabSize), 4);
      expect(h.prefs.get(SettingsEditorPrefs.autoSave), isTrue);
      // Slider: the far right is 20 px.
      final slider = find.byType(PdValueSlider).first;
      await tester.tapAt(tester.getTopRight(slider) + const Offset(-1, 10));
      await tester.pumpAndSettle();
      expect(h.prefs.get(TerminalPrefs.textSize), 20);
      expect(find.text('20 px'), findsOneWidget);
    });

    testWidgets('extra keys editor: remove, add, reset', (tester) async {
      await big(tester);
      final h = Harness();
      await tester.pumpWidget(h.app(const PhoneTerminalEditorPage()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(find.text('Keys row'), findsOneWidget);
      await tester.tap(find.descendant(of: find.byKey(const ValueKey('keys-on-row')), matching: find.text('esc')));
      await tester.pumpAndSettle();
      expect(h.prefs.get(TerminalPrefs.keys), ['tab', 'ctrl', 'alt', '↑', '↓', '←', '→', '^C']);
      await tester.tap(find.descendant(of: find.byKey(const ValueKey('keys-more')), matching: find.text('home')));
      await tester.pumpAndSettle();
      expect(h.prefs.get(TerminalPrefs.keys)!.last, 'home');
      await tester.tap(find.text('Reset to default'));
      await tester.pumpAndSettle();
      expect(h.prefs.has(TerminalPrefs.keys), isFalse);
    });
  });

  group('T6 live', () {
    const tablet = Size(1160, 700);

    testWidgets('category values are live; sections work', (tester) async {
      await big(tester, size: tablet);
      final h = Harness()..platform.notify = true;
      await MutedProjects(h.prefs).setMuted('a', '/Users/me/oss/playdown', true);
      await tester.pumpWidget(h.app(const T6LiveScreen(), size: tablet));
      await tester.pumpAndSettle();
      expect(find.text('2 of 3'), findsOneWidget);
      expect(find.text('1.1.0'), findsOneWidget);
      expect(find.text('on'), findsOneWidget);
      // Muted projects category value = 1.
      expect(find.descendant(of: find.widgetWithText(PdNavRow, 'Muted projects'), matching: find.text('1')), findsOneWidget);
      await tester.tap(find.text('Dimmed'));
      await tester.pumpAndSettle();
      expect(h.prefs.get(SettingsPrefs.theme), ThemeChoice.dimmed);

      await tester.tap(find.text('Muted projects'));
      await tester.pumpAndSettle();
      expect(find.text('playdown'), findsOneWidget);
      expect(tester.widget<PdSwitch>(find.descendant(of: find.byKey(const ValueKey('mute:a:/Users/me/oss/playdown')), matching: find.byType(PdSwitch))).value, isTrue);

      await tester.tap(find.text('Notifications'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('t6-notify-off')), findsNothing);
      await tester.tap(switchIn('Needs you'));
      await tester.pumpAndSettle();
      expect(h.prefs.get(SettingsPrefs.notifyNeedsYou), isFalse);

      await tester.tap(find.text('Staying connected'));
      await tester.pumpAndSettle();
      expect(find.text('2 of 3 computers connected now'), findsOneWidget);
      expect(find.byKey(const ValueKey('t6-battery')), findsOneWidget);

      await tester.tap(find.text('About'));
      await tester.pumpAndSettle();
      expect(find.text('Playdown 1.1.0'), findsOneWidget);
    });

    testWidgets('T6 / T6b: a tap on a switch row text toggles it and the row reads as a toggle', (tester) async {
      await big(tester, size: tablet);
      final sem = tester.ensureSemantics();
      final h = Harness()..platform.notify = true;
      await tester.pumpWidget(h.app(const T6LiveScreen(), size: tablet));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Notifications'));
      await tester.pumpAndSettle();
      expect(tester.getSemantics(find.text('Needs you')), containsSemantics(hasToggledState: true, isToggled: true));
      await tester.tap(find.text('Needs you'));
      await tester.pumpAndSettle();
      expect(h.prefs.get(SettingsPrefs.notifyNeedsYou), isFalse);
      expect(tester.getSemantics(find.text('Needs you')), containsSemantics(hasToggledState: true, isToggled: false));

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(h.app(const T6bLiveScreen(), size: tablet));
      await tester.pumpAndSettle();
      expect(tester.getSemantics(find.text('Wrap long lines')), containsSemantics(hasToggledState: true, isToggled: true));
      await tester.tap(find.text('Wrap long lines'));
      await tester.pumpAndSettle();
      expect(h.prefs.get(SettingsEditorPrefs.wrap), isFalse);
      expect(tester.getSemantics(find.text('Wrap long lines')), containsSemantics(hasToggledState: true, isToggled: false));
      sem.dispose();
    });

    testWidgets('T6b sections write the prefs; live key row is the tablet one', (tester) async {
      await big(tester, size: tablet);
      final h = Harness();
      await tester.pumpWidget(h.app(const T6bLiveScreen(), size: tablet));
      await tester.pumpAndSettle();
      // Tablet default row: ctrl esc tab ↑ ↓ ^C (+ Edit).
      expect(find.byType(PdKbd), findsNWidgets(TerminalPrefs.tabletKeys.length + 1));
      await tester.tap(find.text('Line'));
      await tester.tap(switchIn('Wrap long lines'));
      await tester.tap(switchIn('Open Markdown as preview'));
      await tester.pumpAndSettle();
      expect(h.prefs.get(TerminalPrefs.cursor), TerminalCursor.line);
      expect(h.prefs.get(SettingsEditorPrefs.wrap), isFalse);
      expect(h.prefs.get(SettingsEditorPrefs.markdownPreview), isFalse);
    });
  });

  group('mock mode (goldens, gallery)', () {
    testWidgets('mockup values without any override; Turn on works', (tester) async {
      allowRiverpodResume();
      await big(tester);
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(theme: buildPdTheme(), home: const P9LiveScreen()),
      ));
      await tester.pumpAndSettle();
      expect(find.text('2 muted'), findsOneWidget);
      expect(find.text('2 of 3 computers connected now'), findsOneWidget);
      expect(find.text('Playdown 1.0.0'), findsOneWidget);
      expect(find.text('Build 1000001'), findsOneWidget);
      await tester.tap(find.text('Turn on'));
      await tester.pumpAndSettle();
      expect(find.text('Notifications are off'), findsNothing);
      expect(find.byWidgetPredicate((w) => w is Opacity && w.opacity < .5), findsNothing);
      // Muted page shows the design's two projects; unmuting one keeps the other.
      await tester.tap(find.text('Muted projects'));
      await tester.pumpAndSettle();
      expect(find.text('api-gateway'), findsOneWidget);
      expect(find.text('dotfiles'), findsOneWidget);
      await tester.tap(find.descendant(of: find.byKey(const ValueKey('mute:macbook:/mock/api-gateway')), matching: find.byType(PdSwitch)));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.arrow_back).first);
      await tester.pumpAndSettle();
      expect(find.text('1 muted'), findsOneWidget);
    });
  });

  // REL-2 / D-15: on iOS the app posts no system notifications.
  group('iOS: in-app alerts only', () {
    testWidgets('P9: no "off" card, switches enabled, no lock-screen row, no Keep connected switch', (tester) async {
      await big(tester);
      final h = Harness()..systemNotifications = false;
      await tester.pumpWidget(h.app(const P9LiveScreen()));
      await tester.pumpAndSettle();
      expect(h.platform.notify, isFalse, reason: 'the system permission is off');
      expect(find.byKey(const ValueKey('p9-notify-off')), findsNothing);
      expect(tester.widget<PdSwitch>(switchIn('Needs you')).onChanged, isNotNull);
      expect(tester.widget<PdSwitch>(switchIn('Finished')).onChanged, isNotNull);
      expect(find.text('Details on the lock screen'), findsNothing);
      expect(find.text(inAppOnlyNotificationsHelp), findsOneWidget);
      expect(find.text('Keep connected in the background'), findsNothing);
      expect(find.text(inAppOnlyStayingConnected('iPhone')), findsOneWidget);
      expect(find.byKey(const ValueKey('p9-battery')), findsNothing);
      await tester.tap(switchIn('Needs you'));
      await tester.pumpAndSettle();
      expect(h.prefs.get(SettingsPrefs.notifyNeedsYou), isFalse, reason: 'the switch drives the in-app banners');
      expect(h.platform.askCount, 0, reason: 'never the system dialog');
    });

    testWidgets('T6: Notifications without the lock-screen row; Staying connected is one line', (tester) async {
      const tablet = Size(1160, 700);
      await big(tester, size: tablet);
      final h = Harness()..systemNotifications = false;
      await tester.pumpWidget(h.app(const T6LiveScreen(), size: tablet));
      await tester.pumpAndSettle();
      expect(find.text('on'), findsOneWidget, reason: 'category value: in-app alerts are on');
      await tester.tap(find.text('Notifications'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('t6-notify-off')), findsNothing);
      expect(find.text('Details on the lock screen'), findsNothing);
      expect(find.text(inAppOnlyNotificationsHelp), findsOneWidget);
      await tester.tap(find.text('Staying connected'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('t6-in-app-only')), findsOneWidget);
      expect(find.text(inAppOnlyStayingConnected('iPad')), findsOneWidget);
      expect(find.text('Keep connected in the background'), findsNothing);
    });

    test('settingsNotifyProvider is true whatever the permission; Android keeps the permission', () async {
      final h = Harness()..systemNotifications = false;
      final c = ProviderContainer(overrides: h.overrides);
      addTearDown(c.dispose);
      expect(c.read(settingsNotifyProvider), isTrue);
      expect(c.read(inAppAlertsOnlyProvider), isTrue);

      final a = Harness();
      final c2 = ProviderContainer(overrides: a.overrides);
      addTearDown(c2.dispose);
      expect(c2.read(inAppAlertsOnlyProvider), isFalse);
    });
  });
}
