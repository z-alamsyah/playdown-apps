// The Annotate send bar (T3b `.sendbar`: "2 notes in 1 file · Clear · Send
// to Wave 2 build ▾"). The ▾ button lists the agent (chat) sessions of the
// computer, this folder's first; picking one sends every note of the
// computer to it as one message (FILE-6). The notes are cleared once the
// turn arrived; a busy session keeps them (message shown).
//
// Owner: W4-C (editor).

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../app/di/di.dart';
import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../data/sync/chat_sync.dart';
import '../../../screens/tablet_b/widgets/glyphs.dart' show WsSendBar;
import '../../../ui/chrome/chrome.dart';
import '../../sessions/data/cubits.dart';
import '../../sessions/data/sessions.dart' show FolderKey;
import '../data/editor_texts.dart';
import '../data/file_kind.dart';
import '../data/notes.dart';
import '../data/open_files.dart';

/// An agent session the notes can go to.
@immutable
class SendTarget {
  const SendTarget(this.chat, this.name);
  final ChatRef chat;
  final String name;

  @override
  bool operator ==(Object other) => other is SendTarget && other.chat == chat && other.name == name;

  @override
  int get hashCode => Object.hash(chat, name);
}

/// The chat sessions of the folder's computer, the folder's own first.
/// Goldens override it ("Wave 2 build").
class EditorSendTargetsCubit extends ComputedCubit<List<SendTarget>> {
  EditorSendTargetsCubit(Deps deps, EditorFolder f)
    : super(deps, (deps) {
        final own = deps.watch<FolderSessionsCubit>(FolderKey(f.computer, f.root)).state;
        final all = deps.watch<SessionsOfComputerCubit>(f.computer).state?.sessions ?? const [];
        final seen = <String>{};
        return [
          for (final s in [...own, ...all])
            if (s.chat && !s.cached && seen.add(s.id)) SendTarget(ChatRef(s.computer, s.id), s.name),
        ];
      });
}

class EditorSendChoiceCubit extends AppCubit<ChatRef?> {
  EditorSendChoiceCubit(Deps deps, this.folder) : super(null);

  final EditorFolder folder;

  void pick(ChatRef c) => emit(c);
}

/// The send bar; shown while Annotate is on and the computer has notes.
class EditorSendBar extends StatefulWidget {
  const EditorSendBar({super.key, required this.folder, required this.onMessage});

  final EditorFolder folder;

  /// Shows a short message ("Notes sent to …", busy).
  final ValueChanged<String> onMessage;

  @override
  State<EditorSendBar> createState() => _EditorSendBarState();
}

class _EditorSendBarState extends State<EditorSendBar> {
  bool _sending = false;

  SendTarget? _target(List<SendTarget> targets) {
    final picked = context.watch<EditorSendChoiceCubit>(widget.folder).state;
    if (targets.isEmpty) return null;
    return targets.firstWhere((t) => t.chat == picked, orElse: () => targets.first);
  }

  void _menu(BuildContext anchor, List<SendTarget> targets, SendTarget? current) {
    if (targets.isEmpty) {
      widget.onMessage(EditorTexts.noSessions);
      return;
    }
    final box = anchor.findRenderObject() as RenderBox?;
    final origin = box?.localToGlobal(Offset.zero) ?? Offset.zero;
    final screen = MediaQuery.sizeOf(context);
    final rows = targets.length.clamp(1, 8);
    showPdMenu(
      context,
      right: (screen.width - origin.dx - (box?.size.width ?? 0)).clamp(8.0, screen.width),
      top: (origin.dy - 12 - rows * 48.0).clamp(8.0, screen.height),
      entries: [
        for (final t in targets.take(8))
          PdMenuEntry.item(
            icon: t == current ? PdIcons.check : PdIcons.chat,
            label: t.name,
            onTap: () => unawaited(_send(t)),
          ),
      ],
    );
  }

  Future<void> _send(SendTarget t) async {
    if (_sending) return;
    context.read<EditorSendChoiceCubit>(widget.folder).pick(t.chat);
    setState(() => _sending = true);
    // Keep the chat engine alive until the outcome is known.
    final chat = context.deps.lease<NotesChat>(t.chat);
    try {
      final r = await sendNotes(
        store: context.read<NotesStore>(),
        computer: widget.folder.computer,
        chat: chat.it,
        relativeOf: (p) => relativePath(widget.folder.root, p),
      );
      switch (r) {
        case NotesSent():
          widget.onMessage(EditorTexts.notesSent(t.name));
        case NotesNotSent(:final why):
          if (why == 'nothing') break;
          widget.onMessage(why == 'busy' ? EditorTexts.notesBusy(t.name) : EditorTexts.notesFailed(why));
      }
    } finally {
      chat.release();
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.read<NotesStore>();
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final c = widget.folder.computer;
        final n = store.count(c);
        if (n == 0) return const SizedBox.shrink();
        final targets = this.context.watch<EditorSendTargetsCubit>(widget.folder).state;
        final current = _target(targets);
        final label = _sending
            ? EditorTexts.sending
            : (current == null ? EditorTexts.sendToNone : EditorTexts.sendTo(current.name));
        return WsSendBar(
          label: EditorTexts.notesLabel(n, store.fileCount(c)),
          actions: [
            PdToolbarButton(label: EditorTexts.clear, onPressed: _sending ? null : () => store.clearAll(c)),
            Builder(
              builder: (b) => PdButton.fill(
                label,
                key: const ValueKey('editor-send-notes'),
                size: PdButtonSize.small,
                onPressed: _sending ? null : () => _menu(b, targets, current),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Text style re-export for the bar's label width checks in tests.
const editorSendBarHeight = PdSize.sendBar;

void registerEditorSendBar(Deps deps) {
  deps.keyed<EditorSendTargetsCubit, EditorFolder>(EditorSendTargetsCubit.new, temporary: true);
  // The session picked last per folder (the button shows it).
  // How notes reach a chat: its sync engine (`ui_send`). Kept alive by the
  // send bar until the outcome is known. Tests override it.
  deps.keyed<NotesChat, ChatRef>((deps, chat) => ChatSyncNotesChat(deps.read<ChatSync>(chat)), temporary: true);
  deps.keyed<EditorSendChoiceCubit, EditorFolder>(EditorSendChoiceCubit.new);
}
