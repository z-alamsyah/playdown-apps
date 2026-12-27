// T6b "Terminal" and "Editor" sections (TERM-2, SET-4), live on the prefs:
// the terminal (W3-C) reads `terminal.*`, the editor (W4-C) `editor.*`, so a
// change applies at once and survives a restart. Used by the tablet page
// (two columns) and the phone Terminal & editor page (one column, D-3).
//
// Owner: W5-B (settings + theme).

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/tokens.dart';
import '../../../data/mock/fixtures.dart';
import '../../../ui/chrome/chrome.dart';
import '../../prefs/prefs_store.dart';
import '../../terminal/terminal_prefs.dart';
import '../data/editor_prefs_keys.dart';
import '../data/settings_actions.dart';
import '../data/settings_providers.dart';
import 'extra_keys_sheet.dart';
import 'settings_widgets.dart';

/// Paddings of the rows and headers: the tablet's (`padding-left:0`) or the
/// phone's (16 px each side).
class SettingsSectionStyle {
  const SettingsSectionStyle({required this.header, required this.row, required this.keys, this.atScreenEdge = false});

  final EdgeInsets header;
  final EdgeInsets row;
  final EdgeInsets keys;

  /// The rows run to the screen's right edge (the phone page), so a slider
  /// at the row end must clear the system edge-gesture strip (W5V-3).
  final bool atScreenEdge;

  static const tablet = SettingsSectionStyle(
    header: EdgeInsets.fromLTRB(0, PdSpace.s16, PdSpace.s16, PdSpace.s6),
    row: EdgeInsets.fromLTRB(0, PdSpace.s10, PdSpace.s16, PdSpace.s10),
    keys: EdgeInsets.only(bottom: PdSpace.s6),
  );

  static const phone = SettingsSectionStyle(
    header: EdgeInsets.fromLTRB(PdSpace.s16, PdSpace.s16, PdSpace.s16, PdSpace.s6),
    row: EdgeInsets.symmetric(horizontal: PdSpace.s16, vertical: PdSpace.s10),
    keys: EdgeInsets.fromLTRB(PdSpace.s16, 0, PdSpace.s16, PdSpace.s6),
    atScreenEdge: true,
  );
}

/// T6b "Text size" slider in px: speaks "13 px" with one-px increase /
/// decrease for accessibility (W5V-4) and, on the phone page, keeps the
/// knob out of the right edge-gesture strip: the gap past the row padding
/// that the strip needs goes after the track (W5V-3).
Widget _textSizeSlider(
  BuildContext context,
  SettingsSectionStyle s, {
  required int px,
  required int min,
  required int max,
  required ValueChanged<int> onChanged,
}) {
  final strip = s.atScreenEdge ? MediaQuery.systemGestureInsetsOf(context).right : 0.0;
  return PdValueSlider(
    value: TextSizeScale.toSlider(px, min: min, max: max),
    endInset: math.max(0.0, strip - s.row.right),
    onChanged: (v) {
      final next = TextSizeScale.fromSlider(v, min: min, max: max);
      if (next != px) onChanged(next);
    },
    semanticLabel: Mock.textSize,
    semanticValue: TextSizeScale.label(px),
    increasedValue: px < max ? TextSizeScale.label(px + 1) : null,
    decreasedValue: px > min ? TextSizeScale.label(px - 1) : null,
    onIncrease: px < max ? () => onChanged(px + 1) : null,
    onDecrease: px > min ? () => onChanged(px - 1) : null,
  );
}

Widget _row(SettingsSectionStyle s, String title, {String? subtitle, Widget? trailing, VoidCallback? onTap}) =>
    PdSettingsRow(title: title, subtitle: subtitle, trailing: trailing, padding: s.row, onTap: onTap);

/// A tap anywhere on the row toggles; one toggle node with its state for
/// accessibility.
Widget _switch(SettingsSectionStyle s, String title, bool value, ValueChanged<bool> onChanged, {String? subtitle}) =>
    MergeSemantics(
      child: Semantics(
        toggled: value,
        child: _row(
          s,
          title,
          subtitle: subtitle,
          trailing: PdSwitch(value: value, onChanged: onChanged),
          onTap: () => onChanged(!value),
        ),
      ),
    );

/// T6b "Terminal".
class TerminalPrefsSection extends ConsumerWidget {
  const TerminalPrefsSection({super.key, required this.layout, this.style = SettingsSectionStyle.tablet});

  /// Which default keys row this device shows.
  final TerminalLayout layout;
  final SettingsSectionStyle style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watchTerminalSettings();
    final act = ref.read(settingsActionsProvider);
    final live = ref.watch(settingsLiveProvider);
    // Mock: the design's row (the phone list); live: what this device shows.
    final keys = live ? t.keysFor(layout) : Mock.extraKeys;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PdSettingsHeader(Mock.terminalHeader, padding: style.header),
        _row(
          style,
          Mock.textSize,
          subtitle: TextSizeScale.label(t.textSize),
          trailing: _textSizeSlider(
            context,
            style,
            px: t.textSize,
            min: TerminalPrefs.minTextSize,
            max: TerminalPrefs.maxTextSize,
            onChanged: (px) => act.set(TerminalPrefs.textSize, px),
          ),
        ),
        _switch(style, Mock.extraKeysTitle, t.extraKeys, (v) => act.set(TerminalPrefs.extraKeys, v), subtitle: Mock.extraKeysSub),
        Padding(
          padding: style.keys,
          child: Wrap(
            spacing: PdSpace.s6,
            runSpacing: PdSpace.s6,
            children: [
              for (final k in keys) PdKbd(k, onTap: () => showExtraKeysSheet(context, layout: layout)),
              PdKbd(Mock.extraKeysEdit, dashed: true, onTap: () => showExtraKeysSheet(context, layout: layout)),
            ],
          ),
        ),
        _row(
          style,
          Mock.cursorTitle,
          trailing: PdSegmented(
            small: true,
            width: 200,
            selected: t.cursor.index,
            onChanged: (i) => act.set(TerminalPrefs.cursor, TerminalCursor.values[i]),
            segments: [for (final o in Mock.cursorOptions) PdSegment(o)],
          ),
        ),
        _switch(style, Mock.vibrateOnBell, t.vibrateOnBell, (v) => act.set(TerminalPrefs.vibrateOnBell, v)),
        _switch(style, Mock.copyOnSelect, t.copyOnSelect, (v) => act.set(TerminalPrefs.copyOnSelect, v)),
      ],
    );
  }
}

/// T6b "Editor".
class EditorPrefsSection extends ConsumerWidget {
  const EditorPrefsSection({super.key, this.style = SettingsSectionStyle.tablet});

  final SettingsSectionStyle style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final act = ref.read(settingsActionsProvider);
    final size = SettingsEditorPrefs.clampSize(ref.watchPref(SettingsEditorPrefs.textSize));
    final tab = SettingsEditorPrefs.clampTab(ref.watchPref(SettingsEditorPrefs.tabSize));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PdSettingsHeader(Mock.editorHeader, padding: style.header),
        _row(
          style,
          Mock.textSize,
          subtitle: TextSizeScale.label(size),
          trailing: _textSizeSlider(
            context,
            style,
            px: size,
            min: SettingsEditorPrefs.minTextSize,
            max: SettingsEditorPrefs.maxTextSize,
            onChanged: (px) => act.set(SettingsEditorPrefs.textSize, px),
          ),
        ),
        _switch(style, Mock.wrapLines, ref.watchPref(SettingsEditorPrefs.wrap), (v) => act.set(SettingsEditorPrefs.wrap, v)),
        _switch(
          style,
          Mock.lineNumbers,
          ref.watchPref(SettingsEditorPrefs.lineNumbers),
          (v) => act.set(SettingsEditorPrefs.lineNumbers, v),
        ),
        _row(
          style,
          Mock.tabSize,
          trailing: PdSegmented(
            small: true,
            width: 130,
            selected: tab == 4 ? 1 : 0,
            onChanged: (i) => act.set(SettingsEditorPrefs.tabSize, SettingsEditorPrefs.tabSizes[i]),
            segments: [for (final o in Mock.tabSizes) PdSegment(o)],
          ),
        ),
        _switch(
          style,
          Mock.saveAutomatically,
          ref.watchPref(SettingsEditorPrefs.autoSave),
          (v) => act.set(SettingsEditorPrefs.autoSave, v),
          subtitle: Mock.saveAutomaticallySub,
        ),
        _switch(
          style,
          Mock.openMarkdownPreview,
          ref.watchPref(SettingsEditorPrefs.markdownPreview),
          (v) => act.set(SettingsEditorPrefs.markdownPreview, v),
        ),
      ],
    );
  }
}
