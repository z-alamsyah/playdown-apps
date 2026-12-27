// P4c live Mode sheet: the session's modes from the computer (`meta.modes`).
// Tap = active at once (`ui_mode`), the sheet closes; the red "Bypass
// permissions" asks to confirm first (P4c note 1, PhoneChat.svelte pickMode).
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

/// Opens the Mode sheet for [chat]. Completes when it closes.
Future<void> showModeSheet(BuildContext context, ChatRef chat) =>
    showPdSheet<void>(context, (_) => LiveModeSheet(chat: chat));

/// Asks before Bypass permissions (P4c). True = go ahead.
Future<bool> confirmBypass(BuildContext context) async {
  final ok = await showPdConfirm<bool>(
    context,
    title: ComposerTexts.bypassTitle,
    message: ComposerTexts.bypassMessage,
    actions: const [
      PdDialogAction(ComposerTexts.bypassCancel, false),
      PdDialogAction(ComposerTexts.bypassConfirm, true, style: PdButtonStyle.fill, danger: false),
    ],
  );
  return ok == true;
}

class LiveModeSheet extends ConsumerWidget {
  const LiveModeSheet({super.key, required this.chat});

  final ChatRef chat;

  Future<void> _pick(BuildContext context, WidgetRef ref, Json? meta, ModeChoice m) async {
    if (m.id == meta?['mode']) {
      Navigator.of(context).pop();
      return;
    }
    if (m.danger && !await confirmBypass(context)) return;
    if (!context.mounted) return;
    ref.read(composerPicksProvider(chat).notifier).pick({'op': 'ui_mode', 'mode': m.id}, 'mode', m.id);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final meta = watchPickedMeta(ref, chat, ref.watch(chatViewProvider(chat)).meta);
    final readOnly = watchChatReadOnly(ref, chat);
    return ModeSheetView(
      title: Mock.modeTitle,
      subtitle: Mock.modeSub,
      modes: modeChoices(meta),
      selected: meta?['mode'] is String ? meta!['mode'] as String : null,
      onPick: readOnly ? null : (m) => _pick(context, ref, meta, m),
      scrollable: true,
    );
  }
}
