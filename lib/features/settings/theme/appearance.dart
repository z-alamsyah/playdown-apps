// What the app looks like right now (SET-3): the theme choice from the
// settings, Auto resolved against the clock, and the wallpaper accent on
// top, giving the one [PdPalette] the app draws with.
//
//   ThemeChoiceCubit           Auto / Dark / Dimmed / Light (settings.theme)
//   EffectiveThemeCubit        the theme shown now; Auto rechecked every 60 s
//                              (and on resume, by PdThemeHost)
//   ActivePaletteCubit         the palette (+ wallpaper accent when on)
//   ActiveThemeDataCubit       ThemeData for MaterialApp
//
// Owner: W5-B (settings + theme).

import 'dart:async';

import 'package:material_ui/material_ui.dart' show ThemeData;

import '../../../app/di/di.dart';
import '../../prefs/prefs_store.dart';
import '../data/settings_cubits.dart';
import '../data/settings_prefs.dart';
import 'palettes.dart';
import 'schedule.dart';
import 'theme_data.dart';
import 'wallpaper.dart';

/// The wall clock (tests pass a fake one).
class ThemeClock extends Held<DateTime Function()> {
  const ThemeClock(super.it);
}

/// How often Auto looks at the clock (the desktop: 60 s).
const autoThemeRecheck = Duration(seconds: 60);

/// The theme picked on P9 / T6.
class ThemeChoiceCubit extends ComputedCubit<ThemeChoice> {
  ThemeChoiceCubit(Deps deps) : super(deps, (deps) => deps.watchPref(SettingsPrefs.theme));
}

/// Whether "Wallpaper colours" is on.
class WallpaperColoursOnCubit extends ComputedCubit<bool> {
  WallpaperColoursOnCubit(Deps deps) : super(deps, (deps) => deps.watchPref(SettingsPrefs.wallpaperColours));
}

/// The theme shown now ([ThemeChoice.auto] resolved by [themeForTime]).
class EffectiveThemeCubit extends AppCubit<PdThemeName> {
  EffectiveThemeCubit(this.deps)
    : super(effectiveTheme(deps.read<ThemeChoiceCubit>().state, deps.read<ThemeClock>().it())) {
    onClose(() => _timer?.cancel());
    onClose(deps.listen((ThemeChoiceCubit c) => c.state, (_, choice) => _chosen(choice), now: true).close);
  }

  final Deps deps;
  Timer? _timer;

  void _chosen(ThemeChoice choice) {
    _timer?.cancel();
    if (choice == ThemeChoice.auto) _timer = Timer.periodic(autoThemeRecheck, (_) => recheck());
    recheck();
  }

  /// Looks at the clock again (timer, app resume).
  void recheck() {
    final next = effectiveTheme(deps.read<ThemeChoiceCubit>().state, deps.read<ThemeClock>().it());
    if (next != state) emit(next);
  }
}

/// Whether the app follows the theme settings. Only the live app does:
/// goldens, the gallery and other groups' widget tests (no saved-computer
/// store wired) always draw the dark mockup palette, whatever the clock says.
class ThemeFollowsSettings extends Held<bool> {
  const ThemeFollowsSettings(super.it);
}

/// The palette the app draws with.
class ActivePaletteCubit extends ComputedCubit<PdPalette> {
  ActivePaletteCubit(Deps deps)
    : super(deps, (deps) {
        if (!deps.read<ThemeFollowsSettings>().it) return PdPalettes.dark;
        final base = PdPalettes.of(deps.watch<EffectiveThemeCubit>().state);
        if (!deps.watch<WallpaperColoursOnCubit>().state) return base;
        final accent = deps.watch<WallpaperAccentCubit>().state.value;
        if (accent == null) return base;
        final (a, on) = accent.forBrightness(base.brightness);
        return base.withAccent(a, on);
      });
}

/// The Material theme of [ActivePaletteCubit].
class ActiveThemeDataCubit extends ComputedCubit<ThemeData> {
  ActiveThemeDataCubit(Deps deps) : super(deps, (deps) => buildPdThemeFor(deps.watch<ActivePaletteCubit>().state));
}

void registerSettingsAppearance(Deps deps) {
  deps.lazy<ThemeClock>((deps) => ThemeClock(DateTime.now));
  deps.lazy<ThemeChoiceCubit>(ThemeChoiceCubit.new);
  deps.lazy<WallpaperColoursOnCubit>(WallpaperColoursOnCubit.new);
  deps.lazy<EffectiveThemeCubit>(EffectiveThemeCubit.new);
  deps.lazy<ThemeFollowsSettings>((deps) => ThemeFollowsSettings(deps.read<SettingsLive>().it));
  deps.lazy<ActivePaletteCubit>(ActivePaletteCubit.new);
  deps.lazy<ActiveThemeDataCubit>(ActiveThemeDataCubit.new);
}
