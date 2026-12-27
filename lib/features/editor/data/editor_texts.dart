// Every text the editor shows that is not drawn in the mockup (those come
// from Mock / WsMock / PcMock so they are never retyped). Texts ported from
// the desktop keep its wording (D-3): the conflict dialog and the JSON
// messages are `PD/src/lib/stores/groups.svelte.ts`, the notes prompt is
// `PD/src/lib/stores/annotations.svelte.ts`.
//
// Owner: W4-C (editor).

abstract final class EditorTexts {
  // ---- save / conflict (groups.svelte.ts saveNow, remote/core.ts)
  static const conflictTitle = 'Save';
  static const conflictWhy = 'This file changed on the computer since you opened it.';
  static const conflictBody =
      "Replace it with your version, or drop your changes and load the server's? "
      '"Compare first" keeps your changes unsaved and shows both side by side; '
      "save again when you've decided.";
  static const conflictReplace = 'Replace';
  static const conflictTheirs = "Use the server's";
  static const conflictCompare = 'Compare first';
  static String couldNotSave(String name, String why) => "Couldn't save $name: $why";
  static const tooBigToSave = "files over 10 MB can't be saved to a server from here";

  // ---- closing a dirty tab (user decision 2026-12-27: Save / Discard / Cancel)
  static String dirtyTitle(String name) => 'Save changes to $name?';
  static const dirtyBody = "Your changes are lost if you don't save them.";
  static const dirtySave = 'Save';
  static const dirtyDiscard = 'Discard';
  static const dirtyCancel = 'Cancel';
  static const dirtyOfflineTitle = "Can't save while the computer is offline.";
  static String dirtyOfflineBody(String name) => 'Keep $name open to save it later, or discard your changes.';
  static const dirtyKeepOpen = 'Keep open';

  // ---- JSON (groups.svelte.ts transformActiveJson)
  static const alreadyFormatted = 'Already formatted';
  static const jsonFormatted = 'JSON formatted ✓';
  static String invalidJson(int? line, String why) => 'Invalid JSON${line == null ? '' : ' (line $line)'}: $why';

  // ---- menus (WsMock.editorMenu labels are reused for the tablet ⋮)
  static const find = 'Find';
  static const goToLine = 'Go to line';
  static const changes = 'Changes';
  static const preview = 'Preview';
  static const editSource = 'Edit';
  static const formatJson = 'Format JSON';
  static const minifyJson = 'Minify JSON';
  static const zoomIn = 'Zoom in';
  static const zoomOut = 'Zoom out';
  static const copyPath = 'Copy path';
  static const openInBrowser = 'Open in Browser';
  static const copyRelativePath = 'Copy relative path';
  static const copied = 'Copied';
  static const edit = 'Edit';
  static const more = 'More';
  static const close = 'Close';
  static const annotate = 'Annotate';
  static const closeFile = 'Close file';

  // ---- find / go to line
  static String matchLabel(int index, int count) => '${count == 0 ? 0 : index + 1} of $count';
  static const findHint = 'Find';
  static const goToLineHint = 'Go to line';
  static String noSuchLine(int count) => 'Line 1 to $count';

  // ---- loading / errors
  static const loading = 'Loading…';
  static const tryAgain = 'Try again';
  static String tooLarge(String size) => 'This file is too large to open here ($size).';
  static const notText = "This file isn't text, so it can't be opened in the editor.";
  static const imageTooLarge = 'Image too large to preview (>25 MB)';
  /// Offline, and never opened here.
  static const notKept = 'This file is not saved on this device yet. It opens when the computer is online.';
  static const offline = 'not connected to the computer';
  static const viewOnlyNoSave = 'This device may only look: changes cannot be saved.';
  static const gone = 'This file is no longer on the computer.';
  static const reloaded = 'Updated from the computer';

  // ---- changes (git HEAD diff, DiffPane / gitGutter)
  static const noChanges = 'No changes since the last commit.';
  static const notInGit = 'This file is not in a git repository, or it is new.';
  static String headTitle(String name) => '$name (HEAD)';
  static String yoursTitle(String name) => '$name (your changes)';
  static const onComputer = 'On the computer';
  static const yours = 'Yours';

  // ---- outline
  static const outlineEmptyFile = 'No symbols in this file.';

  // ---- notes (annotations.svelte.ts, AnnotationPanel.svelte)
  static String noteLabel(int line) => 'Note · line $line';
  static const noteHint = 'What should change here?';
  static const noteAdd = 'Add note';
  static const noteSave = 'Save';
  static const noteDelete = 'Delete note';
  static const noteCancel = 'Cancel';
  static String notesLabel(int notes, int files) =>
      '$notes ${notes == 1 ? 'note' : 'notes'} in $files ${files == 1 ? 'file' : 'files'}';
  static const clear = 'Clear';
  static String sendTo(String name) => 'Send to $name ▾';
  static const sendToNone = 'Send to a session ▾';
  static const noSessions = 'No agent session is open on this computer.';
  static const sending = 'Sending…';
  static String notesSent(String name) => 'Notes sent to $name';
  static String notesBusy(String name) => '$name is busy: the notes are kept. Send again when it is free.';
  static String notesFailed(String why) => 'The notes were not sent ($why): they are kept.';
  static const promptIntro =
      'Apply the following review feedback. For each item, locate the quoted text near the given line and revise it according to the comment.';
}
