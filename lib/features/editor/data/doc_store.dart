// Open documents of one computer: the text being edited, the text last
// saved, the version (stamp) it was read at, and its git HEAD text (for the
// gutter and Changes). Port of the desktop's document handling
// (`PD/src/lib/stores/groups.svelte.ts`):
//
//  - saves of one path run one after another, so two writes never race and
//    the version check stays right; typing during a save stays unsaved;
//  - a save refused because the file changed on the computer is a
//    conflict: Replace (save with force) / Use the server's (reload with
//    force) / Compare first (keep the edits, show both);
//  - a file that changed on the computer (`fs_change`) is read again only
//    when it has no unsaved edits and no save landed meanwhile;
//  - a change under `.git/` (a commit) reloads the HEAD text;
//  - after a reconnect (`hello`) clean files are read again.
//
// While a file is open its text is kept on this device ([EditorDocs.kept]),
// and so are edits that are not saved: they come back after a restart. Both
// go when the file is closed; saving drops the edits.
//
// Autosave (editor.autosave): 1 s after the last edit of a dirty file.
//
// Owner: W4-C (editor). W4-A's DocStore covers the same ground for the files
// feature; the integrator may back this store with it later (report).

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../app/di/di.dart';
import '../../../data/offline/offline_store.dart';
import '../../offline_copy/data/copy_store.dart';
import '../../prefs/prefs_store.dart';
import 'editor_files.dart';
import 'editor_link.dart';
import 'editor_prefs.dart';
import 'editor_texts.dart';
import 'file_kind.dart';

/// One open file on one computer.
@immutable
class DocKey {
  const DocKey(this.computer, this.path);
  final String computer;
  final String path;

  @override
  bool operator ==(Object other) => other is DocKey && other.computer == computer && other.path == path;

  @override
  int get hashCode => Object.hash(computer, path);

  @override
  String toString() => 'DocKey($computer, $path)';
}

enum DocState { loading, ready, failed }

/// What a save did.
sealed class SaveOutcome {
  const SaveOutcome();
}

/// Nothing to save (clean) or nothing open.
class SaveNothing extends SaveOutcome {
  const SaveNothing();
}

class SaveDone extends SaveOutcome {
  const SaveDone();
}

/// The file changed on the computer: ask Replace / Use the server's / Compare.
class SaveConflict extends SaveOutcome {
  const SaveConflict();
}

class SaveFailed extends SaveOutcome {
  const SaveFailed(this.text);
  final String text;
}

/// The person's answer to a conflict.
enum ConflictChoice { replace, theirs, compare }

/// One open document.
class EditorDocument {
  EditorDocument(this.path, this.root);

  /// Changes only when the file is renamed or moved from this device
  /// ([EditorDocs.renamed]).
  String path;

  /// The folder it was opened from (git HEAD needs it).
  String root;

  DocState state = DocState.loading;
  String? error;

  /// The text in the editor.
  String content = '';

  /// The text last read or saved.
  String saved = '';

  /// The version on the computer the [saved] text belongs to.
  String? stamp;

  /// The file at git HEAD; null = none (new, untracked, no git).
  String? head;
  bool headLoaded = false;

  /// Bumped when [content] is replaced from outside the editor (reload,
  /// JSON format, Use the server's): an edit field takes the new text.
  int revision = 0;

  /// Shown from this device's copy, the computer being offline: when the
  /// computer gave it. Null once it was read from the computer.
  DateTime? keptAt;

  /// A save is running.
  bool saving = false;

  /// An automatic save met a conflict; the screen asks the person.
  bool conflictPending = false;

  /// "Compare first": the text on the computer, shown next to the edits.
  String? theirs;

  /// The file was found gone on the computer while this document had
  /// unsaved edits (a clean one turns [DocState.failed] instead). A save
  /// then asks first: the computer's `fs_write_stamped` would quietly
  /// create the file again (W4-DEV-1).
  bool gone = false;

  bool get dirty => state == DocState.ready && content != saved;
  bool get ready => state == DocState.ready;
  String get name => fileBaseName(path);
}

/// [path] (with its document [d], if any) is shown as text: not a picture,
/// and not failed to open (refused as "not text", gone from the computer,
/// too large, offline …). Only text has an outline and can be edited
/// (W4-DEV-8, W4-DEV-13).
bool isTextualDoc(String path, EditorDocument? d) => !isImageFile(path) && d?.state != DocState.failed;

/// Where [p] is after [from] was renamed / moved to [to] ([p] is [from] or
/// inside it); null when [p] is not affected.
String? movedPath(String p, String from, String to) {
  if (!pathInside(p, from)) return null;
  final rel = relativePath(from, p);
  return rel.isEmpty ? to : absolutePath(to, rel);
}

class EditorDocs extends ChangeNotifier {
  EditorDocs(this.link, {this.autosaveDelay = EditorPrefs.autosaveDelay, this.kept, this.copied, this.computer = ''}) : files = EditorFiles(link) {
    _offFs = link.on('fs_change', _onFsChange);
    _offHello = link.on('hello', (_) => _onReconnect());
    _editedF = _readEdited();
  }

  /// A store with fixed documents and no computer (goldens, mock mode).
  factory EditorDocs.offline() => EditorDocs(const _NoLink());

  final EditorLink link;

  /// Where the text of opened files is kept for when [computer] is offline.
  final OfflineStore? kept;

  /// A file of a project's offline copy.
  final Future<KeptFile?> Function(String path)? copied;
  final String computer;

  void _keep(EditorDocument d) => unawaited(
    kept?.put(computer, OfflineKeys.text(d.path), {'text': d.saved, 'stamp': d.stamp}) ?? Future<void>.value(),
  );

  void _dropKept(String path) =>
      unawaited(kept?.remove(computer, OfflineKeys.text(path)) ?? Future<void>.value());

  /// Edits go to this device this long after the last key.
  static const keepEditsAfter = Duration(seconds: 1);

  /// Files with edits kept from an earlier run that are not in memory yet.
  final Set<String> _edited = {};
  late final Future<void> _editedF;
  final Map<String, Timer> _keepEdits = {};

  /// Files whose edits are in the store.
  final Set<String> _stored = {};

  Future<void> _readEdited() async {
    const prefix = 'edits:';
    final keys = await kept?.pinned(computer) ?? const <String>{};
    for (final k in keys) {
      if (k.startsWith(prefix)) _edited.add(k.substring(prefix.length));
    }
    _stored.addAll(_edited);
    if (_edited.isNotEmpty) _changed();
  }

  void _scheduleKeep(EditorDocument d) {
    if (kept == null) return;
    _keepEdits.remove(d.path)?.cancel();
    _keepEdits[d.path] = Timer(keepEditsAfter, () => _keepNow(d));
  }

  void _keepNow(EditorDocument d) {
    _keepEdits.remove(d.path)?.cancel();
    if (_docs[d.path] != d || !d.ready) return;
    if (d.dirty) {
      _stored.add(d.path);
      unawaited(kept?.put(computer, OfflineKeys.edits(d.path), {'text': d.content, 'stamp': d.stamp}, pinned: true));
    } else {
      _dropEdits(d.path);
    }
  }

  void _dropEdits(String path) {
    _keepEdits.remove(path)?.cancel();
    _edited.remove(path);
    if (_stored.remove(path)) unawaited(kept?.remove(computer, OfflineKeys.edits(path)));
  }

  /// Writes edits typed in the last moment (the app goes to the background).
  void keepEditsNow() {
    for (final p in List.of(_keepEdits.keys)) {
      final d = _docs[p];
      if (d != null) _keepNow(d);
    }
  }

  /// Puts edits of an earlier run back into [d], just read. True when it did.
  Future<bool> _restoreEdits(EditorDocument d) async {
    await _editedF;
    if (!_edited.contains(d.path)) return false;
    final j = (await kept!.get(computer, OfflineKeys.edits(d.path)))?.value;
    if (_docs[d.path] != d) return false;
    _edited.remove(d.path);
    if (j is! Map || j['text'] is! String) {
      _dropEdits(d.path);
      return false;
    }
    d.content = j['text'] as String;
    // Of the version they were made on: a file changed since then is a
    // conflict when saving.
    if (j['stamp'] is String) d.stamp = j['stamp'] as String;
    return true;
  }

  /// Reads [path] in when it has edits from an earlier run, so that closing
  /// or saving it is about them.
  Future<void> settled(String path, {required String root}) async {
    await _editedF;
    if (!_edited.contains(path)) return;
    final d = open(path, root: root);
    for (var i = 0; i < 300 && _docs[path] == d && d.state == DocState.loading; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  /// Lets go of the text of files no screen shows and that have no edits, the
  /// ones opened first going first, until at most [keep] characters are left.
  /// They are read again when shown. False when there was none.
  bool letGo({int keep = 0}) {
    final idle = [
      for (final d in _docs.values)
        if (d.ready && !d.dirty && !d.saving && !d.gone && (_users[d.path] ?? 0) == 0) d,
    ];
    int size(EditorDocument d) => d.saved.length + (d.head?.length ?? 0);
    var total = idle.fold(0, (n, d) => n + size(d));
    var any = false;
    for (final d in idle) {
      if (total <= keep) break;
      total -= size(d);
      _docs.remove(d.path);
      any = true;
    }
    return any;
  }

  /// Text of files not shown that stays in memory anyway.
  static const idleText = 8 * 1024 * 1024;

  final EditorFiles files;
  final Duration autosaveDelay;

  /// Save 1 s after the last edit (editor.autosave).
  bool autosave = false;

  final Map<String, EditorDocument> _docs = {};
  final Map<String, Future<SaveOutcome>> _saving = {};
  final Map<String, Timer> _autosave = {};
  final Map<String, int> _users = {};
  late final void Function() _offFs;
  late final void Function() _offHello;
  bool _disposed = false;

  /// Messages for the screen ("Couldn't save …", "Updated from the
  /// computer"): the file they are about (null = any) and the text.
  final _messages = StreamController<(String?, String)>.broadcast();
  Stream<(String?, String)> get messages => _messages.stream;

  EditorDocument? operator [](String path) => _docs[path];
  Iterable<EditorDocument> get all => _docs.values;
  bool isDirty(String path) => (_docs[path]?.dirty ?? false) || _edited.contains(path);
  bool get anyDirty => _docs.values.any((d) => d.dirty) || _edited.isNotEmpty;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  void _say(String m, [String? path]) {
    if (!_disposed) _messages.add((path, m));
  }

  // ---------------------------------------------------------------- open

  /// Opens [path] (read once; later calls share it). [root] is the folder
  /// it belongs to (for git HEAD).
  EditorDocument open(String path, {required String root}) {
    final have = _docs[path];
    if (have != null) {
      if (have.root != root && root.isNotEmpty) have.root = root;
      return have;
    }
    final d = EditorDocument(path, root);
    _docs[path] = d;
    // No notification now: open() is called from initState / build. A
    // missing document already reads as loading.
    unawaited(_load(d, quiet: true));
    return d;
  }

  /// Fills a document without the computer (mock mode / goldens / tests).
  EditorDocument seed(String path, String text, {String root = '', String? head, String? stamp}) {
    final d = EditorDocument(path, root)
      ..state = DocState.ready
      ..content = text
      ..saved = text
      ..stamp = stamp
      ..head = head
      ..headLoaded = true;
    _docs[path] = d;
    _changed();
    return d;
  }

  /// A screen showing [path] (several may: split panels, phone + outline).
  void retain(String path) => _users[path] = (_users[path] ?? 0) + 1;

  /// Done showing [path]; the document stays (closing is [close]).
  void release(String path) {
    final n = (_users[path] ?? 1) - 1;
    if (n <= 0) {
      _users.remove(path);
      letGo(keep: idleText);
    } else {
      _users[path] = n;
    }
  }

  Future<void> _load(EditorDocument d, {bool quiet = false}) async {
    d
      ..state = DocState.loading
      ..error = null;
    if (!quiet) _changed();
    try {
      final f = await files.open(d.path);
      if (_docs[d.path] != d) return;
      d
        ..content = f.text
        ..saved = f.text
        ..stamp = f.stamp;
      _keep(d);
      await _restoreEdits(d);
      if (_docs[d.path] != d) return;
      d
        ..state = DocState.ready
        ..keptAt = null
        ..gone = false
        ..revision += 1;
    } catch (e) {
      if (_docs[d.path] != d) return;
      if (!link.online && kept != null) {
        await _loadKept(d);
        return;
      }
      final gone = editorErrorText(e) == EditorTexts.gone;
      if (gone) _dropKept(d.path);
      if (gone && await _restoreEdits(d)) {
        // The file is gone, the edits are not: saving asks first.
        d
          ..saved = ''
          ..state = DocState.ready
          ..gone = true
          ..headLoaded = true
          ..revision += 1;
        _changed();
        return;
      }
      if (_docs[d.path] != d) return;
      d
        ..state = DocState.failed
        ..error = editorErrorText(e);
    }
    _changed();
    if (d.state == DocState.ready) unawaited(_loadHead(d));
  }

  /// The computer is offline: the text this device kept, if it has any.
  Future<void> _loadKept(EditorDocument d) async {
    final x = await kept!.get(computer, OfflineKeys.text(d.path));
    if (_docs[d.path] != d) return;
    if (link.online) return _load(d, quiet: true); // back meanwhile
    final j = x?.value;
    var text = j is Map && j['text'] is String ? j['text'] as String : null;
    var stamp = j is Map && j['stamp'] is String ? j['stamp'] as String : null;
    var at = x?.at;
    var why = EditorTexts.notKept;
    // The project's copy, when it is newer.
    final copy = await copied?.call(d.path);
    if (copy != null && (text == null || copy.at.isAfter(at!))) {
      if (copy.size > EditorFiles.maxOpenBytes) {
        why = EditorTexts.tooLarge(formatSize(copy.size));
      } else {
        try {
          final t = await copy.text();
          if (t == null) {
            why = EditorTexts.notText;
          } else {
            text = t;
            stamp = copy.stamp;
            at = copy.at;
          }
        } catch (_) {} // replaced by a newer one just now
      }
    }
    if (_docs[d.path] != d) return;
    if (text != null) {
      d
        ..content = text
        ..saved = text
        ..stamp = stamp;
    }
    final edits = await _restoreEdits(d);
    if (_docs[d.path] != d) return;
    if (text != null || edits) {
      d
        ..state = DocState.ready
        ..keptAt = at ?? DateTime.now()
        ..headLoaded = true
        ..revision += 1;
    } else {
      d
        ..state = DocState.failed
        ..error = why;
    }
    _changed();
  }

  Future<void> _loadHead(EditorDocument d) async {
    if (d.root.isEmpty) {
      d.headLoaded = true;
      _changed();
      return;
    }
    final h = await files.head(d.root, d.path);
    if (_docs[d.path] != d) return;
    d
      ..head = h
      ..headLoaded = true;
    _changed();
  }

  /// Try a failed open again.
  Future<void> retry(String path) async {
    final d = _docs[path];
    if (d == null || d.state != DocState.failed) return;
    await _load(d);
  }

  /// Closes [path]: its edits are dropped (ask first when dirty).
  void close(String path) {
    _forget(path);
    _changed();
  }

  /// Nothing of [path] stays on this device.
  void _forget(String path) {
    _autosave.remove(path)?.cancel();
    _docs.remove(path);
    _users.remove(path);
    _dropEdits(path);
    _dropKept(path);
  }

  /// Closes [path] unless it has edits or a screen shows it.
  void closeIdle(String path) {
    if (!isDirty(path) && (_users[path] ?? 0) == 0) close(path);
  }

  /// [from] (a file, or a folder: everything inside it) was renamed or
  /// moved to [to] from this device: its documents follow, edits and all
  /// (Tauri `groups.renamePath`).
  void renamed(String from, String to) {
    var any = false;
    for (final p in List.of(_docs.keys)) {
      final next = movedPath(p, from, to);
      if (next == null || next == p) continue;
      final d = _docs.remove(p)!;
      d.path = next;
      _docs[next] = d;
      final t = _autosave.remove(p);
      if (t != null) {
        t.cancel();
        _scheduleAutosave(d);
      }
      final users = _users.remove(p);
      if (users != null) _users[next] = users;
      final s = _saving.remove(p);
      if (s != null) _saving[next] = s;
      _dropKept(p);
      _dropEdits(p);
      if (d.ready) {
        _keep(d);
        if (d.dirty) _keepNow(d);
      }
      any = true;
    }
    if (any) _changed();
  }

  /// [path] (a file, or a folder: everything inside it) was deleted from
  /// this device: its documents close (Tauri `groups.closeUnder`).
  void closeUnder(String path) {
    final gone = [for (final p in {..._docs.keys, ..._edited}) if (pathInside(p, path)) p];
    if (gone.isEmpty) return;
    gone.forEach(_forget);
    _changed();
  }

  // ---------------------------------------------------------------- edit

  /// The editor's text changed (typing).
  void setContent(String path, String text) {
    final d = _docs[path];
    if (d == null || !d.ready || d.content == text) return;
    d.content = text;
    _scheduleKeep(d);
    _scheduleAutosave(d);
    _changed();
  }

  /// Replaces the text from outside the edit field (JSON format, replace
  /// all): the field takes it, and it counts as an edit.
  void replaceContent(String path, String text) {
    final d = _docs[path];
    if (d == null || !d.ready || d.content == text) return;
    d
      ..content = text
      ..revision += 1;
    _scheduleKeep(d);
    _scheduleAutosave(d);
    _changed();
  }

  void _scheduleAutosave(EditorDocument d) {
    _autosave.remove(d.path)?.cancel();
    if (!autosave || link.viewOnly) return;
    _autosave[d.path] = Timer(autosaveDelay, () {
      _autosave.remove(d.path);
      if (_docs[d.path] == d && d.dirty) unawaited(save(d.path, auto: true));
    });
  }

  // ---------------------------------------------------------------- save

  /// Saves [path]. Saves of one path run in order. [force] overwrites a
  /// newer file on the computer. An automatic save that meets a conflict
  /// marks the document ([EditorDocument.conflictPending]) for the screen.
  Future<SaveOutcome> save(String path, {bool force = false, bool auto = false}) {
    final prev = _saving[path] ?? Future<SaveOutcome>.value(const SaveNothing());
    final run = prev.then((_) => _saveNow(path, force: force, auto: auto), onError: (_) => _saveNow(path, force: force, auto: auto));
    _saving[path] = run;
    run.whenComplete(() {
      if (identical(_saving[path], run)) _saving.remove(path);
    });
    return run;
  }

  Future<SaveOutcome> _saveNow(String path, {required bool force, required bool auto}) async {
    final d = _docs[path];
    if (d == null || !d.ready || (!force && d.content == d.saved)) return const SaveNothing();
    if (link.viewOnly) {
      _say(EditorTexts.viewOnlyNoSave, path);
      return const SaveFailed(EditorTexts.viewOnlyNoSave);
    }
    final content = d.content; // typing during the save stays unsaved
    d.saving = true;
    _changed();
    try {
      // The computer's `fs_write_stamped` creates a missing file, so a
      // stale tab of a deleted file would bring it back (W4-DEV-1): check
      // first (with `stat`), and treat "gone" as a conflict; Replace
      // (force) writes it again on purpose.
      if (!force && !d.gone && files.hasStat) {
        try {
          await files.stat(path);
        } on EditorFileError catch (e) {
          if (e.text == EditorTexts.gone) d.gone = true;
        }
      }
      if (!force && d.gone) {
        if (auto) d.conflictPending = true;
        return const SaveConflict();
      }
      final r = await files.write(path, content, expect: force ? null : d.stamp);
      switch (r) {
        case WriteSaved(:final stamp):
          d
            ..saved = content
            ..stamp = stamp ?? d.stamp
            ..theirs = null
            ..gone = false
            ..conflictPending = false;
          _keep(d);
          _keepNow(d);
          return const SaveDone();
        case WriteConflict():
          if (auto) d.conflictPending = true;
          return const SaveConflict();
      }
    } catch (e) {
      final text = EditorTexts.couldNotSave(d.name, editorErrorText(e));
      _say(text, path);
      return SaveFailed(text);
    } finally {
      d.saving = false;
      _changed();
    }
  }

  /// Carries out the person's answer to a conflict.
  Future<SaveOutcome> resolveConflict(String path, ConflictChoice choice) async {
    final d = _docs[path];
    if (d == null) return const SaveNothing();
    d.conflictPending = false;
    switch (choice) {
      case ConflictChoice.replace:
        return save(path, force: true);
      case ConflictChoice.theirs:
        await reload(path, force: true);
        return const SaveDone();
      case ConflictChoice.compare:
        try {
          d.theirs = (await files.read(path)).text;
        } catch (e) {
          _say(editorErrorText(e), path);
        }
        _changed();
        return const SaveConflict();
    }
  }

  /// Leaves "Compare first" (the edits stay unsaved).
  void endCompare(String path) {
    final d = _docs[path];
    if (d == null || d.theirs == null) return;
    d.theirs = null;
    _changed();
  }

  // -------------------------------------------------------------- reload

  /// Reads [path] again. Skipped while it has unsaved edits or when a save
  /// lands meanwhile, unless [force] (the person chose the computer's text).
  Future<void> reload(String path, {bool force = false}) async {
    final d = _docs[path];
    if (d == null || (!force && d.dirty)) return;
    if (d.state != DocState.ready) {
      if (d.state == DocState.failed) await _load(d);
      return;
    }
    final before = d.saved;
    StampedText f;
    try {
      f = await files.read(path);
    } catch (e) {
      // Gone from the computer: a clean document shows why instead of a
      // blank or stale buffer that a save would write back (W4-DEV-1);
      // one with edits keeps them, and its next save asks first.
      if (_docs[path] != d || editorErrorText(e) != EditorTexts.gone) return;
      _dropKept(path);
      if (force || !d.dirty) {
        d
          ..state = DocState.failed
          ..error = EditorTexts.gone
          ..theirs = null;
        _autosave.remove(path)?.cancel();
      } else {
        d.gone = true;
      }
      _changed();
      return;
    }
    final now = _docs[path];
    if (now != d) return;
    d
      ..gone = false
      ..keptAt = null;
    if (!force && (d.saved != before || d.content != d.saved)) return;
    d.stamp = f.stamp ?? d.stamp;
    d.theirs = null;
    if (d.content == f.text && d.saved == f.text) {
      _keep(d);
      _changed();
      return;
    }
    d
      ..content = f.text
      ..saved = f.text
      ..revision += 1;
    _keep(d);
    _dropEdits(path);
    _autosave.remove(path)?.cancel();
    _changed();
    if (!force) _say(EditorTexts.reloaded, path);
  }

  void _onFsChange(Map<String, dynamic> ev) {
    final raw = ev['paths'];
    if (raw is! List) return;
    final paths = raw.whereType<String>().toList();
    var git = false;
    for (final p in paths) {
      if (p.contains('/.git/') || p.endsWith('/.git') || p.contains('\\.git\\')) {
        git = true;
        continue;
      }
      final d = _docs[p];
      if (d == null || !d.ready || d.saving) continue;
      if (d.dirty) {
        unawaited(_checkGone(d));
      } else {
        unawaited(reload(p));
      }
    }
    if (git) {
      for (final d in _docs.values) {
        if (d.ready) unawaited(_loadHead(d));
      }
    }
  }

  /// A file with unsaved edits changed on the computer: keep the buffer,
  /// but note whether the file is still there, so the next save asks first
  /// instead of creating it again. Older desktops have no `stat`, and the
  /// save cannot check there (W4-DEV-10): read it, and only look at a
  /// "gone" error.
  Future<void> _checkGone(EditorDocument d) async {
    final stamp = d.stamp;
    final saved = d.saved;
    bool gone;
    try {
      final st = files.hasStat ? await files.stat(d.path) : null;
      if (st == null) await files.read(d.path);
      gone = false;
    } on EditorFileError catch (e) {
      if (e.text != EditorTexts.gone) return; // offline etc.: unknown
      gone = true;
    } catch (_) {
      return;
    }
    // A save (or a reload) landed meanwhile: its answer is newer.
    if (_docs[d.path] != d || !d.ready || d.saving || d.stamp != stamp || d.saved != saved) return;
    if (d.gone == gone) return;
    d.gone = gone;
    _changed();
  }

  void _onReconnect() {
    for (final d in List.of(_docs.values)) {
      if (d.state == DocState.failed) {
        unawaited(_load(d));
      } else if (d.ready && !d.dirty) {
        unawaited(reload(d.path));
        unawaited(_loadHead(d));
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _offFs();
    _offHello();
    for (final t in _autosave.values) {
      t.cancel();
    }
    _autosave.clear();
    keepEditsNow();
    for (final t in _keepEdits.values) {
      t.cancel();
    }
    unawaited(_messages.close());
    super.dispose();
  }
}

class _NoLink implements EditorLink {
  const _NoLink();

  @override
  bool get online => false;

  @override
  bool get viewOnly => false;

  @override
  Future<Object?> rpc(String cmd, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 30)}) =>
      Future.error(const EditorFileError(EditorTexts.offline));

  @override
  void Function() on(String ev, void Function(Map<String, dynamic> ev) fn) => () {};
}

/// The documents of every computer whose files were opened in this run.
class OpenEditors extends Held<Set<EditorDocs>> {
  const OpenEditors(super.it);
}

/// Whether the open file has unsaved edits (the ● on its tab).
class EditorDirtyCubit extends AppCubit<bool> {
  EditorDirtyCubit(Deps deps, this.key) : super(deps.read<EditorDocs>(key.computer).isDirty(key.path)) {
    final docs = deps.read<EditorDocs>(key.computer);
    void on() => emit(docs.isDirty(key.path));
    docs.addListener(on);
    onClose(() => docs.removeListener(on));
  }

  final DocKey key;
}

void registerEditorDataDocStore(Deps deps) {
  deps.lazy<OpenEditors>((deps) => OpenEditors({}));
  // The open documents of one computer. Kept for the app's life (an open
  // tab's unsaved edits survive leaving the screen). Autosave follows the
  // `editor.autosave` pref.
  deps.keyed<EditorDocs, String>((deps, computer) {
    final docs = EditorDocs(
      deps.read<EditorLink>(computer),
      kept: deps.read<OpenFilesStore>().it,
      copied: (path) async => deps.read<AppCopyStore>().it?.fileAt(computer, path),
      computer: computer,
    );
    final editors = deps.read<OpenEditors>().it..add(docs);
    final prefs = deps.read<PrefsStore>();
    final sub = prefs.watch(EditorPrefs.autosave).listen((v) => docs.autosave = v);
    docs.autosave = prefs.get(EditorPrefs.autosave);
    deps.onClose(() {
      unawaited(sub.cancel());
      editors.remove(docs);
      docs.dispose();
    });
    return docs;
  });
  deps.keyed<EditorDirtyCubit, DocKey>(EditorDirtyCubit.new, temporary: true);
}
