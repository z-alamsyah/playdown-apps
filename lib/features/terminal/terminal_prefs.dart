// Terminal preferences (TERM-2, T6b "Terminal" section): text size, the
// extra keys row and its keys, cursor shape, vibrate on bell, copy when text
// is selected. Kept on the PrefsStore (keys `terminal.*`); the live terminal
// reads them in build, so a change applies at once and survives a restart.
//
// The settings page (T6b / phone Terminal & editor page, W5-B) writes these
// keys; the terminal (this feature) only reads them, except A− / A+ on the
// phone key row, which write the text size.
//
// Owner: W3-C (terminal).

import 'package:flutter/widgets.dart' show BuildContext;

import '../../app/di/di.dart';
import '../prefs/prefs_store.dart';

/// T6b "Cursor": Block / Bar / Line. Bar = a vertical bar, Line = an
/// underline (FEATURE_MAP TERM-2 mapping).
enum TerminalCursor {
  block('Block'),
  bar('Bar'),
  line('Line');

  const TerminalCursor(this.label);

  /// The segment label on T6b.
  final String label;

  /// Stored as its name (PrefsStore values are JSON).
  String toJson() => name;

  static TerminalCursor parse(Object? v) {
    for (final c in values) {
      if (c.name == v) return c;
    }
    return block;
  }
}

/// Which key row a terminal shows when the person has not edited it.
enum TerminalLayout { phone, tablet }

abstract final class TerminalPrefs {
  /// T6b "Text size" (13 px drawn); A− / A+ step it by 1.
  static final textSize = PrefKeys.integer('terminal.textSize', fallback: 13);
  static const minTextSize = 8;
  static const maxTextSize = 20;

  /// T6b "Extra keys row" (on): the keys above the keyboard.
  static final extraKeys = PrefKeys.flag('terminal.extraKeys', fallback: true);

  /// The keys of the row, in order (labels of [termKeyCatalog]). Unset = the
  /// layout's default ([defaultKeys]); the T6b "Edit" list writes it.
  static final keys = PrefKey<List<String>?>.custom(
    'terminal.keys',
    null,
    (j) => j is List ? List<String>.unmodifiable(j.whereType<String>()) : null,
  );

  /// T6b "Cursor" (Block).
  static final cursor = PrefKey<TerminalCursor>.custom('terminal.cursor', TerminalCursor.block, TerminalCursor.parse);

  /// T6b "Vibrate on bell" (on).
  static final vibrateOnBell = PrefKeys.flag('terminal.vibrateOnBell', fallback: true);

  /// T6b "Copy when text is selected" (off).
  static final copyOnSelect = PrefKeys.flag('terminal.copyOnSelect', fallback: false);

  /// The phone row: the T6b list (`esc tab ctrl alt ↑ ↓ ← → ^C`).
  static const phoneKeys = ['esc', 'tab', 'ctrl', 'alt', '↑', '↓', '←', '→', '^C'];

  /// The tablet row: as drawn on T4 (`ctrl esc tab ↑ ↓ ^C`).
  static const tabletKeys = ['ctrl', 'esc', 'tab', '↑', '↓', '^C'];

  static List<String> defaultKeys(TerminalLayout layout) => switch (layout) {
    TerminalLayout.phone => phoneKeys,
    TerminalLayout.tablet => tabletKeys,
  };

  static int clampSize(int v) => v.clamp(minTextSize, maxTextSize);
}

/// Every terminal pref at one moment.
class TerminalSettings {
  const TerminalSettings({
    this.textSize = 13,
    this.extraKeys = true,
    this.keys,
    this.cursor = TerminalCursor.block,
    this.vibrateOnBell = true,
    this.copyOnSelect = false,
  });

  final int textSize;
  final bool extraKeys;

  /// The edited key list, or null for the layout's default.
  final List<String>? keys;
  final TerminalCursor cursor;
  final bool vibrateOnBell;
  final bool copyOnSelect;

  /// The keys shown for [layout]: the edited list (known labels only), else
  /// the layout's default.
  List<String> keysFor(TerminalLayout layout) {
    final k = keys;
    if (k == null) return TerminalPrefs.defaultKeys(layout);
    return [for (final l in k) if (termKeyLabels.contains(l)) l];
  }
}

/// Every label the key row knows (the T6b Edit list offers these).
const termKeyLabels = {'esc', 'tab', 'ctrl', 'alt', '↑', '↓', '←', '→', '↵', '^C', '^D', '^Z', 'home', 'end', 'pgup', 'pgdn'};

/// Reads every terminal pref (rebuilds the watcher on a change of any).
extension WatchTerminalSettings on BuildContext {
  TerminalSettings watchTerminalSettings() => TerminalSettings(
    textSize: TerminalPrefs.clampSize(watchPref(TerminalPrefs.textSize)),
    extraKeys: watchPref(TerminalPrefs.extraKeys),
    keys: watchPref(TerminalPrefs.keys),
    cursor: watchPref(TerminalPrefs.cursor),
    vibrateOnBell: watchPref(TerminalPrefs.vibrateOnBell),
    copyOnSelect: watchPref(TerminalPrefs.copyOnSelect),
  );
}

/// The same in a cubit.
class TerminalSettingsCubit extends ComputedCubit<TerminalSettings> {
  TerminalSettingsCubit(Deps deps) : super(deps, (deps) => TerminalSettings(
  textSize: TerminalPrefs.clampSize(deps.watchPref(TerminalPrefs.textSize)),
  extraKeys: deps.watchPref(TerminalPrefs.extraKeys),
  keys: deps.watchPref(TerminalPrefs.keys),
  cursor: deps.watchPref(TerminalPrefs.cursor),
  vibrateOnBell: deps.watchPref(TerminalPrefs.vibrateOnBell),
  copyOnSelect: deps.watchPref(TerminalPrefs.copyOnSelect),
));
}

void registerTerminalPrefs(Deps deps) {
  deps.lazy<TerminalSettingsCubit>(TerminalSettingsCubit.new, temporary: true);
}
