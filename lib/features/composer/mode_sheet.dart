// P4c live Mode sheet: the session's modes from the computer (`meta.modes`).
// Tap = active at once (`ui_mode`), the sheet closes; the red "Bypass
// permissions" asks to confirm first (P4c note 1, PhoneChat.svelte pickMode).
//
// Owner: W3-B (composer).

import 'package:material_ui/material_ui.dart';

import '../../app/di/di.dart';
import '../../data/cubits.dart';
import '../../data/mock/fixtures.dart' show Mock;
import '../../ui/chrome/chrome.dart';
import '../session/data/cubits.dart' show ChatAgentCubit;
import 'composer_cubits.dart';
import 'composer_texts.dart';
import 'live_meta.dart';
import 'sheets.dart';

/// Opens the Mode sheet for [chat]. Completes when it closes.
Future<void> showModeSheet(BuildContext context, ChatRef chat) =>
    showPdSheet<void>(context, (_) => LiveModeSheet(chat: chat));

/// Asks before Bypass permissions (P4c). True = go ahead.
Future<bool> confirmBypass(BuildContext context, ChatRef chat) async {
  final ok = await showPdConfirm<bool>(
    context,
    title: ComposerTexts.bypassTitle,
    message: ComposerTexts.bypassMessage(context.read<ChatAgentCubit>(chat).state),
    actions: const [
      PdDialogAction(ComposerTexts.bypassCancel, false),
      PdDialogAction(ComposerTexts.bypassConfirm, true, style: PdButtonStyle.fill, danger: false),
    ],
  );
  return ok == true;
}

class LiveModeSheet extends StatelessWidget {
  const LiveModeSheet({super.key, required this.chat});

  final ChatRef chat;

  Future<void> _pick(BuildContext context, Json? meta, ModeChoice m) async {
    if (m.id == meta?['mode']) {
      Navigator.of(context).pop();
      return;
    }
    if (m.danger && !await confirmBypass(context, chat)) return;
    if (!context.mounted) return;
    context.read<ComposerPicksCubit>(chat).pick({'op': 'ui_mode', 'mode': m.id}, 'mode', m.id);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final meta = watchPickedMeta(context, chat, context.watch<ChatViewCubit>(chat).state.meta);
    final readOnly = watchChatReadOnly(context, chat);
    return ModeSheetView(
      title: Mock.modeTitle,
      subtitle: Mock.modeSub,
      modes: modeChoices(meta),
      selected: meta?['mode'] is String ? meta!['mode'] as String : null,
      onPick: readOnly ? null : (m) => _pick(context, meta, m),
      scrollable: true,
    );
  }
}
