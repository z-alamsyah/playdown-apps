// T6b "Edit" on the extra keys row (TERM-2): which keys the terminal's row
// shows, in order. The design does not draw the editor (D-3); it is a sheet
// in the v5 components: the keys on the row (tap = take off), the other
// keys the terminal knows (tap = add at the end), and Reset to default.
// Writes `terminal.keys` (TerminalPrefs.keys), which the terminal reads.
//
// Owner: W5-B (settings + theme).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/tokens.dart';
import '../../../ui/chrome/chrome.dart';
import '../../prefs/prefs_store.dart';
import '../../terminal/terminal_prefs.dart';
import 'settings_texts.dart';

Future<void> showExtraKeysSheet(BuildContext context, {required TerminalLayout layout}) =>
    showPdSheet<void>(context, (_) => ExtraKeysSheet(layout: layout));

/// Every key the row can hold, in the order the editor offers them.
const extraKeyCatalog = ['esc', 'tab', 'ctrl', 'alt', '↑', '↓', '←', '→', '↵', '^C', '^D', '^Z', 'home', 'end', 'pgup', 'pgdn'];

class ExtraKeysSheet extends ConsumerWidget {
  const ExtraKeysSheet({super.key, required this.layout});

  final TerminalLayout layout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.read(prefsStoreProvider);
    final keys = ref.watchTerminalSettings().keysFor(layout);
    final more = [for (final k in extraKeyCatalog) if (termKeyLabels.contains(k) && !keys.contains(k)) k];
    void save(List<String> next) => prefs.set(TerminalPrefs.keys, next);
    final label = PdText.label;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: PdSheet(
        title: SettingsTexts.keysTitle,
        action: SettingsTexts.done,
        onAction: () => Navigator.of(context).maybePop(),
        subtitle: SettingsTexts.keysHelp,
        bottomPadding: PdSpace.s16 + MediaQuery.paddingOf(context).bottom,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(PdSpace.s24, PdSpace.s8, PdSpace.s24, PdSpace.s8),
            child: Text(SettingsTexts.keysOnRow.toUpperCase(), style: label),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: PdSpace.s24),
            child: keys.isEmpty
                ? Text(SettingsTexts.keysEmpty, style: PdText.small)
                : Wrap(
                    key: const ValueKey('keys-on-row'),
                    spacing: PdSpace.s6,
                    runSpacing: PdSpace.s6,
                    children: [
                      for (final k in keys) PdKbd(k, onTap: () => save([for (final x in keys) if (x != k) x])),
                    ],
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(PdSpace.s24, PdSpace.s16, PdSpace.s24, PdSpace.s8),
            child: Text(SettingsTexts.keysMore.toUpperCase(), style: label),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: PdSpace.s24),
            child: Wrap(
              key: const ValueKey('keys-more'),
              spacing: PdSpace.s6,
              runSpacing: PdSpace.s6,
              children: [
                for (final k in more) PdKbd(k, dashed: true, onTap: () => save([...keys, k])),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(PdSpace.s16, PdSpace.s12, PdSpace.s16, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: PdButton.text(
                SettingsTexts.keysReset,
                size: PdButtonSize.small,
                onPressed: () => prefs.remove(TerminalPrefs.keys),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
