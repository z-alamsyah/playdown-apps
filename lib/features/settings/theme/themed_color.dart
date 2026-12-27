// Theme-following colours that stay `const` (SET-3).
//
// Every screen draws from `PdColors.*` (lib/app/theme/tokens.dart), mostly
// inside `const` widgets. To recolour the whole app without touching those
// screens, each themable token becomes a [PdThemeColor]: a `const` Color that
// carries its dark value (the mockup's) plus a [PdTone], and resolves its
// channels from the active palette ([PdPaletteRuntime.current]) every time
// they are read. Nothing changes for the dark theme (goldens stay as they
// are): with no palette set the dark value is used.
//
// A change of palette also needs every element rebuilt and every render
// object repainted, because `const` subtrees are not rebuilt by themselves:
// see refresh.dart ([refreshThemedColors]), run by PdThemeHost.
//
// Integration (W5-B report): in tokens.dart replace `Color(0x…)` by
// `PdThemeColor(PdTone.<name>, 0x…)` for the names listed in [PdTone].
//
// Owner: W5-B (settings + theme).

import 'dart:ui' show Color, ColorSpace;

/// The themable colour roles. Names are the `PdColors` field names they
/// stand for (lib/app/theme/tokens.dart), plus the chat tool-card diff
/// colours (lib/ui/chat/tool_card.dart `_C`), so tokens.dart / tool_card.dart
/// can switch line by line.
enum PdTone {
  // ---- :root ----
  bg,
  low,
  elev,
  high,
  highest,
  border,
  outline,
  text,
  muted,
  faint,
  primary,
  onPrimary,
  pc,
  onPc,
  sc,
  ok,
  warn,
  warnC,
  danger,

  // ---- component colours ----
  badge,
  userBubble,
  folderIcon,
  onWarn,
  sysDialog,
  dangerC,
  dangerSub,

  // ---- code syntax ----
  codeKeyword,
  codeString,
  codeFunction,

  // ---- file-type labels ----
  extTs,
  extTsBg,
  extMd,
  extMdBg,
  extJson,
  extJsonBg,

  // ---- translucent overlays ----
  inlineCodeBg,
  codeLineHighlight,
  annotationBg,
  findMatchBg,
  sliderHalo,

  // ---- chat tool card (lib/ui/chat/tool_card.dart `_C`) ----
  diffAdd,
  diffAddBg,
  diffDel,
  diffDelBg,
  diffHunk,
  errBorder,
  errBg,
  errText,
  nowBg,
  bad,
}

/// Something that maps every [PdTone] to a colour (a palette).
abstract interface class PdToneSource {
  Color colorOf(PdTone tone);
}

/// The palette the app draws with right now. Null = the dark values built
/// into each [PdThemeColor] (goldens, tests, first frame).
///
/// Set only through [PdPaletteRuntime.apply] (PdThemeHost does it), then run
/// [refreshThemedColors] so `const` subtrees repaint.
abstract final class PdPaletteRuntime {
  static PdToneSource? _current;
  static int _revision = 0;

  static PdToneSource? get current => _current;

  /// Bumped on every [apply]; lets caches notice a change.
  static int get revision => _revision;

  /// Makes [palette] the active one (null = built-in dark values). Returns
  /// whether anything changed.
  static bool apply(PdToneSource? palette) {
    if (identical(palette, _current)) return false;
    _current = palette;
    _revision++;
    return true;
  }
}

/// A `const` [Color] that follows the active palette.
///
/// `const PdThemeColor(PdTone.bg, 0xFF0D1117)` reads as `#0D1117` until a
/// palette is applied, and as that palette's `bg` afterwards. Every derived
/// colour (`withValues`, `Color.lerp`, …) is computed from the current
/// channels at the time it is made, so it follows after the next rebuild.
class PdThemeColor extends Color {
  const PdThemeColor(this.tone, super.value);

  final PdTone tone;

  Color? get _live => PdPaletteRuntime._current?.colorOf(tone);

  /// The dark (mockup) value this colour was declared with.
  Color get dark => Color.from(alpha: super.a, red: super.r, green: super.g, blue: super.b, colorSpace: super.colorSpace);

  /// The colour it draws now (a plain [Color]).
  Color get resolved => _live ?? dark;

  @override
  double get a => _live?.a ?? super.a;

  @override
  double get r => _live?.r ?? super.r;

  @override
  double get g => _live?.g ?? super.g;

  @override
  double get b => _live?.b ?? super.b;

  @override
  ColorSpace get colorSpace => _live?.colorSpace ?? super.colorSpace;

  @override
  String toString() => 'PdThemeColor(${tone.name}, 0x${toARGB32().toRadixString(16).padLeft(8, '0')})';
}
