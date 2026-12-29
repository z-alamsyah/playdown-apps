// Pieces shared by P9, T6 / T6b and the settings sub-pages.
//
// Owner: W5-B (settings + theme).

import 'package:material_ui/material_ui.dart';

import '../../../data/mock/fixtures.dart';
import '../../../screens/phone_c/widgets/common.dart' show pcBack, PcRoutes;
import '../../../ui/chrome/chrome.dart';
import '../theme/palettes.dart';
import '../theme/schedule.dart';

/// The `.th .pv2` previews. They show each theme itself, so their colours
/// are fixed (never the active palette).
const settingsThemePreviews = {
  'Auto': PdThemePreview(
    background: PdThemePreviewColors.autoLeft,
    backgroundRight: PdThemePreviewColors.autoRight,
    accent: PdThemePreviewColors.autoAccent,
    line: PdThemePreviewColors.autoLine,
  ),
  'Dark': PdThemePreview(
    background: PdThemePreviewColors.darkBg,
    accent: PdThemePreviewColors.darkAccent,
    line: PdThemePreviewColors.darkLine,
  ),
  'Dimmed': PdThemePreview(
    background: PdThemePreviewColors.dimmedBg,
    accent: PdThemePreviewColors.dimmedAccent,
    line: PdThemePreviewColors.dimmedLine,
  ),
  'Light': PdThemePreview(
    background: PdThemePreviewColors.lightBg,
    accent: PdThemePreviewColors.lightAccent,
    line: PdThemePreviewColors.lightLine,
    border: PdThemePreviewColors.lightBorder,
  ),
};

/// The choice behind a tile label of `Mock.themes`.
ThemeChoice themeChoiceOfLabel(String label) =>
    ThemeChoice.values.firstWhere((c) => c.label == label, orElse: () => ThemeChoice.auto);

/// The four tiles (labels from `Mock.themes`), [selected] highlighted.
List<PdThemeTile> settingsThemeTiles(ThemeChoice selected, ValueChanged<ThemeChoice> onPick) => [
  for (final t in Mock.themes)
    PdThemeTile(
      label: t,
      preview: settingsThemePreviews[t]!,
      selected: themeChoiceOfLabel(t) == selected,
      onTap: () => onPick(themeChoiceOfLabel(t)),
    ),
];

/// T6b "Text size" slider ↔ px. The design draws 13 px at 30% of the track;
/// the scale is linear on each side of that point (8 px at 0, 20 px at 1).
abstract final class TextSizeScale {
  static const knotPx = 13;
  static const knotAt = .3;

  static double toSlider(int px, {int min = 8, int max = 20}) {
    final v = px.clamp(min, max);
    if (v <= knotPx) return knotPx == min ? 0 : knotAt * (v - min) / (knotPx - min);
    return knotAt + (1 - knotAt) * (v - knotPx) / (max - knotPx);
  }

  static int fromSlider(double t, {int min = 8, int max = 20}) {
    final x = t.clamp(0.0, 1.0);
    final px = x <= knotAt ? min + (knotPx - min) * x / knotAt : knotPx + (max - knotPx) * (x - knotAt) / (1 - knotAt);
    return px.round().clamp(min, max);
  }

  static String label(int px) => '$px px';
}

/// Back from a settings sub-page: pops the page (pushed with
/// [pushSettingsPage]), else goes to Settings.
void settingsBack(BuildContext context) {
  final nav = Navigator.maybeOf(context);
  if (nav != null && nav.canPop()) {
    nav.pop();
  } else {
    pcBack(context, PcRoutes.settings);
  }
}

/// Opens a settings sub-page (Muted projects, Terminal & editor) on top of
/// the current route. A page-less route: no route table entry is needed.
Future<void> pushSettingsPage(BuildContext context, Widget page) =>
    Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => page));
