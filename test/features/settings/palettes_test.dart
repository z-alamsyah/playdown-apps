// Palettes (SET-3): Dark = the mockup tokens exactly; Dimmed / Light = the
// desktop CSS (app.css + m3.css formulas); the Auto schedule.
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/theme/tokens.dart';
import 'package:playdown_mobile/features/settings/theme/palettes.dart';
import 'package:playdown_mobile/features/settings/theme/schedule.dart';
import 'package:playdown_mobile/features/settings/theme/theme_data.dart';
import 'package:playdown_mobile/features/settings/theme/themed_color.dart';
import 'package:playdown_mobile/ui/chat/tool_card.dart' show ChatLiveColors;

String hex(Color c) => '#${c.toARGB32().toRadixString(16).padLeft(8, '0')}';

/// Every PdColors token a PdTone stands for (tokens.dart), plus the chat
/// tool card's colours.
final tokenOf = <PdTone, Color>{
  PdTone.bg: PdColors.bg,
  PdTone.low: PdColors.low,
  PdTone.elev: PdColors.elev,
  PdTone.high: PdColors.high,
  PdTone.highest: PdColors.highest,
  PdTone.border: PdColors.border,
  PdTone.outline: PdColors.outline,
  PdTone.text: PdColors.text,
  PdTone.muted: PdColors.muted,
  PdTone.faint: PdColors.faint,
  PdTone.primary: PdColors.primary,
  PdTone.onPrimary: PdColors.onPrimary,
  PdTone.pc: PdColors.pc,
  PdTone.onPc: PdColors.onPc,
  PdTone.sc: PdColors.sc,
  PdTone.ok: PdColors.ok,
  PdTone.warn: PdColors.warn,
  PdTone.warnC: PdColors.warnC,
  PdTone.danger: PdColors.danger,
  PdTone.badge: PdColors.badge,
  PdTone.userBubble: PdColors.userBubble,
  PdTone.folderIcon: PdColors.folderIcon,
  PdTone.onWarn: PdColors.onWarn,
  PdTone.sysDialog: PdColors.sysDialog,
  PdTone.dangerC: PdColors.dangerC,
  PdTone.dangerSub: PdColors.dangerSub,
  PdTone.codeKeyword: PdColors.codeKeyword,
  PdTone.codeString: PdColors.codeString,
  PdTone.codeFunction: PdColors.codeFunction,
  PdTone.extTs: PdColors.extTs,
  PdTone.extTsBg: PdColors.extTsBg,
  PdTone.extMd: PdColors.extMd,
  PdTone.extMdBg: PdColors.extMdBg,
  PdTone.extJson: PdColors.extJson,
  PdTone.extJsonBg: PdColors.extJsonBg,
  PdTone.inlineCodeBg: PdColors.inlineCodeBg,
  PdTone.codeLineHighlight: PdColors.codeLineHighlight,
  PdTone.annotationBg: PdColors.annotationBg,
  PdTone.findMatchBg: PdColors.findMatchBg,
  PdTone.sliderHalo: PdColors.sliderHalo,
  PdTone.diffAdd: ChatLiveColors.add,
  PdTone.diffAddBg: ChatLiveColors.addBg,
  PdTone.diffDel: ChatLiveColors.del,
  PdTone.diffDelBg: ChatLiveColors.delBg,
  PdTone.diffHunk: ChatLiveColors.hunk,
  PdTone.errBorder: ChatLiveColors.errBorder,
  PdTone.errBg: ChatLiveColors.errBg,
  PdTone.errText: ChatLiveColors.errText,
  PdTone.nowBg: ChatLiveColors.nowBg,
  PdTone.bad: ChatLiveColors.bad,
};

void main() {
  group('palettes', () {
    test('every tone has a token, and Dark is the mockup value for value', () {
      expect(tokenOf.keys.toSet(), PdTone.values.toSet());
      for (final t in PdTone.values) {
        expect(hex(PdPalettes.dark[t]), hex(tokenOf[t]!), reason: t.name);
      }
    });

    test('cssMix is color-mix(in srgb)', () {
      // --md-on-primary-container of the dark theme
      expect(hex(cssMix(const Color(0xFF58A6FF), .45, const Color(0xFFE6EDF3))), '#ffa6cdf8');
      expect(hex(cssMix(const Color(0xFFFFFFFF), .5, const Color(0xFF000000))), '#ff808080');
      expect(hex(cssAlpha(const Color(0xFF58A6FF), .13)), '#2158a6ff');
    });

    test('Dimmed takes app.css [data-theme="dim"] and the m3.css roles', () {
      final p = PdPalettes.dimmed;
      expect(p.brightness, Brightness.dark);
      expect(hex(p[PdTone.bg]), '#ff22272e');
      expect(hex(p[PdTone.elev]), '#ff2d333b');
      expect(hex(p[PdTone.highest]), '#ff373e47');
      expect(hex(p[PdTone.border]), '#ff444c56');
      expect(hex(p[PdTone.text]), '#ffadbac7');
      expect(hex(p[PdTone.muted]), '#ff768390');
      expect(hex(p[PdTone.faint]), '#ff636e7b');
      expect(hex(p[PdTone.primary]), '#ff539bf5');
      expect(hex(p[PdTone.danger]), '#ffe5534b');
      expect(hex(p[PdTone.codeKeyword]), '#fff47067');
      // color-mix(in srgb, var(--accent) 24%, var(--bg))
      expect(hex(p[PdTone.pc]), hex(cssMix(const Color(0xFF539BF5), .24, const Color(0xFF22272E))));
      expect(hex(p[PdTone.low]), hex(cssMix(const Color(0xFF2D333B), .70, const Color(0xFF22272E))));
    });

    test('Light takes app.css [data-theme="light"] and its m3.css overrides', () {
      final p = PdPalettes.light;
      expect(p.brightness, Brightness.light);
      expect(hex(p[PdTone.bg]), '#ffffffff');
      expect(hex(p[PdTone.elev]), '#fff6f8fa');
      expect(hex(p[PdTone.border]), '#ffd0d7de');
      expect(hex(p[PdTone.text]), '#ff1f2328');
      expect(hex(p[PdTone.muted]), '#ff656d76');
      expect(hex(p[PdTone.primary]), '#ff0969da');
      expect(hex(p[PdTone.onPrimary]), '#ffffffff');
      expect(hex(p[PdTone.ok]), '#ff1a7f37');
      expect(hex(p[PdTone.warn]), '#ff9a6700');
      expect(hex(p[PdTone.danger]), '#ffcf222e');
      expect(hex(p[PdTone.codeString]), '#ff0a3069');
    });

    test('text reads on its background in every palette', () {
      double lum(Color c) => 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b;
      for (final p in [PdPalettes.dark, PdPalettes.dimmed, PdPalettes.light]) {
        final d = (lum(p[PdTone.text]) - lum(p[PdTone.bg])).abs();
        expect(d, greaterThan(.5), reason: p.name.name);
        expect(lum(p[PdTone.bg]) > .5, !p.isDark, reason: p.name.name);
      }
    });

    test('withAccent re-mixes every accent role from the wallpaper colour', () {
      const a = Color(0xFFB4C5FF);
      const on = Color(0xFF1A2D60);
      final p = PdPalettes.dark.withAccent(a, on);
      expect(p.accentFromWallpaper, isTrue);
      expect(hex(p[PdTone.primary]), hex(a));
      expect(hex(p[PdTone.onPrimary]), hex(on));
      expect(hex(p[PdTone.pc]), hex(cssMix(a, .24, PdPalettes.dark[PdTone.bg])));
      expect(hex(p[PdTone.bg]), hex(PdPalettes.dark[PdTone.bg]));
      expect(p == PdPalettes.dark.withAccent(a, on), isTrue);
      expect(p == PdPalettes.dark, isFalse);
    });

    test('the dark ThemeData has the colours of buildPdTheme()', () {
      final t = buildPdThemeFor(PdPalettes.dark);
      expect(t.brightness, Brightness.dark);
      expect(hex(t.colorScheme.surface), hex(PdColors.bg));
      expect(hex(t.colorScheme.primary), hex(PdColors.primary));
      expect(hex(t.scaffoldBackgroundColor), hex(PdColors.bg));
      final l = buildPdThemeFor(PdPalettes.light);
      expect(l.brightness, Brightness.light);
      expect(l.colorScheme.brightness, Brightness.light);
      expect(hex(l.scaffoldBackgroundColor), '#ffffffff');
    });
  });

  group('Auto schedule (themeForTime port)', () {
    PdThemeName at(int h, int m) => themeForTime(DateTime(2026, 12, 25, h, m));

    test('dark 18:00–06:00, dimmed 06:01–10:00, light 10:01–15:00, dimmed 15:01–17:59', () {
      expect(at(0, 0), PdThemeName.dark);
      expect(at(6, 0), PdThemeName.dark);
      expect(at(6, 1), PdThemeName.dimmed);
      expect(at(10, 0), PdThemeName.dimmed);
      expect(at(10, 1), PdThemeName.light);
      expect(at(15, 0), PdThemeName.light);
      expect(at(15, 1), PdThemeName.dimmed);
      expect(at(17, 59), PdThemeName.dimmed);
      expect(at(18, 0), PdThemeName.dark);
      expect(at(23, 59), PdThemeName.dark);
    });

    test('a fixed choice ignores the clock', () {
      final noon = DateTime(2026, 12, 25, 12);
      expect(effectiveTheme(ThemeChoice.auto, noon), PdThemeName.light);
      expect(effectiveTheme(ThemeChoice.dark, noon), PdThemeName.dark);
      expect(effectiveTheme(ThemeChoice.dimmed, noon), PdThemeName.dimmed);
      expect(effectiveTheme(ThemeChoice.light, DateTime(2026, 12, 25, 23)), PdThemeName.light);
    });

    test('nextThemeChange is the next switch minute', () {
      expect(nextThemeChange(DateTime(2026, 12, 25, 5, 30)), DateTime(2026, 12, 25, 6, 1));
      expect(nextThemeChange(DateTime(2026, 12, 25, 6, 1)), DateTime(2026, 12, 25, 10, 1));
      expect(nextThemeChange(DateTime(2026, 12, 25, 12)), DateTime(2026, 12, 25, 15, 1));
      expect(nextThemeChange(DateTime(2026, 12, 25, 16)), DateTime(2026, 12, 25, 18));
      expect(nextThemeChange(DateTime(2026, 12, 25, 18)), DateTime(2026, 12, 26, 6, 1));
      expect(nextThemeChange(DateTime(2026, 12, 31, 23, 59)), DateTime(2027, 1, 1, 6, 1));
    });

    test('choices are stored by name and unknown values read as Auto', () {
      expect(ThemeChoice.parse('dimmed'), ThemeChoice.dimmed);
      expect(ThemeChoice.parse('purple'), ThemeChoice.auto);
      expect(ThemeChoice.parse(null), ThemeChoice.auto);
      expect(ThemeChoice.light.toJson(), 'light');
      expect([for (final c in ThemeChoice.values) c.label], ['Auto', 'Dark', 'Dimmed', 'Light']);
    });
  });
}
