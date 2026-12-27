// Appearance (SET-3): the theme choice is a preference, Auto follows the
// clock (rechecked every 60 s and on resume), wallpaper colours replace the
// accent, and PdThemeHost applies the palette to the running app.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/settings/data/settings_prefs.dart';
import 'package:playdown_mobile/features/settings/theme/appearance.dart';
import 'package:playdown_mobile/features/settings/theme/palettes.dart';
import 'package:playdown_mobile/features/settings/theme/schedule.dart';
import 'package:playdown_mobile/features/settings/theme/theme_host.dart';
import 'package:playdown_mobile/features/settings/theme/themed_color.dart';
import 'package:playdown_mobile/features/settings/theme/wallpaper.dart';

String hex(Color c) => '#${c.toARGB32().toRadixString(16).padLeft(8, '0')}';

const accent = WallpaperAccent(
  darkAccent: Color(0xFFB4C5FF),
  onDarkAccent: Color(0xFF1A2D60),
  lightAccent: Color(0xFF4A5C92),
  onLightAccent: Color(0xFFFFFFFF),
);

class _Clock {
  _Clock(this.now);
  DateTime now;
  DateTime call() => now;
}

void main() {
  tearDown(() => PdPaletteRuntime.apply(null));

  group('providers', () {
    late MemoryPrefsStore prefs;
    late _Clock clock;
    late ProviderContainer c;

    ProviderContainer make({WallpaperAccent? wall}) => ProviderContainer(
      overrides: [
        prefsStoreProvider.overrideWithValue(prefs),
        themeFollowsSettingsProvider.overrideWithValue(true),
        themeClockProvider.overrideWithValue(clock.call),
        wallpaperAccentSourceProvider.overrideWithValue(FixedAccentSource(wall)),
      ],
    );

    setUp(() {
      prefs = MemoryPrefsStore();
      clock = _Clock(DateTime(2026, 12, 25, 9));
    });
    tearDown(() => c.dispose());

    test('default is Auto: 09:00 is Dimmed', () {
      c = make();
      expect(c.read(themeChoiceProvider), ThemeChoice.auto);
      expect(c.read(effectiveThemeProvider), PdThemeName.dimmed);
      expect(c.read(activePaletteProvider), same(PdPalettes.dimmed));
      expect(c.read(activeThemeDataProvider).brightness, Brightness.dark);
    });

    test('a picked theme is stored and applies at once', () async {
      c = make();
      c.listen(activePaletteProvider, (_, _) {});
      await prefs.set(SettingsPrefs.theme, ThemeChoice.light);
      expect(prefs.get(SettingsPrefs.theme), ThemeChoice.light);
      expect(c.read(activePaletteProvider), same(PdPalettes.light));
      expect(c.read(activeThemeDataProvider).brightness, Brightness.light);
      await prefs.set(SettingsPrefs.theme, ThemeChoice.dark);
      expect(c.read(activePaletteProvider), same(PdPalettes.dark));
    });

    test('a reopened store keeps the choice', () async {
      final store = MemoryPrefsStore({'settings.theme': 'dimmed'});
      c = ProviderContainer(overrides: [prefsStoreProvider.overrideWithValue(store), themeFollowsSettingsProvider.overrideWithValue(true), themeClockProvider.overrideWithValue(clock.call)]);
      expect(c.read(themeChoiceProvider), ThemeChoice.dimmed);
    });

    test('recheck follows the clock while on Auto', () {
      c = make();
      c.listen(effectiveThemeProvider, (_, _) {});
      expect(c.read(effectiveThemeProvider), PdThemeName.dimmed);
      clock.now = DateTime(2026, 12, 25, 10, 1);
      c.read(effectiveThemeProvider.notifier).recheck();
      expect(c.read(effectiveThemeProvider), PdThemeName.light);
      clock.now = DateTime(2026, 12, 25, 18);
      c.read(effectiveThemeProvider.notifier).recheck();
      expect(c.read(effectiveThemeProvider), PdThemeName.dark);
    });

    test('wallpaper colours replace the accent when on and available', () async {
      c = make(wall: accent);
      c.listen(activePaletteProvider, (_, _) {});
      await c.read(wallpaperAccentProvider.future);
      expect(c.read(activePaletteProvider), same(PdPalettes.dimmed), reason: 'off by default');
      await prefs.set(SettingsPrefs.wallpaperColours, true);
      final p = c.read(activePaletteProvider);
      expect(p.accentFromWallpaper, isTrue);
      expect(hex(p[PdTone.primary]), hex(accent.darkAccent));
      expect(hex(p[PdTone.bg]), hex(PdPalettes.dimmed[PdTone.bg]));
      await prefs.set(SettingsPrefs.theme, ThemeChoice.light);
      expect(hex(c.read(activePaletteProvider)[PdTone.primary]), hex(accent.lightAccent));
      expect(hex(c.read(activeThemeDataProvider).colorScheme.primary), hex(accent.lightAccent));
    });

    test('no wallpaper colours on this phone: the theme keeps its accent', () async {
      c = make();
      await prefs.set(SettingsPrefs.wallpaperColours, true);
      await c.read(wallpaperAccentProvider.future);
      expect(c.read(activePaletteProvider), same(PdPalettes.dimmed));
    });
  });

  test('not live (goldens, other tests): always the dark mockup palette', () async {
    final prefs = MemoryPrefsStore({'settings.theme': 'light'});
    final c = ProviderContainer(overrides: [prefsStoreProvider.overrideWithValue(prefs)]);
    addTearDown(c.dispose);
    expect(c.read(activePaletteProvider), same(PdPalettes.dark));
  });

  group('Auto timer', () {
    testWidgets('Auto switches at the schedule (fake clock, 60 s recheck)', (tester) async {
      final clock = _Clock(DateTime(2026, 12, 25, 9, 59, 30));
      final c = ProviderContainer(
        overrides: [
          prefsStoreProvider.overrideWithValue(MemoryPrefsStore()),
          themeFollowsSettingsProvider.overrideWithValue(true),
          themeClockProvider.overrideWithValue(clock.call),
        ],
      );
      addTearDown(c.dispose);
      final seen = <PdThemeName>[];
      c.listen(effectiveThemeProvider, (_, n) => seen.add(n), fireImmediately: true);
      expect(seen, [PdThemeName.dimmed]);
      clock.now = DateTime(2026, 12, 25, 10, 0, 30);
      await tester.pump(autoThemeRecheck);
      expect(seen, [PdThemeName.dimmed], reason: '10:00 is still dimmed');
      clock.now = DateTime(2026, 12, 25, 10, 1, 30);
      await tester.pump(autoThemeRecheck);
      expect(seen, [PdThemeName.dimmed, PdThemeName.light]);
      // A fixed choice stops following the clock.
      await c.read(prefsStoreProvider).set(SettingsPrefs.theme, ThemeChoice.dark);
      expect(c.read(effectiveThemeProvider), PdThemeName.dark);
      clock.now = DateTime(2026, 12, 25, 12);
      await tester.pump(autoThemeRecheck);
      expect(c.read(effectiveThemeProvider), PdThemeName.dark);
    });
  });

  group('PdThemeHost', () {
    testWidgets('applies the palette before the first frame and repaints on a change', (tester) async {
      final prefs = MemoryPrefsStore({'settings.theme': 'light'});
      var repaints = 0;
      const box = PdThemeColor(PdTone.bg, 0xFF0D1117);
      ThemeData? seen;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [prefsStoreProvider.overrideWithValue(prefs), themeFollowsSettingsProvider.overrideWithValue(true)],
          child: PdThemeHost(
            applySystemBars: false,
            repaint: () => repaints++,
            builder: (context, theme, mode) {
              seen = theme;
              return MaterialApp(theme: theme, darkTheme: theme, themeMode: mode, home: const ColoredBox(color: box));
            },
          ),
        ),
      );
      expect(PdPaletteRuntime.current, same(PdPalettes.light));
      expect(hex(box), '#ffffffff');
      expect(seen!.brightness, Brightness.light);
      expect(repaints, 0, reason: 'the first frame is drawn with the right palette');

      await prefs.set(SettingsPrefs.theme, ThemeChoice.dimmed);
      await tester.pump();
      expect(PdPaletteRuntime.current, same(PdPalettes.dimmed));
      expect(repaints, 1);
      expect(seen!.brightness, Brightness.dark);

      // Dark = the built-in values: the runtime is cleared.
      await prefs.set(SettingsPrefs.theme, ThemeChoice.dark);
      await tester.pump();
      expect(PdPaletteRuntime.current, isNull);
      expect(hex(box), '#ff0d1117');
      expect(repaints, 2);
    });

    testWidgets('sets the system bars for the palette', (tester) async {
      final calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        calls.add(call);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            prefsStoreProvider.overrideWithValue(MemoryPrefsStore({'settings.theme': 'light'})),
            themeFollowsSettingsProvider.overrideWithValue(true),
          ],
          child: PdThemeHost(
            builder: (context, theme, mode) => MaterialApp(
              theme: theme,
              darkTheme: theme,
              themeMode: mode,
              builder: (context, child) => PdSystemBars(child: child!),
              home: const SizedBox.expand(),
            ),
          ),
        ),
      );
      await tester.pump();
      final style = calls.lastWhere((c) => c.method == 'SystemChrome.setSystemUIOverlayStyle').arguments as Map;
      // PdSystemBars has the last word over MaterialApp's own style.
      expect(style['statusBarIconBrightness'], 'Brightness.dark');
      expect(style['systemNavigationBarIconBrightness'], 'Brightness.dark');
      expect(style['systemNavigationBarColor'], 0, reason: 'transparent, edge-to-edge');
      expect(systemBarsFor(PdPalettes.dimmed).statusBarIconBrightness, Brightness.light);
    });

    testWidgets('resume rechecks Auto', (tester) async {
      final clock = _Clock(DateTime(2026, 12, 25, 17, 59));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            prefsStoreProvider.overrideWithValue(MemoryPrefsStore()),
            themeFollowsSettingsProvider.overrideWithValue(true),
            themeClockProvider.overrideWithValue(clock.call),
          ],
          child: PdThemeHost(
            applySystemBars: false,
            repaint: () {},
            builder: (context, theme, mode) => MaterialApp(theme: theme, home: const SizedBox()),
          ),
        ),
      );
      expect(PdPaletteRuntime.current, same(PdPalettes.dimmed));
      clock.now = DateTime(2026, 12, 25, 18, 0, 5);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(PdPaletteRuntime.current, isNull, reason: '18:00 is dark (the built-in values)');
    });
  });
}
