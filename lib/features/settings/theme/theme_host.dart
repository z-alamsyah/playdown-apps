// Applies the active palette to the running app (SET-3). app.dart wraps its
// MaterialApp.router in it:
//
//   PdThemeHost(builder: (context, theme, mode) => MaterialApp.router(
//     theme: theme, darkTheme: theme, themeMode: mode,
//     builder: (context, child) => PdSystemBars(child: ...child...), ...))
//
// It
//   - makes the palette the one `PdColors.*` read ([PdPaletteRuntime]) before
//     the first frame, and on every change repaints the app
//     ([refreshThemedColors]);
//   - recolours the system bars (light or dark icons). MaterialApp sets its
//     own style on every build (opaque black navigation bar); PdSystemBars
//     inside MaterialApp.builder has the last word (the render view applies
//     the AnnotatedRegion after each frame), keeping the bars transparent
//     (edge-to-edge, as main.dart) with icons that read on the palette;
//   - rechecks Auto and re-reads the wallpaper colours when the app comes
//     back to the foreground (the desktop rechecks on focus).
//
// Owner: W5-B (settings + theme).

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'appearance.dart';
import 'palettes.dart';
import 'refresh.dart';
import 'themed_color.dart';
import 'wallpaper.dart';

/// System bar look for [p]: transparent bars (edge-to-edge, as main.dart),
/// icons that read on the palette's background.
SystemUiOverlayStyle systemBarsFor(PdPalette p) => SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: p.isDark ? Brightness.light : Brightness.dark,
  statusBarBrightness: p.brightness, // iOS: the brightness of what is behind
  systemNavigationBarColor: Colors.transparent,
  systemNavigationBarIconBrightness: p.isDark ? Brightness.light : Brightness.dark,
  systemNavigationBarContrastEnforced: false,
);

typedef PdThemedAppBuilder = Widget Function(BuildContext context, ThemeData theme, ThemeMode mode);

class PdThemeHost extends ConsumerStatefulWidget {
  const PdThemeHost({super.key, required this.builder, this.applySystemBars = true, this.repaint = refreshThemedColors});

  final PdThemedAppBuilder builder;

  /// False in tests that must not touch SystemChrome.
  final bool applySystemBars;

  /// Run after the palette changed (tests can count calls).
  final VoidCallback repaint;

  @override
  ConsumerState<PdThemeHost> createState() => _PdThemeHostState();
}

class _PdThemeHostState extends ConsumerState<PdThemeHost> {
  late final AppLifecycleListener _life;
  PdPalette? _applied;

  @override
  void initState() {
    super.initState();
    // Before the first frame: the first build already draws the right colours.
    _apply(ref.read(activePaletteProvider), first: true);
    ref.listenManual<PdPalette>(activePaletteProvider, (_, next) => _apply(next));
    _life = AppLifecycleListener(onResume: _onResume);
  }

  void _onResume() {
    ref.read(effectiveThemeProvider.notifier).recheck();
    if (ref.read(wallpaperColoursOnProvider)) ref.invalidate(wallpaperAccentProvider);
  }

  void _apply(PdPalette p, {bool first = false}) {
    if (p == _applied) return;
    _applied = p;
    // The dark palette is what every PdThemeColor holds already: clear the
    // runtime instead, so nothing at all changes for the default theme.
    final changed = PdPaletteRuntime.apply(_isBuiltInDark(p) ? null : p);
    if (widget.applySystemBars) SystemChrome.setSystemUIOverlayStyle(systemBarsFor(p));
    if (changed && !first) widget.repaint();
  }

  static bool _isBuiltInDark(PdPalette p) => identical(p, PdPalettes.dark);

  @override
  void dispose() {
    _life.dispose();
    // Leave no palette behind (tests pump several apps in one isolate).
    if (_applied != null) PdPaletteRuntime.apply(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(activeThemeDataProvider);
    final mode = theme.brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light;
    return widget.builder(context, theme, mode);
  }
}

/// Keeps the system bars transparent with icons for the active palette.
/// Put it inside `MaterialApp.builder` (see the file comment).
class PdSystemBars extends ConsumerWidget {
  const PdSystemBars({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: systemBarsFor(ref.watch(activePaletteProvider)),
    child: child,
  );
}
