// Texts of the settings screens that the mockup does not draw (D-3: ported
// from the Tauri Settings.svelte where it has them). The drawn texts come
// from `Mock.*` (lib/data/mock/fixtures.dart), as OWNERSHIP asks.
//
// Owner: W5-B (settings + theme).

abstract final class SettingsTexts {
  // Muted projects page (Tauri "Projects" section).
  static const mutedTitle = 'Muted projects';
  static const mutedHelp = "Silence a project you don't want alerts from.";
  static const mutedEmpty = 'No projects yet. They show here once a computer lists its folders.';

  // Terminal "Edit" (keys row editor).
  static const keysTitle = 'Keys row';
  static const keysHelp = 'Tap a key to take it off the row. Tap one below to add it.';
  static const keysOnRow = 'On the row';
  static const keysMore = 'More keys';
  static const keysEmpty = 'No keys on the row.';
  static const keysReset = 'Reset to default';
  static const done = 'Done';
}
