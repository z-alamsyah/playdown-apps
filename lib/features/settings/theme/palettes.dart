// The three palettes of the desktop (SET-3): Dark, Dimmed, Light.
//
// Sources (desktop Playdown, read-only):
//   src/app.css      :root[data-theme="dark" | "dim" | "light"]  (GitHub Primer)
//   src/tablet/m3.css  the Material 3 roles mixed from those (color-mix in
//                      srgb), e.g. --md-primary-container =
//                      color-mix(in srgb, var(--accent) 24%, var(--bg))
//
// Dark is the mockup's palette exactly (lib/app/theme/tokens.dart), so the
// goldens never move. Dimmed and Light take the desktop variables and the
// same m3.css formulas. Roles the desktop does not have (warn container,
// file-type labels, chat diff colours) use the formula the mockup's dark
// value comes closest to, written next to each one.
//
// Owner: W5-B (settings + theme).

import 'dart:ui' show Brightness, Color;

import 'themed_color.dart';

/// Which of the desktop themes (the stored name is `name`).
enum PdThemeName {
  dark('Dark'),
  dimmed('Dimmed'),
  light('Light');

  const PdThemeName(this.label);

  /// The theme tile label (P9 / T6).
  final String label;
}

/// CSS `color-mix(in srgb, a pct%, b)`: per channel `a·pct + b·(1−pct)`,
/// rounded to 8 bits like a browser.
Color cssMix(Color a, double pct, Color b) {
  int ch(double x, double y) => ((x * pct + y * (1 - pct)) * 255).round().clamp(0, 255);
  return Color.fromARGB(ch(a.a, b.a), ch(a.r, b.r), ch(a.g, b.g), ch(a.b, b.b));
}

/// [c] with CSS alpha [alpha] (`rgba(r,g,b,alpha)`), rounded to 8 bits.
Color cssAlpha(Color c, double alpha) => c.withAlpha((alpha * 255).round().clamp(0, 255));

/// One complete palette: a colour for every [PdTone].
class PdPalette implements PdToneSource {
  PdPalette._(this.name, this.brightness, Map<PdTone, Color> colors, {this.accentFromWallpaper = false})
    : _colors = List<Color>.generate(PdTone.values.length, (i) {
        final c = colors[PdTone.values[i]];
        if (c == null) throw ArgumentError('palette ${name.name} has no ${PdTone.values[i].name}');
        return c;
      }, growable: false);

  final PdThemeName name;
  final Brightness brightness;

  /// True when the accent roles come from the Android wallpaper.
  final bool accentFromWallpaper;

  final List<Color> _colors;

  bool get isDark => brightness == Brightness.dark;

  @override
  Color colorOf(PdTone tone) => _colors[tone.index];

  Color operator [](PdTone tone) => _colors[tone.index];

  Map<PdTone, Color> toMap() => {for (final t in PdTone.values) t: _colors[t.index]};

  /// This palette with its accent roles derived from [accent] (Material You
  /// wallpaper colour), with [onAccent] as the text drawn on it. Every role
  /// that the desktop mixes from `--accent` is mixed again from [accent].
  PdPalette withAccent(Color accent, Color onAccent) {
    final m = toMap();
    final bg = m[PdTone.bg]!;
    final elev = m[PdTone.elev]!;
    final text = m[PdTone.text]!;
    m[PdTone.primary] = accent;
    m[PdTone.onPrimary] = onAccent;
    m[PdTone.pc] = cssMix(accent, .24, bg); // --md-primary-container
    m[PdTone.onPc] = cssMix(accent, .45, text); // --md-on-primary-container
    m[PdTone.sc] = cssMix(accent, .14, elev); // --md-secondary-container
    m[PdTone.badge] = isDark ? cssMix(accent, .75, const Color(0xFF000000)) : accent;
    m[PdTone.userBubble] = cssMix(accent, isDark ? .28 : .14, bg);
    m[PdTone.folderIcon] = isDark ? cssMix(accent, .85, const Color(0xFFFFFFFF)) : accent;
    m[PdTone.extTs] = accent;
    m[PdTone.extTsBg] = cssAlpha(accent, .13);
    m[PdTone.codeLineHighlight] = cssAlpha(accent, isDark ? .12 : .10);
    m[PdTone.sliderHalo] = cssAlpha(accent, .25);
    m[PdTone.nowBg] = cssAlpha(accent, .12);
    return PdPalette._(name, brightness, m, accentFromWallpaper: true);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! PdPalette || other.name != name || other.accentFromWallpaper != accentFromWallpaper) return false;
    for (var i = 0; i < _colors.length; i++) {
      if (other._colors[i].toARGB32() != _colors[i].toARGB32()) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(name, accentFromWallpaper, Object.hashAll([for (final c in _colors) c.toARGB32()]));

  @override
  String toString() => 'PdPalette(${name.name}${accentFromWallpaper ? ', wallpaper' : ''})';
}

/// The desktop variables of one theme (src/app.css) plus the two m3.css
/// overrides that differ per theme.
class _Css {
  const _Css({
    required this.bg,
    required this.bgElev,
    required this.bgSoft,
    required this.border,
    required this.text,
    required this.textMuted,
    required this.textFaint,
    required this.accent,
    required this.danger,
    required this.codeInline,
    required this.hlKeyword,
    required this.hlString,
    required this.hlNumber,
    required this.hlFunction,
    required this.onPrimary,
    required this.success,
    required this.warn,
    this.surfaceSoft,
  });

  final Color bg, bgElev, bgSoft, border, text, textMuted, textFaint, accent, danger, codeInline;
  final Color hlKeyword, hlString, hlNumber, hlFunction;
  final Color onPrimary, success, warn;

  /// The colour the raised surfaces (--md-surface-high / -highest) are mixed
  /// from. m3.css uses --bg-soft, which is right in Dark and Dimmed. Light
  /// sets --bg-soft == --bg-elev (#f6f8fa), so every --highest track, tile or
  /// chip on an --elev card would vanish (W5V-2); Light passes its
  /// --bg-hover (#eaeef2) here instead. Null means [bgSoft].
  final Color? surfaceSoft;

  Color get soft => surfaceSoft ?? bgSoft;
}

/// The palettes.
abstract final class PdPalettes {
  /// The mockup palette (lib/app/theme/tokens.dart), value for value.
  static final PdPalette dark = PdPalette._(PdThemeName.dark, Brightness.dark, const {
    PdTone.bg: Color(0xFF0D1117),
    PdTone.low: Color(0xFF11161D),
    PdTone.elev: Color(0xFF161B22),
    PdTone.high: Color(0xFF1C2229),
    PdTone.highest: Color(0xFF21262D),
    PdTone.border: Color(0xFF30363D),
    PdTone.outline: Color(0xFF4B535D),
    PdTone.text: Color(0xFFE6EDF3),
    PdTone.muted: Color(0xFF8D96A0),
    PdTone.faint: Color(0xFF6E7681),
    PdTone.primary: Color(0xFF58A6FF),
    PdTone.onPrimary: Color(0xFF08213F),
    PdTone.pc: Color(0xFF15304F),
    PdTone.onPc: Color(0xFFA8D0FF),
    PdTone.sc: Color(0xFF172433),
    PdTone.ok: Color(0xFF3FB950),
    PdTone.warn: Color(0xFFD29922),
    PdTone.warnC: Color(0xFF2B230F),
    PdTone.danger: Color(0xFFF85149),
    PdTone.badge: Color(0xFF1F6FEB),
    PdTone.userBubble: Color(0xFF1F3A5F),
    PdTone.folderIcon: Color(0xFF6CA4F8),
    PdTone.onWarn: Color(0xFF1B1300),
    PdTone.sysDialog: Color(0xFF2A2F36),
    PdTone.dangerC: Color(0xFF3A1416),
    PdTone.dangerSub: Color(0xFFF0A0A0),
    PdTone.codeKeyword: Color(0xFFFF7B72),
    PdTone.codeString: Color(0xFFA5D6FF),
    PdTone.codeFunction: Color(0xFFD2A8FF),
    PdTone.extTs: Color(0xFF58A6FF),
    PdTone.extTsBg: Color(0x2158A6FF),
    PdTone.extMd: Color(0xFFC9D1D9),
    PdTone.extMdBg: Color(0x1FC9D1D9),
    PdTone.extJson: Color(0xFFE3B341),
    PdTone.extJsonBg: Color(0x21E3B341),
    PdTone.inlineCodeBg: Color(0x12FFFFFF),
    PdTone.codeLineHighlight: Color(0x1F58A6FF),
    PdTone.annotationBg: Color(0x24D29922),
    PdTone.findMatchBg: Color(0x73D29922),
    PdTone.sliderHalo: Color(0x4058A6FF),
    PdTone.diffAdd: Color(0xFF7EE787),
    PdTone.diffAddBg: Color(0x262EA043),
    PdTone.diffDel: Color(0xFFFFA198),
    PdTone.diffDelBg: Color(0x26F85149),
    PdTone.diffHunk: Color(0xFF79C0FF),
    PdTone.errBorder: Color(0x8CF85149),
    PdTone.errBg: Color(0xFF3D1D1D),
    PdTone.errText: Color(0xFFFFB4AC),
    PdTone.nowBg: Color(0x1F388BFD),
    PdTone.bad: Color(0xFFFF7B72),
  });

  /// GitHub Dark Dimmed (app.css `[data-theme="dim"]`).
  static final PdPalette dimmed = _fromCss(
    PdThemeName.dimmed,
    Brightness.dark,
    const _Css(
      bg: Color(0xFF22272E),
      bgElev: Color(0xFF2D333B),
      bgSoft: Color(0xFF373E47),
      border: Color(0xFF444C56),
      text: Color(0xFFADBAC7),
      textMuted: Color(0xFF768390),
      textFaint: Color(0xFF636E7B),
      accent: Color(0xFF539BF5),
      danger: Color(0xFFE5534B),
      codeInline: Color(0x66636E7B), // rgba(99,110,123,.4)
      hlKeyword: Color(0xFFF47067),
      hlString: Color(0xFF96D0FF),
      hlNumber: Color(0xFF6CB6FF),
      hlFunction: Color(0xFFDCBDFB),
      onPrimary: Color(0xFF08213F), // m3.css --md-on-primary
      success: Color(0xFF3FB950), // m3.css --md-success
      warn: Color(0xFFD29922), // m3.css --md-warn
    ),
    extra: const {
      PdTone.badge: Color(0xFF316DCA), // Primer dimmed accent.emphasis
      PdTone.folderIcon: Color(0xFF6CB6FF),
      PdTone.onWarn: Color(0xFF1B1300),
      PdTone.extMd: Color(0xFFADBAC7),
      PdTone.extJson: Color(0xFFDAAA3F),
      PdTone.inlineCodeBg: Color(0x12FFFFFF), // rgba(255,255,255,.07), as dark
      PdTone.diffAdd: Color(0xFF8DDB8C),
      PdTone.diffAddBg: Color(0x3D57AB5A), // --diff-add-line rgba(87,171,90,.24)
      PdTone.diffDel: Color(0xFFFF938A),
      PdTone.diffDelBg: Color(0x38E5534B), // --diff-del-line rgba(229,83,75,.22)
    },
  );

  /// GitHub Light (app.css `[data-theme="light"]`).
  static final PdPalette light = _fromCss(
    PdThemeName.light,
    Brightness.light,
    const _Css(
      bg: Color(0xFFFFFFFF),
      bgElev: Color(0xFFF6F8FA),
      bgSoft: Color(0xFFF6F8FA),
      border: Color(0xFFD0D7DE),
      text: Color(0xFF1F2328),
      textMuted: Color(0xFF656D76),
      textFaint: Color(0xFF8C959F),
      accent: Color(0xFF0969DA),
      danger: Color(0xFFCF222E),
      codeInline: Color(0x33AFB8C1), // rgba(175,184,193,.2)
      hlKeyword: Color(0xFFCF222E),
      hlString: Color(0xFF0A3069),
      hlNumber: Color(0xFF0550AE),
      hlFunction: Color(0xFF8250DF),
      onPrimary: Color(0xFFFFFFFF), // m3.css light --md-on-primary
      success: Color(0xFF1A7F37), // m3.css light --md-success
      warn: Color(0xFF9A6700), // m3.css light --md-warn
      surfaceSoft: Color(0xFFEAEEF2), // --bg-hover: --bg-soft == --bg-elev here (W5V-2)
    ),
    extra: const {
      PdTone.badge: Color(0xFF0969DA),
      PdTone.folderIcon: Color(0xFF54AEFF), // Primer light file-directory
      PdTone.onWarn: Color(0xFFFFFFFF),
      PdTone.sysDialog: Color(0xFFFFFFFF), // Android's light system dialog
      PdTone.extMd: Color(0xFF57606A),
      PdTone.extJson: Color(0xFF9A6700),
      PdTone.diffAdd: Color(0xFF116329),
      PdTone.diffAddBg: Color(0xFFDAFBE1), // --diff-add-line
      PdTone.diffDel: Color(0xFF82071E),
      PdTone.diffDelBg: Color(0xFFFFEBE9), // --diff-del-line
    },
  );

  static PdPalette of(PdThemeName name) => switch (name) {
    PdThemeName.dark => dark,
    PdThemeName.dimmed => dimmed,
    PdThemeName.light => light,
  };

  static PdPalette _fromCss(PdThemeName name, Brightness b, _Css c, {Map<PdTone, Color> extra = const {}}) {
    final isDark = b == Brightness.dark;
    final warnC = cssMix(c.warn, .16, c.bg);
    final dangerC = cssMix(c.danger, .16, c.bg); // --md-error-container
    final m = <PdTone, Color>{
      PdTone.bg: c.bg, // --md-surface
      PdTone.low: cssMix(c.bgElev, .70, c.bg), // --md-surface-low
      PdTone.elev: c.bgElev, // --md-surface-container
      PdTone.high: cssMix(c.soft, .70, c.bgElev), // --md-surface-high
      PdTone.highest: c.soft, // --md-surface-highest
      PdTone.border: c.border, // --md-outline-variant
      PdTone.outline: cssMix(c.textMuted, .55, c.bg), // --md-outline
      PdTone.text: c.text,
      PdTone.muted: c.textMuted,
      PdTone.faint: c.textFaint,
      PdTone.primary: c.accent,
      PdTone.onPrimary: c.onPrimary,
      PdTone.pc: cssMix(c.accent, .24, c.bg), // --md-primary-container
      PdTone.onPc: cssMix(c.accent, .45, c.text), // --md-on-primary-container
      PdTone.sc: cssMix(c.accent, .14, c.bgElev), // --md-secondary-container
      PdTone.ok: c.success,
      PdTone.warn: c.warn,
      PdTone.warnC: warnC, // mockup dark #2b230f ≈ mix(warn 16%, bg)
      PdTone.danger: c.danger,
      PdTone.badge: c.accent,
      PdTone.userBubble: cssMix(c.accent, isDark ? .28 : .14, c.bg), // dark #1f3a5f ≈ mix(accent 28%, bg)
      PdTone.folderIcon: c.accent,
      PdTone.onWarn: isDark ? const Color(0xFF1B1300) : const Color(0xFFFFFFFF),
      PdTone.sysDialog: cssMix(c.bgSoft, .70, c.bgElev),
      PdTone.dangerC: dangerC,
      PdTone.dangerSub: cssMix(c.danger, .45, c.text), // --md-on-error-container
      PdTone.codeKeyword: c.hlKeyword,
      PdTone.codeString: c.hlString,
      PdTone.codeFunction: c.hlFunction,
      PdTone.extTs: c.accent,
      PdTone.extTsBg: cssAlpha(c.accent, .13),
      PdTone.extMd: c.text,
      PdTone.extMdBg: cssAlpha(c.textMuted, .12),
      PdTone.extJson: c.warn,
      PdTone.extJsonBg: cssAlpha(c.warn, .13),
      PdTone.inlineCodeBg: c.codeInline, // --code-inline
      PdTone.codeLineHighlight: cssAlpha(c.accent, isDark ? .12 : .10), // --accent-soft
      PdTone.annotationBg: cssAlpha(c.warn, .14),
      PdTone.findMatchBg: cssAlpha(c.warn, isDark ? .45 : .30),
      PdTone.sliderHalo: cssAlpha(c.accent, .25),
      PdTone.diffAdd: c.success,
      PdTone.diffAddBg: cssAlpha(c.success, .15),
      PdTone.diffDel: c.danger,
      PdTone.diffDelBg: cssAlpha(c.danger, .15),
      PdTone.diffHunk: c.hlNumber,
      PdTone.errBorder: cssAlpha(c.danger, .55),
      PdTone.errBg: dangerC,
      PdTone.errText: cssMix(c.danger, .45, c.text),
      PdTone.nowBg: cssAlpha(c.accent, .12),
      PdTone.bad: c.hlKeyword,
      ...extra,
    };
    return PdPalette._(name, b, m);
  }
}

/// Colours of the theme tiles' previews (`.th .pv2`). They show each theme
/// itself, so they never follow the active palette.
abstract final class PdThemePreviewColors {
  static const darkBg = Color(0xFF0D1117);
  static const darkAccent = Color(0xFF58A6FF);
  static const darkLine = Color(0xFF30363D);
  static const autoLeft = Color(0xFFF6F8FA);
  static const autoRight = Color(0xFF0D1117);
  static const autoAccent = Color(0xFF58A6FF);
  static const autoLine = Color(0xFF8D96A0);
  static const dimmedBg = Color(0xFF22272E);
  static const dimmedAccent = Color(0xFF539BF5);
  static const dimmedLine = Color(0xFF444C56);
  static const lightBg = Color(0xFFFFFFFF);
  static const lightAccent = Color(0xFF0969DA);
  static const lightLine = Color(0xFFD0D7DE);
  static const lightBorder = Color(0xFFD0D7DE);
}
