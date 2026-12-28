// The editor's commands, shared by the phone (P8 app bar / ⋮) and the tablet
// (T3b toolbar / ⋮): Save with the conflict dialog, Format / Minify JSON,
// Zoom, Copy path / relative path, closing a dirty file (Save / Discard /
// Cancel), and the short messages the editor shows ([EditorFlashCubit]).
//
// Owner: W4-C (editor).

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../app/di/di.dart';
import '../../downloads/data/downloads.dart';
import '../../prefs/prefs_store.dart';
import '../data/doc_store.dart';
import '../data/editor_link.dart';
import '../data/editor_prefs.dart';
import '../data/editor_session.dart';
import '../data/editor_texts.dart';
import '../data/file_kind.dart';
import '../data/json_tools.dart';
import 'dialogs.dart';

/// A short message under the editor (3.5 s), per open file.
class EditorFlashCubit extends AppCubit<String?> {
  EditorFlashCubit(Deps deps, this.key) : super(null) {
    onClose(() => _timer?.cancel());
  }

  final DocKey key;
  static const shownFor = Duration(milliseconds: 3500);
  Timer? _timer;

  void show(String message) {
    _timer?.cancel();
    emit(message);
    _timer = Timer(shownFor, () => emit(null));
  }

  void clear() {
    _timer?.cancel();
    emit(null);
  }
}

class EditorActions {
  EditorActions(this.deps, this.key, {required this.root});

  final Deps deps;
  final DocKey key;

  /// The folder the file was opened from (relative paths, git HEAD).
  final String root;

  EditorDocs get docs => deps.read<EditorDocs>(key.computer);
  EditorSession get session => deps.read<EditorSession>(key);
  EditorDocument? get doc => docs[key.path];
  bool get viewOnly => deps.read<EditorReadOnlyCubit>(key.computer).state;
  bool get dirty => docs.isDirty(key.path);
  bool get isJson => fileKindOf(key.path) == FileKind.json;

  /// A copy of the file as it is on the computer, for this device.
  void download() => deps.read<DownloadsCubit>().start(key.computer, key.path);

  void flash(String m) => deps.read<EditorFlashCubit>(key).show(m);

  /// Saves; a conflict asks Replace / Use the server's / Compare first.
  /// True when the file is saved (or had nothing to save).
  Future<bool> save(BuildContext context) async {
    final r = await docs.save(key.path);
    switch (r) {
      case SaveDone():
      case SaveNothing():
        return true;
      case SaveFailed():
        return false; // the store already said why
      case SaveConflict():
        if (!context.mounted) return false;
        return resolveConflict(context);
    }
  }

  /// Asks about a refused save and carries out the answer.
  Future<bool> resolveConflict(BuildContext context) async {
    final choice = await showConflictDialog(context);
    if (choice == null) {
      final d = doc;
      if (d != null) d.conflictPending = false;
      return false;
    }
    final r = await docs.resolveConflict(key.path, choice);
    if (choice == ConflictChoice.compare && session.changes) session.toggleChanges();
    return r is SaveDone;
  }

  /// ⋮ Format JSON / Minify JSON.
  void json({required bool format}) {
    final d = doc;
    if (d == null || !d.ready) return;
    final r = format ? formatJson(d.content) : minifyJson(d.content);
    if (r.ok && r.changed) docs.replaceContent(key.path, r.text!);
    if (!r.ok && r.errorLine != null) session.reveal(r.errorLine!);
    flash(r.message);
  }

  /// ⋮ Zoom in / Zoom out (the editor text size pref).
  Future<void> zoom(int step) => zoomEditor(deps.read<PrefsStore>(), step);

  Future<void> copyPath({bool relative = false}) async {
    final text = relative ? relativePath(root, key.path) : key.path;
    await Clipboard.setData(ClipboardData(text: text));
    flash(EditorTexts.copied);
  }

  /// Before closing the file: Save / Discard / Cancel when it has unsaved
  /// edits. True when it may close (its document is then dropped).
  Future<bool> confirmClose(BuildContext context) async {
    // Edits of an earlier run, in a tab not shown since.
    await docs.settled(key.path, root: root);
    if (!context.mounted) return false;
    if (!dirty) {
      docs.close(key.path);
      deps.forget<EditorSession>(key);
      return true;
    }
    final name = fileBaseName(key.path);
    final choice = await (docs.link.online ? showDirtyDialog(context, name) : showDirtyOfflineDialog(context, name));
    if (!context.mounted) return false;
    switch (choice) {
      case DirtyChoice.cancel:
        return false;
      case DirtyChoice.discard:
        docs.close(key.path);
        deps.forget<EditorSession>(key);
        return true;
      case DirtyChoice.save:
        final ok = await save(context);
        if (!ok) return false;
        docs.close(key.path);
        deps.forget<EditorSession>(key);
        return true;
    }
  }
}

/// For the tablet workspace (integrator): before closing a file tab.
/// True when the tab may close.
Future<bool> confirmCloseEditorTab(BuildContext context, {required String computer, required String root, required String path}) =>
    EditorActions(context.deps, DocKey(computer, path), root: root).confirmClose(context);

void registerEditorActions(Deps deps) {
  deps.keyed<EditorFlashCubit, DocKey>(EditorFlashCubit.new, temporary: true);
}
