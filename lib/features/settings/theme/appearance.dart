// What the app looks like right now (SET-3): the theme choice from the
// settings, Auto resolved against the clock, and the wallpaper accent on
// top, giving the one [PdPalette] the app draws with.
//
//   themeChoiceProvider        Auto / Dark / Dimmed / Light (settings.theme)
//   effectiveThemeProvider     the theme shown now; Auto rechecked every 60 s
//                              (and on resume, by PdThemeHost)
//   activePaletteProvider      the palette (+ wallpaper accent when on)
//   activeThemeDataProvider    ThemeData for MaterialApp
//
// Owner: W5-B (settings + theme).

import 'dart:async';

import 'package:flutter/material.dart' show ThemeData;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../prefs/prefs_store.dart';
import '../data/settings_prefs.dart';
import '../data/settings_providers.dart' show settingsLiveProvider;
import 'palettes.dart';
import 'schedule.dart';
import 'theme_data.dart';
import 'wallpaper.dart';

/// The wall clock (tests pass a fake one).
final themeClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// How often Auto looks at the clock (the desktop: 60 s).
const autoThemeRecheck = Duration(seconds: 60);

/// The theme picked on P9 / T6.
final themeChoiceProvider = Provider<ThemeChoice>((ref) => ref.watchPref(SettingsPrefs.theme));

/// Whether "Wallpaper colours" is on.
final wallpaperColoursOnProvider = Provider<bool>((ref) => ref.watchPref(SettingsPrefs.wallpaperColours));

/// The theme shown now ([ThemeChoice.auto] resolved by [themeForTime]).
final effectiveThemeProvider = NotifierProvider<EffectiveTheme, PdThemeName>(EffectiveTheme.new);

class EffectiveTheme extends Notifier<PdThemeName> {
  @override
  PdThemeName build() {
    final choice = ref.watch(themeChoiceProvider);
    final clock = ref.watch(themeClockProvider);
    if (choice == ThemeChoice.auto) {
      final timer = Timer.periodic(autoThemeRecheck, (_) => recheck());
      ref.onDispose(timer.cancel);
    }
    return effectiveTheme(choice, clock());
  }

  /// Looks at the clock again (timer, app resume).
  void recheck() {
    final next = effectiveTheme(ref.read(themeChoiceProvider), ref.read(themeClockProvider)());
    if (next != state) state = next;
  }
}

/// Whether the app follows the theme settings. Only the live app does:
/// goldens, the gallery and other groups' widget tests (no saved-computer
/// store wired) always draw the dark mockup palette, whatever the clock says.
final themeFollowsSettingsProvider = Provider<bool>((ref) => ref.watch(settingsLiveProvider));

/// The palette the app draws with.
final activePaletteProvider = Provider<PdPalette>((ref) {
  if (!ref.watch(themeFollowsSettingsProvider)) return PdPalettes.dark;
  final base = PdPalettes.of(ref.watch(effectiveThemeProvider));
  if (!ref.watch(wallpaperColoursOnProvider)) return base;
  final accent = ref.watch(wallpaperAccentProvider).value;
  if (accent == null) return base;
  final (a, on) = accent.forBrightness(base.brightness);
  return base.withAccent(a, on);
});

/// The Material theme of [activePaletteProvider].
final activeThemeDataProvider = Provider<ThemeData>((ref) => buildPdThemeFor(ref.watch(activePaletteProvider)));
