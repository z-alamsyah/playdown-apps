// P4d live Model sheet: the models from Claude on that computer (older ones
// folded under "Earlier versions"), the Effort slider with "Auto"
// (`ui_effort`), and Ultracode when the session offers it (`ultraOk`).
// PhoneChat.svelte model sheet: model rows send `ui_model` and close; effort
// is disabled while Claude works ("wait until Claude is idle", the desktop
// ignores it then); Ultracode row "Ultracode on/off · Tap to turn off/on".
//
// Contract (wave 3): W3-A opens it with [showModelSheet].
//
// Owner: W3-B (composer).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/mock/fixtures.dart' show Mock;
import '../../data/providers.dart';
import '../../ui/chrome/chrome.dart';
import 'composer_providers.dart';
import 'composer_texts.dart';
import 'live_meta.dart';
import 'sheets.dart';

/// Opens the P4d Model sheet (models, Earlier versions, Effort + Auto,
/// Ultracode) for one session ([sessionId] = the desktop's row id of the
/// chat). Completes when the sheet closes.
Future<void> showModelSheet(
  BuildContext context, {
  required String computerId,
  required String sessionId,
}) =>
    showPdSheet<void>(context, (_) => LiveModelSheet(chat: ChatRef(computerId, sessionId)));

class LiveModelSheet extends ConsumerWidget {
  const LiveModelSheet({super.key, required this.chat});

  final ChatRef chat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A pick shows at once (composerPicksProvider).
    final meta = watchPickedMeta(ref, chat, ref.watch(chatViewProvider(chat)).meta);
    final readOnly = watchChatReadOnly(ref, chat);
    final busy = isBusy(meta);
    final picks = ref.read(composerPicksProvider(chat).notifier);
    // Auto = no effort set (`meta.effort` null).
    void pickEffort(String id) {
      if (id == (effortOf(meta) ?? 'auto')) return;
      picks.pick({'op': 'ui_effort', 'level': id}, 'effort', id == 'auto' ? null : id);
    }

    final levels = effortLevels(meta);
    final effortId = effortOf(meta) ?? 'auto';
    final index = levels.indexWhere((l) => l.id == effortId);
    final effortName = index >= 0 ? levels[index].label : Mock.effortAuto;
    final canEffort = !readOnly && !busy;
    final ultra = ultraOn(meta);

    return ModelSheetView(
      title: Mock.modelTitle,
      models: modelChoices(meta),
      isSelected: (m) => isCurrentModel(meta, m.value),
      onPick: readOnly
          ? null
          : (m) {
              if (!isCurrentModel(meta, m.value)) {
                picks.pick({'op': 'ui_model', 'model': m.value}, 'model', m.value);
              }
              Navigator.of(context).pop();
            },
      earlierLabel: Mock.earlierVersions,
      effortTitle: busy ? 'Effort · $effortName (${ComposerTexts.effortBusy})' : 'Effort · $effortName',
      effortLabels: [for (final l in levels) l.label],
      effort: index,
      autoLabel: Mock.effortAuto,
      effortEnabled: canEffort,
      onEffort: (i) => pickEffort(levels[i].id),
      onAuto: () => pickEffort('auto'),
      extra: [
        if (ultraOffered(meta))
          PdRow(
            key: const ValueKey('effort-ultracode'),
            title: ultra ? ComposerTexts.ultracodeOn : ComposerTexts.ultracodeOff,
            subtitles: [ultra ? ComposerTexts.ultracodeTurnOff : ComposerTexts.ultracodeTurnOn],
            selected: ultra,
            trailing: ultra ? const PdRowCheckMark() : null,
            opacity: canEffort ? 1 : .45,
            onTap: canEffort
                ? () => picks.pick({'op': 'ui_effort', 'level': 'ultracode', 'on': !ultra}, 'ultra', !ultra)
                : null,
          ),
      ],
      scrollable: true,
    );
  }
}
