// The editor's commands, shared by the phone (P8 app bar / ⋮) and the tablet
// (T3b toolbar / ⋮): Save with the conflict dialog, Format / Minify JSON,
// Zoom, Copy path / relative path, closing a dirty file (Save / Discard /
// Cancel), and the short messages the editor shows ([editorFlashProvider]).
//
// Owner: W4-C (editor).

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../prefs/prefs_store.dart';
import '../data/doc_store.dart';
import '../data/editor_link.dart';
import '../data/editor_prefs.dart';
import '../data/editor_session.dart';
import '../data/editor_texts.dart';
import '../data/file_kind.dart';
import '../data/json_tools.dart';
import '../../downloads/data/downloads.dart' show downloadsProvider;
import 'dialogs.dart';

/// A short message under the editor (3.5 s), per open file.
final editorFlashProvider = NotifierProvider.autoDispose.family<EditorFlash, String?, DocKey>(EditorFlash.new);

class EditorFlash extends Notifier<String?> {
  EditorFlash(this.key);
  final DocKey key;
  static const shownFor = Duration(milliseconds: 3500);
  Timer? _timer;

  @override
  String? build() {
    ref.onDispose(() => _timer?.cancel());
    return null;
  }

  void show(String message) {
    _timer?.cancel();
    state = message;
    _timer = Timer(shownFor, () => state = null);
  }

  void clear() {
    _timer?.cancel();
    state = null;
  }
}

class EditorActions {
  EditorActions(this.ref, this.key, {required this.root});

  final WidgetRef ref;
  final DocKey key;

  /// The folder the file was opened from (relative paths, git HEAD).
  final String root;

  EditorDocs get docs => ref.read(editorDocsProvider(key.computer));
  EditorSession get session => ref.read(editorSessionProvider(key));
  EditorDocument? get doc => docs[key.path];
  bool get viewOnly => ref.read(editorReadOnlyProvider(key.computer));
  bool get dirty => docs.isDirty(key.path);
  bool get isJson => fileKindOf(key.path) == FileKind.json;

  /// A copy of the file as it is on the computer, for this device.
  void download() => ref.read(downloadsProvider.notifier).start(key.computer, key.path);

  void flash(String m) => ref.read(editorFlashProvider(key).notifier).show(m);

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
  Future<void> zoom(int step) => zoomEditor(ref.read(prefsStoreProvider), step);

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
      ref.invalidate(editorSessionProvider(key));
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
        ref.invalidate(editorSessionProvider(key));
        return true;
      case DirtyChoice.save:
        final ok = await save(context);
        if (!ok) return false;
        docs.close(key.path);
        ref.invalidate(editorSessionProvider(key));
        return true;
    }
  }
}

/// For the tablet workspace (integrator): before closing a file tab.
/// True when the tab may close.
Future<bool> confirmCloseEditorTab(BuildContext context, WidgetRef ref, {required String computer, required String root, required String path}) =>
    EditorActions(ref, DocKey(computer, path), root: root).confirmClose(context);
