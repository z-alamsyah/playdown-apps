// Settings data (SET-1, SET-2, SET-3): muted projects as (computer, root),
// prefs defaults, the battery channel calls with their fallbacks, the
// installed version, the text-size scale, and the janitor for forgotten
// computers.
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/computers/data/computer.dart';
import 'package:playdown_mobile/features/computers/data/store.dart';
import 'package:playdown_mobile/features/computers/ui/wiring.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/settings/settings.dart';
import 'package:playdown_mobile/platform/fake_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SettingsPrefs', () {
    test('defaults are the mockup P9', () {
      final p = MemoryPrefsStore();
      expect(p.get(SettingsPrefs.notifyNeedsYou), isTrue);
      expect(p.get(SettingsPrefs.notifyFinished), isTrue);
      expect(p.get(SettingsPrefs.lockScreenDetails), isFalse);
      expect(p.get(SettingsPrefs.keepConnected), isTrue);
      expect(p.get(SettingsPrefs.theme), ThemeChoice.auto);
      expect(p.get(SettingsPrefs.wallpaperColours), isFalse);
      expect(p.get(SettingsEditorPrefs.textSize), 13);
      expect(p.get(SettingsEditorPrefs.tabSize), 2);
      expect(p.get(SettingsEditorPrefs.markdownPreview), isTrue);
    });
  });

  group('MutedProjects', () {
    test('keyed by computer + root; trailing slashes are the same root', () async {
      final prefs = MemoryPrefsStore();
      final m = MutedProjects(prefs);
      await m.setMuted('a', '/Users/me/web-app/', true);
      expect(m.isMuted('a', '/Users/me/web-app'), isTrue);
      expect(m.isMuted('b', '/Users/me/web-app'), isFalse, reason: 'same folder on another computer');
      await m.setMuted('b', '/Users/me/web-app', true);
      await m.setMuted('a', '/Users/me/api', true);
      expect(m.count, 3);
      expect(m.of('a'), ['/Users/me/web-app', '/Users/me/api']);
      expect(m.all, contains(const MutedProject('b', '/Users/me/web-app/')));
      await m.setMuted('a', '/Users/me/web-app', false);
      expect(m.of('a'), ['/Users/me/api']);
      // Kept across a reopen (the store's JSON).
      final again = MutedProjects(MemoryPrefsStore({'settings.mutedProjects': prefs.get(SettingsPrefs.mutedProjects)}));
      expect(again.isMuted('a', '/Users/me/api'), isTrue);
      expect(again.isMuted('b', '/Users/me/web-app'), isTrue);
    });

    test('a muting twice writes nothing; forget / retain drop computers', () async {
      final prefs = MemoryPrefsStore();
      final m = MutedProjects(prefs);
      var writes = 0;
      prefs.changes().listen((_) => writes++);
      await m.setMuted('a', '/x', true);
      await m.setMuted('a', '/x/', true);
      expect(writes, 1);
      await m.setMuted('b', '/y', true);
      await m.setMuted('c', '/z', true);
      await m.forgetComputer('b');
      expect(m.of('b'), isEmpty);
      await m.retain({'a'});
      expect(prefs.get(SettingsPrefs.mutedProjects).keys, ['a']);
      await m.setMuted('a', '/x', false);
      expect(prefs.get(SettingsPrefs.mutedProjects), isEmpty);
    });

    test('the janitor drops the mutes of forgotten computers (live)', () async {
      final prefs = MemoryPrefsStore({
        'settings.mutedProjects': {
          'a': ['/x'],
          'gone': ['/y'],
        },
      });
      final store = JsonComputerStore.memory(computers: [
        SavedComputer(id: 'a', name: 'A', addrs: const [], access: 'full', added: DateTime(2026)),
      ]);
      final c = ProviderContainer(overrides: [
        prefsStoreProvider.overrideWithValue(prefs),
        computerStoreSeamProvider.overrideWithValue(store),
      ]);
      addTearDown(c.dispose);
      // main.dart keeps it alive with a listener.
      c.listen(mutedProjectsJanitorProvider, (_, _) {});
      await prefs.flush();
      await Future<void>.delayed(Duration.zero);
      expect(prefs.get(SettingsPrefs.mutedProjects).keys, ['a']);
      // Forgetting a computer later drops its mutes too.
      await store.forget('a');
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      await prefs.flush();
      expect(prefs.get(SettingsPrefs.mutedProjects), isEmpty);
    });
  });

  group('ChannelSettingsPlatform', () {
    const ch = MethodChannel('pd/platform');
    final calls = <String>[];

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, null);
      calls.clear();
    });

    void handle(Object? Function(MethodCall c) f) =>
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, (c) async {
          calls.add(c.method);
          return f(c);
        });

    test('battery calls on the pd/platform channel', () async {
      handle((c) => switch (c.method) {
        'batteryUnrestricted' => false,
        'openBatterySettings' => true,
        _ => null,
      });
      final p = ChannelSettingsPlatform(android: true);
      expect(await p.batteryUnrestricted(), isFalse);
      expect(await p.openBatterySettings(), isTrue);
      expect(calls, ['batteryUnrestricted', 'openBatterySettings']);
      expect(p.hasBatterySettings, isTrue);
    });

    test('an older channel: battery unknown, opening falls back to the notification settings', () async {
      handle((c) => throw MissingPluginException());
      final fallback = FakePdPlatform();
      final p = ChannelSettingsPlatform(android: true, fallback: fallback);
      expect(await p.batteryUnrestricted(), isNull);
      expect(await p.openBatterySettings(), isTrue);
      expect(fallback.settingsOpened, 1);
    });

    test('not Android: nothing to offer', () async {
      final p = ChannelSettingsPlatform(android: false);
      expect(p.hasBatterySettings, isFalse);
      expect(p.mayHaveWallpaperColours, isFalse);
      expect(await p.batteryUnrestricted(), isTrue);
      expect(await p.openBatterySettings(), isFalse);
      expect(calls, isEmpty);
    });
  });

  group('wallpaper', () {
    test('no dynamic colours (tests, before Android 12): null', () async {
      expect(await const DynamicColorAccentSource().read(), isNull);
    });
  });

  group('about', () {
    test('AppVersion texts', () {
      const v = AppVersion('1.1.0', '1000014');
      expect(v.title, 'Playdown 1.1.0');
      expect(v.subtitle, 'Build 1000014');
      expect(const AppVersion('1.1.0', '').subtitle, isNull);
    });

    test('live about line from the installed package; fallback without one', () async {
      final store = JsonComputerStore.memory();
      ProviderContainer make(AppVersion? v) => ProviderContainer(overrides: [
        computerStoreSeamProvider.overrideWithValue(store),
        appVersionReaderProvider.overrideWithValue(() async => v),
      ]);
      final c = make(const AppVersion('2.0.0', '2000001'));
      addTearDown(c.dispose);
      await c.read(appVersionProvider.future);
      expect(c.read(aboutLineProvider), ('Playdown 2.0.0', 'Build 2000001'));
      expect(c.read(versionShortProvider), '2.0.0');
      final d = make(null);
      addTearDown(d.dispose);
      await d.read(appVersionProvider.future);
      expect(d.read(aboutLineProvider), ('Playdown', null));
    });

    test('mock mode: the design values', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(c.read(aboutLineProvider), ('Playdown 1.0.0', 'Build 1000001'));
      expect(c.read(keepConnectedSummaryProvider), '2 of 3 computers connected now');
      expect(c.read(mutedSummaryProvider), '2 muted');
      expect(c.read(notificationsSummaryProvider), 'on');
    });
  });

  group('texts', () {
    test('keep connected count', () {
      expect(keepConnectedText(2, 3), '2 of 3 computers connected now');
      expect(keepConnectedText(1, 1), '1 of 1 computer connected now');
      expect(keepConnectedText(0, 0), 'No computers paired yet');
    });

    test('text-size scale: 13 px is the design\'s 30%, ends are 8 and 20', () {
      expect(TextSizeScale.toSlider(13), closeTo(.3, 1e-9));
      expect(TextSizeScale.toSlider(8), 0);
      expect(TextSizeScale.toSlider(20), 1);
      for (var px = 8; px <= 20; px++) {
        expect(TextSizeScale.fromSlider(TextSizeScale.toSlider(px)), px);
      }
      expect(TextSizeScale.fromSlider(-1), 8);
      expect(TextSizeScale.fromSlider(2), 20);
      expect(TextSizeScale.label(13), '13 px');
    });
  });
}
