// "Wallpaper colours" (SET-3): on Android 12+ the accent colour follows the
// wallpaper (Material You). The system's palette comes from the
// `dynamic_color` plugin (D-1); before Android 12, on iOS and in tests it
// answers null and the row is hidden (REL-2: hidden on iOS).
//
// Owner: W5-B (settings + theme).

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/services.dart';

import '../../../app/di/di.dart';

/// The wallpaper accent for both kinds of palette.
class WallpaperAccent {
  const WallpaperAccent({
    required this.darkAccent,
    required this.onDarkAccent,
    required this.lightAccent,
    required this.onLightAccent,
  });

  /// Material You primary for dark palettes (tone 80) and the text on it.
  final Color darkAccent;
  final Color onDarkAccent;

  /// Material You primary for the light palette (tone 40) and the text on it.
  final Color lightAccent;
  final Color onLightAccent;

  (Color, Color) forBrightness(Brightness b) =>
      b == Brightness.dark ? (darkAccent, onDarkAccent) : (lightAccent, onLightAccent);

  @override
  bool operator ==(Object other) =>
      other is WallpaperAccent &&
      other.darkAccent.toARGB32() == darkAccent.toARGB32() &&
      other.onDarkAccent.toARGB32() == onDarkAccent.toARGB32() &&
      other.lightAccent.toARGB32() == lightAccent.toARGB32() &&
      other.onLightAccent.toARGB32() == onLightAccent.toARGB32();

  @override
  int get hashCode =>
      Object.hash(darkAccent.toARGB32(), onDarkAccent.toARGB32(), lightAccent.toARGB32(), onLightAccent.toARGB32());
}

/// Where the wallpaper colours come from (tests use a fake).
abstract class WallpaperAccentSource {
  /// Null when the system has none (before Android 12, iOS, desktop, tests).
  Future<WallpaperAccent?> read();
}

/// The system's Material You palette through `dynamic_color`.
class DynamicColorAccentSource implements WallpaperAccentSource {
  const DynamicColorAccentSource();

  @override
  Future<WallpaperAccent?> read() async {
    try {
      final palette = await DynamicColorPlugin.getCorePalette();
      if (palette == null) return null;
      final dark = palette.toColorScheme(brightness: Brightness.dark);
      final light = palette.toColorScheme(brightness: Brightness.light);
      return WallpaperAccent(
        darkAccent: dark.primary,
        onDarkAccent: dark.onPrimary,
        lightAccent: light.primary,
        onLightAccent: light.onPrimary,
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}

/// A fixed answer (tests, goldens).
class FixedAccentSource implements WallpaperAccentSource {
  const FixedAccentSource(this.accent);

  final WallpaperAccent? accent;

  @override
  Future<WallpaperAccent?> read() async => accent;
}

/// The wallpaper accent, or null when the phone has none. Re-read on app
/// resume (the wallpaper may have changed): [reload].
class WallpaperAccentCubit extends LoadCubit<WallpaperAccent?> {
  WallpaperAccentCubit(Deps deps) : super(deps, (deps) => deps.read<WallpaperAccentSource>().read());
}

void registerSettingsWallpaper(Deps deps) {
  deps.lazy<WallpaperAccentSource>((deps) => const DynamicColorAccentSource());
  deps.lazy<WallpaperAccentCubit>(WallpaperAccentCubit.new);
}
