// The editor feature (W4-C): view / edit, Markdown preview, find / replace,
// go to line, JSON format / minify, text size, changes diff + gutter, save +
// conflict dialog, dirty prompt, autosave, outline, annotate + send notes to
// a session. Import this file only.

export 'data/doc_store.dart';
export 'data/editor_files.dart';
export 'data/editor_link.dart' show EditorLink, PdEditorLink, editorLinkProvider, rpcErrorText;
export 'data/editor_prefs.dart';
export 'data/editor_session.dart';
export 'data/editor_texts.dart';
export 'data/file_kind.dart';
export 'data/notes.dart';
export 'data/open_files.dart';
export 'data/outline.dart';
export 'ui/editor_actions.dart' show EditorActions, confirmCloseEditorTab, editorFlashProvider;
export 'ui/editor_body.dart' show EditorBody, EditorLayout;
export 'ui/editor_pane.dart';
export 'ui/outline_views.dart';
export 'ui/p8_live.dart';
export 'ui/send_bar.dart' show SendTarget, editorSendTargetsProvider, editorSendChoiceProvider, editorNotesChatProvider, EditorSendBar;
