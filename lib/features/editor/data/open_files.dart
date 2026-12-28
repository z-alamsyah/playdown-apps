// The phone's open file tabs per folder (P8 `.ftabs`: "README.md | list.ts
// | api.ts"). Opening a file from P7c / search adds it and makes it active;
// long-press a tab → Close. Kept on this device (PrefsStore key
// `editor.openFiles`) so the tabs come back after a restart. The tablet
// keeps its file tabs in the workspace's mixed tab list instead.
//
// Owner: W4-C (editor).

import 'package:flutter/foundation.dart';

import '../../../app/di/di.dart';
import '../../prefs/prefs_store.dart';
import 'doc_store.dart';

/// A folder on a computer (the editor's tab set).
@immutable
class EditorFolder {
  const EditorFolder(this.computer, this.root);
  final String computer;
  final String root;

  String get id => '$computer\u001f$root';

  @override
  bool operator ==(Object other) => other is EditorFolder && other.computer == computer && other.root == root;

  @override
  int get hashCode => Object.hash(computer, root);
}

@immutable
class OpenFiles {
  const OpenFiles(this.paths, this.active);
  static const none = OpenFiles([], null);

  final List<String> paths;
  final String? active;

  int get activeIndex => active == null ? -1 : paths.indexOf(active!);
}

/// At most this many tabs per folder; the oldest without unsaved edits goes
/// (more stay open when all have some).
const maxOpenFiles = 12;

final openFilesKey = PrefKeys.json('editor.openFiles');

class OpenFilesCubit extends AppCubit<OpenFiles> {
  OpenFilesCubit(this.deps, this.folder) : super(_kept(deps.read<PrefsStore>().get(openFilesKey)[folder.id]));

  final Deps deps;

  static OpenFiles _kept(Object? j) {
    if (j is! Map) return OpenFiles.none;
    final paths = (j['paths'] is List ? (j['paths'] as List).whereType<String>().toList() : <String>[]);
    final active = j['active'] is String && paths.contains(j['active']) ? j['active'] as String : paths.firstOrNull;
    return OpenFiles(List.unmodifiable(paths), active);
  }

  final EditorFolder folder;

  PrefsStore get _prefs => deps.read<PrefsStore>();

  void _put(OpenFiles v) {
    emit(v);
    final all = Map<String, Object?>.of(_prefs.get(openFilesKey));
    if (v.paths.isEmpty) {
      all.remove(folder.id);
    } else {
      all[folder.id] = {'paths': v.paths, 'active': v.active};
    }
    _prefs.set(openFilesKey, all);
  }

  /// Opens [path] (after the active tab) and makes it active.
  void open(String path) {
    final s = state;
    if (s.paths.contains(path)) {
      if (s.active != path) _put(OpenFiles(s.paths, path));
      return;
    }
    final list = List.of(s.paths);
    final at = s.activeIndex < 0 ? list.length : s.activeIndex + 1;
    list.insert(at, path);
    while (list.length > maxOpenFiles) {
      final docs = deps.read<EditorDocs>(folder.computer);
      final at = list.indexWhere((p) => p != path && !docs.isDirty(p));
      if (at < 0) break;
      docs.closeIdle(list.removeAt(at));
    }
    _put(OpenFiles(List.unmodifiable(list), path));
  }

  void select(String path) {
    if (state.paths.contains(path) && state.active != path) _put(OpenFiles(state.paths, path));
  }

  /// Closes [path]; the tab to its left (else right) becomes active.
  void closeFile(String path) {
    final s = state;
    final i = s.paths.indexOf(path);
    if (i < 0) return;
    final list = List.of(s.paths)..removeAt(i);
    String? active = s.active;
    if (active == path) active = list.isEmpty ? null : list[(i - 1).clamp(0, list.length - 1)];
    _put(OpenFiles(List.unmodifiable(list), active));
  }

  /// A file was renamed / moved on the computer.
  void rename(String from, String to) {
    final s = state;
    if (!s.paths.contains(from)) return;
    _put(OpenFiles(List.unmodifiable([for (final p in s.paths) p == from ? to : p]), s.active == from ? to : s.active));
  }
}

void registerEditorDataOpenFiles(Deps deps) {
  deps.keyed<OpenFilesCubit, EditorFolder>(OpenFilesCubit.new);
}
