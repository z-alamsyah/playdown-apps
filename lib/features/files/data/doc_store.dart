// Open files of one computer: their text as edited, the text as last saved
// or read, and the version (stamp) the computer gave (FILE-3 data). A port of
// the desktop's document model (`PD/src/lib/stores/groups.svelte.ts`
// `saveDoc` / `saveNow` / `reloadFromDisk` / `ensureDoc` / `dropUnder`, and
// the version keeping of `lib/tauri/fs.ts`):
//
// - Saves of one path run one after the other: a second save waits for the
//   first, so two writes never race and the version check stays right.
// - A save sends the version it read; a file changed on the computer since
//   is not overwritten: the save answers [SaveConflict] and the screen asks
//   (Replace = save with force, Use the server's = reload with force,
//   Compare first = [readServer] and keep the edits unsaved).
// - Typing during a save stays unsaved (the text sent is what is saved).
// - A file changed on the computer (`fs_change`) is read again when it has
//   no unsaved edits here, and not when a save landed meanwhile; after a
//   reconnect every clean file is read again.
//
// Owner: W4-A (files data).

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'errors.dart';
import 'files_repo.dart';
import 'models.dart';
import 'paths.dart';

/// One open file.
@immutable
class Doc {
  const Doc({
    required this.path,
    this.content = '',
    this.saved = '',
    this.stamp,
    this.loaded = false,
    this.saving = false,
    this.missing = false,
    this.error,
  });

  final String path;

  /// The text as edited here.
  final String content;

  /// The text as last saved or read.
  final String saved;

  /// The computer's version of [saved] (null: unknown, saves overwrite).
  final String? stamp;

  /// The first read finished (else [content] is empty and [error] may say why).
  final bool loaded;

  /// A save is running.
  final bool saving;

  /// The file is gone from the computer (a reload found nothing).
  final bool missing;

  /// Why the first read failed.
  final FilesError? error;

  bool get dirty => content != saved;
  String get name => baseName(path);

  Doc copyWith({
    String? path,
    String? content,
    String? saved,
    Object? stamp = _keep,
    bool? loaded,
    bool? saving,
    bool? missing,
    Object? error = _keep,
  }) => Doc(
    path: path ?? this.path,
    content: content ?? this.content,
    saved: saved ?? this.saved,
    stamp: identical(stamp, _keep) ? this.stamp : stamp as String?,
    loaded: loaded ?? this.loaded,
    saving: saving ?? this.saving,
    missing: missing ?? this.missing,
    error: identical(error, _keep) ? this.error : error as FilesError?,
  );
}

const _keep = Object();

/// What a save did.
@immutable
sealed class SaveOutcome {
  const SaveOutcome();
}

/// Nothing to save (no edits, or the file is not open).
final class SaveNothing extends SaveOutcome {
  const SaveNothing();
}

/// Saved; [stamp] is the new version.
final class SaveDone extends SaveOutcome {
  const SaveDone(this.stamp);

  final String? stamp;
}

/// Not saved: the file changed on the computer since it was read. Ask with
/// [FilesTexts.conflict] and the three choices.
final class SaveConflict extends SaveOutcome {
  const SaveConflict(this.theirs);

  final String theirs;
}

/// Not saved; [text] is "Couldn't save list.ts: …".
final class SaveFailed extends SaveOutcome {
  const SaveFailed(this.error, this.text);

  final FilesError error;
  final String text;
}

/// What a reload did.
enum ReloadOutcome {
  /// The text changed and was taken.
  reloaded,

  /// Same text as before (the version was taken).
  same,

  /// Kept the edits here (unsaved changes, or a save landed meanwhile).
  skipped,

  /// The file is gone or could not be read.
  failed,
}

/// The open files of one computer.
class DocStore {
  DocStore(this.repo, {bool followChanges = true}) {
    if (followChanges) {
      _subs.add(repo.changes.listen(_onFsChange));
      _subs.add(repo.reconnects.listen((_) => _reloadClean()));
    }
  }

  final FilesRepo repo;
  final Map<String, Doc> _docs = {};
  final Map<String, Future<Doc>> _loading = {};
  final Map<String, Future<SaveOutcome>> _saving = {};
  final _changes = StreamController<String>.broadcast(sync: true);
  final List<StreamSubscription<Object?>> _subs = [];
  bool _disposed = false;

  /// The path of every doc that changed (content, saved, stamp, flags).
  Stream<String> get changes => _changes.stream;

  Doc? doc(String path) => _docs[trimSep(path)];
  Iterable<Doc> get docs => _docs.values;
  bool get anyDirty => _docs.values.any((d) => d.dirty);
  List<Doc> get dirtyDocs => [for (final d in _docs.values) if (d.dirty) d];

  /// The doc now and after every change.
  Stream<Doc?> watch(String path) {
    final p = trimSep(path);
    late StreamController<Doc?> c;
    StreamSubscription<String>? sub;
    c = StreamController<Doc?>(
      sync: true,
      onListen: () {
        c.add(_docs[p]);
        sub = _changes.stream.where((x) => x == p).listen((_) => c.add(_docs[p]), onDone: c.close);
      },
      onCancel: () => sub?.cancel(),
    );
    return c.stream;
  }

  void _put(Doc d) {
    if (_disposed) return;
    _docs[d.path] = d;
    _changes.add(d.path);
  }

  /// Opens [path]: reads it once (later calls get the same doc). A failed
  /// first read leaves a doc with [Doc.error] and throws it.
  Future<Doc> open(String path) {
    final p = trimSep(path);
    final have = _docs[p];
    if (have != null && have.loaded) return Future.value(have);
    final busy = _loading[p];
    if (busy != null) return busy;
    final run = () async {
      try {
        final f = await repo.read(p);
        final now = _docs[p];
        if (now != null && now.loaded) return now;
        final d = Doc(path: p, content: f.text, saved: f.text, stamp: f.stamp, loaded: true);
        _put(d);
        return d;
      } catch (e) {
        final fe = filesError(e);
        _put(Doc(path: p, error: fe));
        throw fe;
      } finally {
        _loading.remove(p);
      }
    }();
    _loading[p] = run;
    return run;
  }

  /// A new file created here (empty, already on the computer): no read.
  void adoptNew(String path, {String text = '', String? stamp}) {
    _put(Doc(path: trimSep(path), content: text, saved: text, stamp: stamp, loaded: true));
  }

  /// The user typed: [content] is the whole text now.
  void edit(String path, String content) {
    final d = _docs[trimSep(path)];
    if (d == null || !d.loaded || d.content == content) return;
    _put(d.copyWith(content: content));
  }

  /// Drops the edits (back to the last saved text).
  void revert(String path) {
    final d = _docs[trimSep(path)];
    if (d == null || !d.dirty) return;
    _put(d.copyWith(content: d.saved));
  }

  /// Saves [path] after any save of it still running. [force] overwrites a
  /// newer file on the computer (the conflict dialog's Replace).
  Future<SaveOutcome> save(String path, {bool force = false}) {
    final p = trimSep(path);
    final prev = _saving[p];
    final run = (prev ?? Future<SaveOutcome>.value(const SaveNothing()))
        .then((_) => _saveNow(p, force), onError: (_) => _saveNow(p, force));
    _saving[p] = run;
    unawaited(
      run.whenComplete(() {
        if (identical(_saving[p], run)) _saving.remove(p);
      }).then<void>((_) {}, onError: (_) {}),
    );
    return run;
  }

  Future<SaveOutcome> _saveNow(String p, bool force) async {
    final d = _docs[p];
    if (d == null || !d.loaded || d.content == d.saved) return const SaveNothing();
    final content = d.content; // typing during the save stays unsaved
    _put(d.copyWith(saving: true));
    try {
      final r = await repo.write(p, content, expect: d.stamp, force: force);
      final now = _docs[p];
      switch (r) {
        case WriteSaved(:final stamp):
          if (now != null) _put(now.copyWith(saved: content, stamp: stamp ?? now.stamp, saving: false, missing: false));
          return SaveDone(stamp);
        case WriteConflict(:final theirs):
          if (now != null) _put(now.copyWith(saving: false));
          return SaveConflict(theirs);
      }
    } catch (e) {
      final now = _docs[p];
      if (now != null) _put(now.copyWith(saving: false));
      final fe = filesError(e);
      return SaveFailed(fe, couldNot('save', baseName(p), fe));
    }
  }

  /// Saves every doc with edits; the outcome per path.
  Future<Map<String, SaveOutcome>> saveAll() async {
    final out = <String, SaveOutcome>{};
    for (final d in dirtyDocs) {
      out[d.path] = await save(d.path);
    }
    return out;
  }

  /// Reads [path] again. Skipped when it has edits here or a save landed
  /// meanwhile, unless [force] (the user chose the computer's version).
  Future<ReloadOutcome> reload(String path, {bool force = false}) async {
    final p = trimSep(path);
    final d = _docs[p];
    if (d == null || !d.loaded) return ReloadOutcome.skipped;
    if (!force && d.dirty) return ReloadOutcome.skipped;
    final before = d.saved;
    final StampedText f;
    try {
      f = await repo.read(p);
    } catch (e) {
      final fe = filesError(e);
      final now = _docs[p];
      if (now != null && fe.kind == FilesErrorKind.notFound && !now.missing) _put(now.copyWith(missing: true));
      return ReloadOutcome.failed;
    }
    final now = _docs[p];
    if (now == null) return ReloadOutcome.skipped;
    if (!force && (now.saved != before || now.dirty)) return ReloadOutcome.skipped;
    if (now.content == f.text && now.saved == f.text) {
      if (now.stamp != f.stamp || now.missing) _put(now.copyWith(stamp: f.stamp, missing: false));
      return ReloadOutcome.same;
    }
    _put(now.copyWith(content: f.text, saved: f.text, stamp: f.stamp, missing: false));
    return ReloadOutcome.reloaded;
  }

  /// The file as it is on the computer now, its version not taken (the
  /// left side of "Compare first": the edits stay unsaved and the next save
  /// still checks against the version read before).
  Future<String> readServer(String path) async => (await repo.read(trimSep(path))).text;

  /// Forgets [path] (its tab closed), edits too.
  void close(String path) {
    final p = trimSep(path);
    if (_docs.remove(p) != null && !_disposed) _changes.add(p);
  }

  /// [from] was renamed or moved to [to]: its docs (and those under it) move along.
  void renamed(String from, String to) {
    final f = trimSep(from), t = trimSep(to);
    for (final key in List.of(_docs.keys)) {
      if (!isInside(key, f)) continue;
      final nk = key == f ? t : '$t${key.substring(f.length)}';
      final d = _docs.remove(key)!;
      if (!_disposed) _changes.add(key);
      _put(d.copyWith(path: nk));
    }
  }

  /// Drops every doc at or under [prefix], edits too (deleted on the
  /// computer, or the computer was forgotten).
  void dropUnder(String prefix) {
    for (final key in List.of(_docs.keys)) {
      if (isInside(key, prefix)) close(key);
    }
  }

  void _onFsChange(FsChange c) {
    for (final d in List.of(_docs.values)) {
      if (d.loaded && !d.dirty && c.hits(d.path)) unawaited(reload(d.path));
    }
  }

  void _reloadClean() {
    for (final d in List.of(_docs.values)) {
      if (d.loaded && !d.dirty) unawaited(reload(d.path));
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    unawaited(_changes.close());
  }
}
