// The editor's dialogs, in the v5 dialog (PdDialog / PdConfirmDialog):
//  - save conflict: Replace / Use the server's / Compare first (desktop
//    texts, groups.svelte.ts saveNow);
//  - closing a dirty tab: Save / Discard / Cancel, or Keep open / Discard
//    while the computer is offline;
//  - a note on a line (Annotate): add, edit, delete.
//
// Owner: W4-C (editor).

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../ui/chrome/chrome.dart';
import '../data/doc_store.dart';
import '../data/editor_texts.dart';

double _dialogWidth(BuildContext context) =>
    (MediaQuery.sizeOf(context).width - 2 * PdSpace.s24).clamp(0, PdSize.dialogWidth).toDouble();

/// Asks what to do with a save the computer refused (newer file there).
Future<ConflictChoice?> showConflictDialog(BuildContext context) => showPdConfirm<ConflictChoice>(
  context,
  title: EditorTexts.conflictTitle,
  message: '${EditorTexts.conflictWhy}\n\n${EditorTexts.conflictBody}',
  width: _dialogWidth(context),
  actions: const [
    PdDialogAction(EditorTexts.conflictReplace, ConflictChoice.replace, style: PdButtonStyle.fill),
    PdDialogAction(EditorTexts.conflictTheirs, ConflictChoice.theirs, danger: true),
    PdDialogAction(EditorTexts.conflictCompare, ConflictChoice.compare),
  ],
);

enum DirtyChoice { save, discard, cancel }

/// Closing a file with unsaved edits. Dismissing = Cancel.
Future<DirtyChoice> showDirtyDialog(BuildContext context, String name) async =>
    await showPdConfirm<DirtyChoice>(
      context,
      title: EditorTexts.dirtyTitle(name),
      message: EditorTexts.dirtyBody,
      width: _dialogWidth(context),
      actions: const [
        PdDialogAction(EditorTexts.dirtySave, DirtyChoice.save, style: PdButtonStyle.fill),
        PdDialogAction(EditorTexts.dirtyDiscard, DirtyChoice.discard, danger: true),
        PdDialogAction(EditorTexts.dirtyCancel, DirtyChoice.cancel),
      ],
    ) ??
    DirtyChoice.cancel;

/// The same while the computer is offline: it cannot be saved now.
Future<DirtyChoice> showDirtyOfflineDialog(BuildContext context, String name) async =>
    await showPdConfirm<DirtyChoice>(
      context,
      title: EditorTexts.dirtyOfflineTitle,
      message: EditorTexts.dirtyOfflineBody(name),
      width: _dialogWidth(context),
      actions: const [
        PdDialogAction(EditorTexts.dirtyKeepOpen, DirtyChoice.cancel, style: PdButtonStyle.fill),
        PdDialogAction(EditorTexts.dirtyDiscard, DirtyChoice.discard, danger: true),
      ],
    ) ??
    DirtyChoice.cancel;

/// What the note dialog returned.
sealed class NoteEdit {
  const NoteEdit();
}

class NoteText extends NoteEdit {
  const NoteText(this.text);
  final String text;
}

class NoteDeleted extends NoteEdit {
  const NoteDeleted();
}

/// Writes a note on a line ("Note · line 59"): a new one ([initial] null)
/// or an existing one (Delete offered). Null = cancelled; an empty text on
/// a new note is cancelled too.
Future<NoteEdit?> showNoteDialog(BuildContext context, {required String label, String? quote, String? initial}) =>
    showPdDialog<NoteEdit>(context, (ctx) => _NoteDialog(label: label, quote: quote, initial: initial, width: _dialogWidth(ctx)));

class _NoteDialog extends StatefulWidget {
  const _NoteDialog({required this.label, this.quote, this.initial, required this.width});

  final String label;
  final String? quote;
  final String? initial;
  final double width;

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  late final _ctl = TextEditingController(text: widget.initial ?? '');

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _done() {
    final t = _ctl.text.trim();
    if (t.isEmpty) {
      Navigator.of(context).pop(widget.initial == null ? null : const NoteDeleted());
      return;
    }
    Navigator.of(context).pop(NoteText(t));
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.initial != null;
    final quote = widget.quote?.trim() ?? '';
    return PdDialog(
      title: widget.label,
      width: widget.width,
      children: [
        if (quote.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(PdSpace.s24, 0, PdSpace.s24, PdSpace.s10),
            child: Text(
              quote,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: PdText.code.copyWith(color: PdColors.muted, height: 1.4),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: PdSpace.s24),
          child: TextField(
            key: const ValueKey('editor-note-field'),
            controller: _ctl,
            autofocus: true,
            minLines: 2,
            maxLines: 6,
            style: PdText.body,
            cursorColor: PdColors.primary,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              isDense: true,
              hintText: EditorTexts.noteHint,
              hintStyle: PdText.body.copyWith(color: PdColors.faint),
              enabledBorder: const UnderlineInputBorder(borderSide: BorderSide(color: PdColors.outline)),
              focusedBorder: const UnderlineInputBorder(borderSide: BorderSide(color: PdColors.primary)),
            ),
          ),
        ),
        PdFullButtons(
          row: !editing,
          children: [
            PdButton.fill(
              editing ? EditorTexts.noteSave : EditorTexts.noteAdd,
              size: PdButtonSize.large,
              expand: true,
              onPressed: _done,
            ),
            if (editing)
              PdButton(
                EditorTexts.noteDelete,
                size: PdButtonSize.large,
                expand: true,
                foreground: PdColors.danger,
                onPressed: () => Navigator.of(context).pop(const NoteDeleted()),
              ),
            PdButton(
              EditorTexts.noteCancel,
              size: PdButtonSize.large,
              expand: true,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ],
    );
  }
}
