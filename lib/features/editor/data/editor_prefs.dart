// Editor preferences (T6b "Editor" section, FILE-3): text size, wrap long
// lines, line numbers, tab size, save automatically, open Markdown as
// preview. Kept on the PrefsStore (keys `editor.*`); the editor reads them in
// build, so a change applies at once and survives a restart. The settings
// page (T6b / phone Terminal & editor page, W5-B) writes these keys; the
// editor writes only the text size (⋮ Zoom in / Zoom out).
//
// Defaults are the T6b drawing: 13 px, wrap on, line numbers on, tab 2,
// autosave off, Markdown as preview on.
//
// Owner: W4-C (editor).

import '../../../app/di/di.dart';
import '../../prefs/prefs_store.dart';

abstract final class EditorPrefs {
  /// T6b "Text size" (13 px); ⋮ Zoom in / out step it by 1.
  static final textSize = PrefKeys.integer('editor.textSize', fallback: 13);
  static const minTextSize = 9;
  static const maxTextSize = 24;

  /// T6b "Wrap long lines" (on).
  static final wrap = PrefKeys.flag('editor.wrap', fallback: true);

  /// T6b "Line numbers" (on).
  static final lineNumbers = PrefKeys.flag('editor.lineNumbers', fallback: true);

  /// T6b "Tab size" 2 / 4 (2).
  static final tabSize = PrefKeys.integer('editor.tabSize', fallback: 2);

  /// T6b "Save automatically · One second after you stop typing" (off).
  static final autosave = PrefKeys.flag('editor.autosave', fallback: false);

  /// T6b "Open Markdown as preview" (on).
  static final markdownPreview = PrefKeys.flag('editor.markdownPreview', fallback: true);

  /// How long after the last keystroke an automatic save starts.
  static const autosaveDelay = Duration(seconds: 1);

  static int clampSize(int v) => v.clamp(minTextSize, maxTextSize);
  static int clampTab(int v) => v == 4 ? 4 : 2;
}

/// Every editor pref at one moment. [textSize] is a double so goldens can
/// draw the mockup's 12.5 px `.code`.
class EditorSettings {
  const EditorSettings({
    this.textSize = 13,
    this.wrap = true,
    this.lineNumbers = true,
    this.tabSize = 2,
    this.autosave = false,
    this.markdownPreview = true,
  });

  /// The mockup's code view (`.code` 12.5 px, no wrap): what the goldens draw.
  static const mockup = EditorSettings(textSize: 12.5, wrap: false);

  final double textSize;
  final bool wrap;
  final bool lineNumbers;
  final int tabSize;
  final bool autosave;
  final bool markdownPreview;

  @override
  bool operator ==(Object other) =>
      other is EditorSettings &&
      other.textSize == textSize &&
      other.wrap == wrap &&
      other.lineNumbers == lineNumbers &&
      other.tabSize == tabSize &&
      other.autosave == autosave &&
      other.markdownPreview == markdownPreview;

  @override
  int get hashCode => Object.hash(textSize, wrap, lineNumbers, tabSize, autosave, markdownPreview);
}

/// The editor prefs, recomputed when any changes. Goldens override it with
/// [EditorSettings.mockup].
class EditorSettingsCubit extends ComputedCubit<EditorSettings> {
  EditorSettingsCubit(Deps deps) : super(deps, (deps) => EditorSettings(
  textSize: EditorPrefs.clampSize(deps.watchPref(EditorPrefs.textSize)).toDouble(),
  wrap: deps.watchPref(EditorPrefs.wrap),
  lineNumbers: deps.watchPref(EditorPrefs.lineNumbers),
  tabSize: EditorPrefs.clampTab(deps.watchPref(EditorPrefs.tabSize)),
  autosave: deps.watchPref(EditorPrefs.autosave),
  markdownPreview: deps.watchPref(EditorPrefs.markdownPreview),
));
}

/// ⋮ Zoom in (+1) / Zoom out (−1): writes the text size pref.
Future<void> zoomEditor(PrefsStore prefs, int step) {
  final now = EditorPrefs.clampSize(prefs.get(EditorPrefs.textSize));
  final next = EditorPrefs.clampSize(now + step);
  if (next == now) return Future.value();
  return prefs.set(EditorPrefs.textSize, next);
}

void registerEditorDataEditorPrefs(Deps deps) {
  deps.lazy<EditorSettingsCubit>(EditorSettingsCubit.new, temporary: true);
}
