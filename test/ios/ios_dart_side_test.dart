// REL-2 / D-15 on the Dart side, as the app runs on iOS:
//  - Settings hide "Open battery settings" and "Wallpaper colours";
//  - alerts and the background service use the in-app-only stand-ins
//    (NoAlertsPlatform, NoBackgroundService) and the migration reads nothing;
//  - the Swift fixed answers, put on a mock channel, give the real channel
//    wrappers exactly the results of those stand-ins (so an iOS build that
//    did call the channels would behave the same).
//
// The mock channels answer from the Swift source itself (support/sources.dart
// parses PdIosPolicy), so this follows the Swift file.
//
// Owner: W7-B.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/alerts/alerts.dart' show AlertKind, AlertPost;
import 'package:playdown_mobile/features/alerts/platform/alerts_platform_providers.dart';
import 'package:playdown_mobile/features/background/background_providers.dart';
import 'package:playdown_mobile/features/migration/tauri_source.dart';
import 'package:playdown_mobile/features/settings/settings.dart';
import 'package:playdown_mobile/platform/fake_platform.dart';
import 'package:playdown_mobile/platform/platform.dart';

import 'support/sources.dart';

/// A channel answering like the Swift plugin (fixed answers + the two real
/// pd/alerts methods), recording the calls.
class SwiftLikeChannel {
  SwiftLikeChannel(this.name, this.swift) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, _answer);
  }

  final String name;
  final SwiftChannels swift;
  final calls = <String>[];
  late final channel = MethodChannel(name);

  void dispose() =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);

  Future<Object?> _answer(MethodCall call) async {
    calls.add(call.method);
    if (name == 'pd/alerts' && call.method == 'service') return !((call.arguments as Map)['on'] as bool);
    if (name == 'pd/alerts' && call.method == 'appVisible') return true; // on screen in a test
    final fixed = swift.fixed[name]?[call.method];
    if (fixed == null) throw MissingPluginException('${call.method} not answered on iOS');
    return switch (fixed) {
      'null' => null,
      'true' => true,
      'false' => false,
      '[]' => <Object?>[],
      _ when fixed.startsWith('"') => fixed.substring(1, fixed.length - 1),
      _ => throw StateError('unknown fixed answer $fixed'),
    };
  }
}

const _post = AlertPost(
  key: 'studio/c1',
  kind: AlertKind.needsYou,
  title: 'Needs you — main · studio',
  text: 'Allow Bash?',
  publicTitle: 'Playdown',
  publicText: 'A session needs you',
  lockVisible: false,
  computer: 'studio',
  ws: 'main',
  session: 'c1',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final swift = SwiftChannels.read(swiftAppDelegate());

  group('Settings rows hidden on iOS (REL-2)', () {
    test('the settings platform answers without the channel', () async {
      final ch = SwiftLikeChannel('pd/platform', swift);
      addTearDown(ch.dispose);
      final fallback = FakePdPlatform();
      final p = ChannelSettingsPlatform(channel: ch.channel, fallback: fallback, android: false);
      expect(p.hasBatterySettings, isFalse);
      expect(p.mayHaveWallpaperColours, isFalse);
      expect(await p.batteryUnrestricted(), isTrue);
      expect(await p.openBatterySettings(), isFalse);
      expect(ch.calls, isEmpty);
      expect(fallback.settingsOpened, 0, reason: 'no notification-settings detour on iOS');
    });

    test('the Swift battery answers agree with the Dart iOS answers', () async {
      final ch = SwiftLikeChannel('pd/platform', swift);
      addTearDown(ch.dispose);
      expect(await ch.channel.invokeMethod<bool>('batteryUnrestricted'), isTrue);
      expect(await ch.channel.invokeMethod<bool>('openBatterySettings'), isFalse);
    });

    test('battery note and wallpaper row are hidden; the battery note shows on Android', () {
      ProviderContainer make(SettingsPlatform p) => ProviderContainer(
        overrides: [settingsLiveProvider.overrideWithValue(true), settingsPlatformProvider.overrideWithValue(p)],
      );
      final ios = make(ChannelSettingsPlatform(android: false));
      addTearDown(ios.dispose);
      expect(ios.read(batteryNoteVisibleProvider), isFalse);
      expect(ios.read(wallpaperRowVisibleProvider), isFalse);

      final android = make(FakeSettingsPlatform(unrestricted: false));
      addTearDown(android.dispose);
      expect(android.read(batteryNoteVisibleProvider), isTrue, reason: 'control: Android with Keep connected on');
    });
  });

  group('alerts and background are in-app only on iOS (D-15)', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.iOS);
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('providers pick the stand-ins', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(c.read(alertsPlatformSupportedProvider), isFalse);
      expect(c.read(alertsPlatformProvider), isA<NoAlertsPlatform>());
      expect(c.read(backgroundSupportedProvider), isFalse);
      expect(c.read(backgroundServiceProvider), isA<NoBackgroundService>());
    });

    test('Swift pd/alerts answers through ChannelAlertsPlatform = NoAlertsPlatform', () async {
      final ch = SwiftLikeChannel('pd/alerts', swift);
      addTearDown(ch.dispose);
      final viaSwift = ChannelAlertsPlatform(channel: ch.channel);
      const standIn = NoAlertsPlatform();

      expect(await viaSwift.postAlert(_post), await standIn.postAlert(_post));
      expect(await viaSwift.postAlert(_post), PostOutcome.unavailable);
      await viaSwift.cancel('studio/c1');
      await viaSwift.cancelAll();
      expect(await viaSwift.active(), await standIn.active());
      expect(await viaSwift.canPost(), await standIn.canPost());
      expect(await viaSwift.serviceRunning(), await standIn.serviceRunning());
      expect(await viaSwift.takeOpen(), await standIn.takeOpen());
      for (final on in [true, false]) {
        expect(await viaSwift.set(on: on, text: 'Watching 1 computer', count: 1),
            await standIn.set(on: on, text: '', count: 0), reason: 'service on=$on');
      }
      // Every call reached a defined iOS answer (no MissingPluginException swallowed).
      expect(ch.calls, containsAll(['postAlert', 'cancelAlert', 'cancelAllAlerts', 'activeAlerts', 'canPostAlerts',
          'serviceRunning', 'takeOpen', 'service']));
    });

    test('Swift `service` through ChannelBackgroundService = NoBackgroundService', () async {
      final ch = SwiftLikeChannel('pd/alerts', swift);
      addTearDown(ch.dispose);
      final viaSwift = ChannelBackgroundService(channel: ch.channel);
      const standIn = NoBackgroundService();
      for (final on in [true, false]) {
        expect(await viaSwift.set(on: on, text: 'Watching 2 computers', count: 2),
            await standIn.set(on: on, text: '', count: 0), reason: 'on=$on');
      }
    });
  });

  group('migration reads nothing on iOS (REL-1 is Android only)', () {
    test('the Dart source does not call the channel on iOS', () async {
      final ch = SwiftLikeChannel('pd/migration', swift);
      addTearDown(ch.dispose);
      final src = ChannelTauriSource(channel: ch.channel, android: false, fallback: () async => null);
      expect(await src.read(), isNull);
      expect(await src.drop(TauriFiles.all.toList()), isEmpty);
      expect(ch.calls, isEmpty);
    });

    test('the Swift pd/migration answers mean "nothing" to the Android code path too', () async {
      final ch = SwiftLikeChannel('pd/migration', swift);
      addTearDown(ch.dispose);
      var fellBack = false;
      final src = ChannelTauriSource(channel: ch.channel, android: true, fallback: () async {
        fellBack = true;
        return null;
      });
      expect(await src.read(), isNull);
      expect(await src.drop(TauriFiles.all.toList()), isEmpty);
      expect(fellBack, isFalse, reason: 'a definite answer, not a missing plugin');
      expect(ch.calls, ['read', 'drop']);
    });
  });

  test('every requestNotify answer the Swift side can give parses to its meaning', () {
    final src = swift.source;
    final start = src.indexOf('static func notifyAnswerBeforeAsking');
    final body = src.substring(start, src.indexOf('// MARK: - END PdIosCore'));
    final answers = {for (final m in RegExp(r'"(\w+)"').allMatches(body)) m.group(1)!};
    expect(answers, {'granted', 'denied', 'permanentlyDenied'});
    expect(parseNotifyAsk('granted'), NotifyAsk.granted);
    expect(parseNotifyAsk('denied'), NotifyAsk.denied);
    expect(parseNotifyAsk('permanentlyDenied'), NotifyAsk.permanentlyDenied);
  });
}
