// The theme choice (Auto / Dark / Dimmed / Light) and the Auto schedule
// (SET-3): "Auto follows the time of day, the same as on the computer."
//
// Port of `themeForTime()` (desktop src/lib/stores/settings.svelte.ts:44-52):
// dark 18:00–06:00, dimmed 06:01–10:00, light 10:01–15:00, dimmed
// 15:01–17:59, on the phone's local clock. The desktop rechecks every 60 s
// and on focus; so does the app (appearance.dart).
//
// Owner: W5-B (settings + theme).

import 'palettes.dart';

/// What the person picked on P9 / T6. Stored as [name] (`settings.theme`).
enum ThemeChoice {
  auto('Auto'),
  dark('Dark'),
  dimmed('Dimmed'),
  light('Light');

  const ThemeChoice(this.label);

  /// The tile label (the mockup's `Mock.themes`).
  final String label;

  /// Stored as its name (PrefsStore values are JSON).
  String toJson() => name;

  static ThemeChoice parse(Object? v) {
    for (final c in values) {
      if (c.name == v) return c;
    }
    return auto;
  }

  /// The fixed theme, or null for [auto].
  PdThemeName? get fixed => switch (this) {
    ThemeChoice.auto => null,
    ThemeChoice.dark => PdThemeName.dark,
    ThemeChoice.dimmed => PdThemeName.dimmed,
    ThemeChoice.light => PdThemeName.light,
  };
}

/// The theme Auto shows at [now] (local wall-clock time).
PdThemeName themeForTime(DateTime now) {
  final t = now.hour * 60 + now.minute;
  if (t >= 18 * 60 || t <= 6 * 60) return PdThemeName.dark;
  if (t <= 10 * 60) return PdThemeName.dimmed;
  if (t <= 15 * 60) return PdThemeName.light;
  return PdThemeName.dimmed;
}

/// The theme [choice] shows at [now].
PdThemeName effectiveTheme(ThemeChoice choice, DateTime now) => choice.fixed ?? themeForTime(now);

/// The next minute after [now] at which [themeForTime] gives a different
/// theme (06:01, 10:01, 15:01 or 18:00).
DateTime nextThemeChange(DateTime now) {
  const marks = [6 * 60 + 1, 10 * 60 + 1, 15 * 60 + 1, 18 * 60];
  final t = now.hour * 60 + now.minute;
  for (final m in marks) {
    if (m > t) return DateTime(now.year, now.month, now.day, m ~/ 60, m % 60);
  }
  // Wall-clock fields, not a Duration, so a DST change does not shift it.
  return DateTime(now.year, now.month, now.day + 1, 6, 1);
}
