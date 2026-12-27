// Editor preferences written by the settings page (T6b "Editor" section,
// phone Terminal & editor page) and read by the editor (W4-C, FILE-3).
//
// The editor feature owns the keys (`EditorPrefs` in
// lib/features/editor/data/editor_prefs.dart); this file only points at them
// so the settings page and the editor share one definition (names, defaults,
// text size range 9..24, tab size 2/4).
//
// Owner: W5-B (settings + theme).

import '../../editor/data/editor_prefs.dart';
import '../../prefs/prefs_store.dart';

abstract final class SettingsEditorPrefs {
  /// "Text size" (13 px).
  static PrefKey<int> get textSize => EditorPrefs.textSize;
  static const minTextSize = EditorPrefs.minTextSize;
  static const maxTextSize = EditorPrefs.maxTextSize;

  /// "Wrap long lines" (on).
  static PrefKey<bool> get wrap => EditorPrefs.wrap;

  /// "Line numbers" (on).
  static PrefKey<bool> get lineNumbers => EditorPrefs.lineNumbers;

  /// "Tab size": 2 or 4 (2).
  static PrefKey<int> get tabSize => EditorPrefs.tabSize;
  static const tabSizes = [2, 4];

  /// "Save automatically": one second after typing stops (off).
  static PrefKey<bool> get autoSave => EditorPrefs.autosave;

  /// "Open Markdown as preview" (on).
  static PrefKey<bool> get markdownPreview => EditorPrefs.markdownPreview;

  static int clampSize(int v) => EditorPrefs.clampSize(v);
  static int clampTab(int v) => EditorPrefs.clampTab(v);
}
