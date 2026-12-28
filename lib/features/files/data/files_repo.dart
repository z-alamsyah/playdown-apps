// The files of one computer, over its link's `rpc` op (FILE-1…3 data).
//
// Every call goes to the desktop through the companion; both check the
// allowlist and refuse writes from a view-only device (`PD/src-tauri/src/
// rpc.rs`, `PR/src/web.rs`). Errors come back as [FilesError] with the text a
// screen shows (errors.dart).
//
// New ops (S-D6 `list_dir` / `git_status` / `stat`, S-D7 several watches) may
// be missing on an older computer: the repo remembers an op answered "not
// available remotely" and falls back (FEATURE_MAP section 3, compatibility
// rule) until the link reconnects or Playdown restarts (it may have been
// updated meanwhile):
//
//   list      list_dir {path}       else list_dir_tree {path} (top level)
//   gitStatus git_status {root}     else null (no marks; the branch from the
//                                   computer's `workspaces` row, S-D2)
//   stat      stat {path}           else null (OpenCheck.unknown)
//   read      fs_read_stamped       else read_file (no version)
//   write     fs_write_stamped      else write_file (no version)
//
// Watching (FILE-1, `bridge.rs:969-998`): `fs_watch {path}` makes the
// desktop send `{ev:"fs_change", paths}` bursts for that folder. A desktop
// before S-D7 keeps ONE watched folder per device (a new watch replaces it,
// any `fs_unwatch` drops it); with S-D7 watches are keyed by path. The repo
// keeps every folder a screen asked for, most recent last, and works with
// both: a new watch is sent at once (on an old desktop the newest screen
// wins); when one is released it sends `fs_unwatch {path}` and then re-sends
// the newest remaining folder (an old desktop dropped everything). All of
// them are sent again after a reconnect and when Playdown starts again
// (S-C4 `playdown up`): the desktop forgets watchers with the connection.
//
// Owner: W4-A (files data).

import 'dart:async';
import 'dart:convert';
import 'dart:io' show File;

import '../../../data/link/link.dart' show LinkState;
import '../../../data/sync/clock.dart';
import '../../../data/sync/models.dart' show Json;
import 'errors.dart';
import 'files_link.dart';
import 'models.dart';
import 'paths.dart';

/// Moving several entries into a folder.
class MoveResult {
  const MoveResult({this.moved = const {}, this.failed = const {}});

  /// Old path → new path.
  final Map<String, String> moved;

  /// Path → why (error text).
  final Map<String, String> failed;

  /// "Couldn't move a.ts: …; b.ts: …" or null when nothing failed.
  String? get failureText => failed.isEmpty
      ? null
      : "Couldn't move ${failed.entries.map((e) => '${baseName(e.key)}: ${_noDot(e.value)}').join('; ')}";
}

/// Moving several entries to the Trash.
class TrashResult {
  const TrashResult({this.removed = const [], this.failed = const {}});

  final List<String> removed;
  final Map<String, String> failed;

  String? get failureText => failed.isEmpty
      ? null
      : "Couldn't delete ${failed.entries.map((e) => '${baseName(e.key)}: ${_noDot(e.value)}').join('; ')}";
}

String _noDot(String s) => s.endsWith('.') ? s.substring(0, s.length - 1) : s;

/// One folder a screen watches. [cancel] when the screen goes.
class FsWatch {
  FsWatch._(this._repo, this._w);

  final FilesRepo _repo;
  final _Watch _w;
  bool _cancelled = false;

  String get path => _w.path;

  /// Null once the computer watches the folder, else why it does not
  /// (outside the open folders, too many folders, …). Waits while offline.
  Future<FilesError?> get ready => _w.ready.future;

  /// The last refusal (null while watched or not yet asked).
  FilesError? get error => _w.error;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _repo._release(_w);
  }
}

class _Watch {
  _Watch(this.path);

  final String path;
  int count = 0;
  FilesError? error;
  Completer<FilesError?> ready = Completer<FilesError?>();
}

/// The files of one computer.
class FilesRepo {
  FilesRepo({
    required FilesLink Function() linkOf,
    this.computer = '',
    this.clock = const SyncClock(),
    this.rpcTimeout = const Duration(seconds: 30),
    this.slowTimeout = const Duration(seconds: 60),
    this.uploadTimeout = const Duration(seconds: 120),
  }) : _linkOf = linkOf {
    _bind(_linkOf());
  }

  /// A repo over one fixed link (tests).
  factory FilesRepo.over(FilesLink link, {String computer = '', SyncClock clock = const SyncClock()}) =>
      FilesRepo(linkOf: () => link, computer: computer, clock: clock);

  final String computer;
  final SyncClock clock;
  final Duration rpcTimeout;

  /// Searches, pictures, git.
  final Duration slowTimeout;
  final Duration uploadTimeout;

  final FilesLink Function() _linkOf;
  FilesLink? _bound;
  final List<void Function()> _offs = [];
  StreamSubscription<Object?>? _statusSub;
  final Map<String, bool> _caps = {};
  final List<_Watch> _watches = [];
  final _changes = StreamController<FsChange>.broadcast();
  final _reconnects = StreamController<void>.broadcast();
  bool _disposed = false;

  // ------------------------------------------------------------- the link

  /// The computer's link now (a forgotten and re-paired computer gets a new
  /// one: the repo moves its event handlers and watches over).
  FilesLink get link {
    final l = _linkOf();
    if (!identical(l, _bound) && l != _bound) _bind(l);
    return l;
  }

  bool get online => link.status.online;
  bool get viewOnly => link.status.viewOnly;

  void _bind(FilesLink l) {
    for (final off in _offs) {
      off();
    }
    _offs.clear();
    unawaited(_statusSub?.cancel());
    _bound = l;
    _offs.add(l.on('fs_change', _onChange));
    _offs.add(l.on('open', (_) => _onFresh()));
    _offs.add(
      l.on('playdown', (ev) {
        if (ev['up'] == true) _onFresh();
      }),
    );
    var wasUp = l.status.state == LinkState.up;
    _statusSub = l.statusChanges.listen((s) {
      // A link that went down and up without an `open` event reaching us
      // (a fake, or a handler added late) still re-sends the watches.
      final up = s.state == LinkState.up;
      if (up && !wasUp) _onFresh();
      wasUp = up;
    });
    if (_watches.isNotEmpty && l.status.online) _resendAll();
  }

  DateTime? _lastFresh;

  void _onFresh() {
    if (_disposed) return;
    // `open` and the status change both report one reconnect.
    final now = clock.now();
    if (_lastFresh != null && now.difference(_lastFresh!) < const Duration(milliseconds: 200)) return;
    _lastFresh = now;
    _caps.clear();
    _resendAll();
    _reconnects.add(null);
  }

  void _onChange(Json ev) {
    if (_disposed) return;
    final raw = ev['paths'];
    final paths = raw is List ? [for (final p in raw) if (p is String) p] : const <String>[];
    final root = ev['root'] is String ? ev['root'] as String : (ev['path'] is String ? ev['path'] as String : null);
    if (paths.isEmpty && root == null) return;
    _changes.add(FsChange(List.unmodifiable(paths), root: root));
  }

  /// Every `fs_change` burst of this computer.
  Stream<FsChange> get changes => _changes.stream;

  /// The bursts that touch [dir] or anything inside it.
  Stream<FsChange> changesUnder(String dir) => _changes.stream.where((c) => c.touches(dir));

  /// The link came back (or Playdown started again): lists may be stale.
  Stream<void> get reconnects => _reconnects.stream;

  /// Whether the computer has [cmd]: true / false once it answered, null
  /// until then.
  bool? supports(String cmd) => _caps[cmd];

  Future<Object?> _call(String cmd, Json args, {Duration? timeout, bool write = false}) async {
    if (_disposed) throw const FilesError(FilesErrorKind.offline, FilesErrorTexts.offline, raw: 'disposed');
    final l = link;
    if (write && l.status.viewOnly) {
      throw const FilesError(FilesErrorKind.viewOnly, FilesErrorTexts.viewOnly, raw: 'this device is view-only');
    }
    try {
      final r = await l.rpc(cmd, args, timeout: timeout ?? rpcTimeout);
      _caps[cmd] = true;
      return r;
    } catch (e) {
      final fe = filesError(e);
      if (fe.unsupported) _caps[cmd] = false;
      throw fe;
    }
  }

  // ------------------------------------------------------------- listing

  /// One folder level: `list_dir` (S-D6a: sizes, times, item counts) or the
  /// top level of `list_dir_tree`.
  Future<DirListing> list(String path) async {
    if (_caps['list_dir'] != false) {
      try {
        final r = await _call('list_dir', {'path': path});
        final rows = r is List ? r : (r is Map && r['entries'] is List ? r['entries'] as List : const []);
        final entries = [for (final x in rows) ?FsEntry.fromListDir(x)]..sort(compareEntries);
        return DirListing(path: path, entries: List.unmodifiable(entries), detailed: true);
      } on FilesError catch (e) {
        if (!e.unsupported) rethrow;
      }
    }
    final t = await tree(path);
    return DirListing(path: path, entries: List.unmodifiable(t.topEntries), truncated: t.truncated);
  }

  /// The whole folder (`list_dir_tree`: at most 60 000 entries, build and
  /// dependency folders skipped, deep levels cut on a huge folder).
  Future<FileTree> tree(String root) async {
    final r = await _call('list_dir_tree', {'path': root});
    return FileTree.fromJson(root, r);
  }

  Future<bool> isDir(String path) async => (await _call('is_dir', {'path': path})) == true;

  Future<bool> isGitRepo(String path) async {
    try {
      return (await _call('is_git_repo', {'path': path}, timeout: slowTimeout)) == true;
    } on FilesError catch (e) {
      if (e.unsupported) return false;
      rethrow;
    }
  }

  /// M / U marks and the branch (S-D6). Null when the computer has no
  /// `git_status`; [GitStatus.notRepo] when the folder is not a repository.
  Future<GitStatus?> gitStatus(String root) async {
    if (_caps['git_status'] == false) return null;
    try {
      return GitStatus.fromJson(root, await _call('git_status', {'root': root}, timeout: slowTimeout));
    } on FilesError catch (e) {
      if (e.unsupported) return null;
      if (e.kind == FilesErrorKind.other || e.kind == FilesErrorKind.notFound) return GitStatus.notRepo;
      rethrow;
    }
  }

  /// The branch of an open project from the computer's `workspaces` (S-D2),
  /// for a header when `git_status` is missing.
  String? branchOf(String root) {
    final r = trimSep(root);
    for (final w in link.status.workspaces) {
      if (trimSep(w.root) == r) return w.branch;
    }
    return null;
  }

  /// Size, time, folder, text (S-D6). Null when the computer has no `stat`.
  Future<FileStat?> stat(String path) async {
    if (_caps['stat'] == false) return null;
    try {
      return FileStat.fromJson(await _call('stat', {'path': path}));
    } on FilesError catch (e) {
      if (e.unsupported) return null;
      rethrow;
    }
  }

  /// Whether the editor may open [path] (huge and binary files are refused
  /// before reading; the desktop has no size guard on reads).
  Future<OpenCheck> checkOpen(String path) async {
    final st = await stat(path);
    if (isImagePath(path)) {
      if (st != null && st.size > maxImageBytes) return OpenCheck.tooBig;
      return OpenCheck.image;
    }
    if (st == null) return OpenCheck.unknown;
    if (st.isDir) return OpenCheck.folder;
    if (st.size > maxOpenTextBytes) return OpenCheck.tooBig;
    if (st.text == false) return OpenCheck.binary;
    return OpenCheck.text;
  }

  // ------------------------------------------------------------- reading

  /// A text file and its version (`fs_read_stamped`; `read_file` without a
  /// version on an old desktop).
  Future<StampedText> read(String path) async {
    if (_caps['fs_read_stamped'] != false) {
      try {
        final r = await _call('fs_read_stamped', {'path': path});
        if (r is Map && r['text'] is String) return StampedText(r['text'] as String, r['stamp'] is String ? r['stamp'] as String : null);
        if (r is String) return StampedText(r, null);
        throw FilesError(FilesErrorKind.other, 'The computer sent no text.', raw: '$r');
      } on FilesError catch (e) {
        if (!e.unsupported) rethrow;
      }
    }
    final r = await _call('read_file', {'path': path});
    return StampedText(r is String ? r : '${r ?? ''}', null);
  }

  /// A picture (`read_image_data_url`, at most 25 MB).
  Future<ImageData> readImage(String path) async {
    final r = await _call('read_image_data_url', {'path': path}, timeout: slowTimeout);
    final img = r is String ? ImageData.fromDataUrl(r, base64Decode) : null;
    if (img == null) throw FilesError(FilesErrorKind.other, 'Not a picture.', raw: '$r');
    return img;
  }

  /// Case-insensitive search of every text file under [root] (≤ 500 hits,
  /// files ≤ 1.5 MB, the tree's skip list). Empty query → no hits.
  Future<List<SearchHit>> search(String root, String query) async {
    if (query.trim().isEmpty) return const [];
    final r = await _call('search_in_files', {'root': root, 'query': query}, timeout: slowTimeout);
    final rows = r is List ? r : (r is Map && r['matches'] is List ? r['matches'] as List : const []);
    return List.unmodifiable([for (final x in rows) ?SearchHit.fromJson(x)]);
  }

  /// [path] as committed at HEAD (Changes, gutter). Null when it is not in
  /// HEAD (a new file) or [root] is not a repository.
  Future<String?> head(String root, String path) async {
    try {
      final r = await _call('git_head_content', {'root': root, 'path': path}, timeout: slowTimeout);
      return r is String ? r : null;
    } on FilesError catch (e) {
      if (e.kind == FilesErrorKind.other || e.kind == FilesErrorKind.notFound) return null;
      rethrow;
    }
  }

  // ------------------------------------------------------------- writing

  /// Saves [contents] if the file is still at [expect] (or [force], or no
  /// version is known). A newer file on the computer is not an error: it
  /// answers [WriteConflict].
  Future<WriteResult> write(String path, String contents, {String? expect, bool force = false}) async {
    if (contents.length > maxUploadBytes ~/ 3 && utf8.encode(contents).length > maxUploadBytes) {
      throw FilesError(FilesErrorKind.tooLarge, '${baseName(path)} is over 10 MB: not saved.', raw: 'save size');
    }
    if (_caps['fs_write_stamped'] != false) {
      try {
        final r = await _call('fs_write_stamped', {'path': path, 'contents': contents, 'expect': force ? null : expect}, write: true);
        if (r is Map && r['conflict'] != null) return WriteConflict('${r['conflict']}');
        return WriteSaved(r is Map && r['stamp'] is String ? r['stamp'] as String : null);
      } on FilesError catch (e) {
        if (!e.unsupported) rethrow;
      }
    }
    await _call('write_file', {'path': path, 'contents': contents}, write: true);
    return const WriteSaved(null);
  }

  /// A new empty file (the desktop creates missing parents; refuses a taken name).
  Future<void> createFile(String path) => _call('create_file', {'path': path}, write: true);

  /// A new folder (refuses a taken name).
  Future<void> createDir(String path) => _call('create_dir', {'path': path}, write: true);

  /// A new file or folder typed in [dir]. A file may be a relative path
  /// (`a/b.ts`: parents are created); a folder too. Returns the full path.
  Future<String> createIn(String dir, String name, {required bool folder}) async {
    final why = badRelativePath(name);
    if (why != null) throw FilesError(FilesErrorKind.invalidName, why, raw: name);
    final rel = name.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    final full = joinPath(dir, rel);
    if (folder) {
      await createDir(full);
    } else {
      await createFile(full);
    }
    return full;
  }

  /// Rename or move (refuses to overwrite).
  Future<void> renamePath(String from, String to) => _call('rename_path', {'from': from, 'to': to}, write: true);

  /// Renames [path] to [newName] in the same folder; returns the new path
  /// ([path] itself when the name did not change).
  Future<String> renameTo(String path, String newName) async {
    final why = badFileName(newName);
    if (why != null) throw FilesError(FilesErrorKind.invalidName, why, raw: newName);
    final dest = joinPath(parentOf(path), newName.trim());
    if (dest == trimSep(path)) return path;
    await renamePath(path, dest);
    return dest;
  }

  /// Moves [srcs] into [destDir] (port of `moveEntries`): entries inside
  /// another moved folder go with it; an entry already there, or a folder
  /// into itself, is skipped.
  Future<MoveResult> moveInto(Iterable<String> srcs, String destDir) async {
    final dest = trimSep(destDir);
    final moved = <String, String>{};
    final failed = <String, String>{};
    for (final src in topLevel(srcs)) {
      final to = joinPath(dest, baseName(src));
      if (to == src) continue;
      if (isInside(dest, src)) continue;
      try {
        await renamePath(src, to);
        moved[src] = to;
      } catch (e) {
        failed[src] = filesErrorText(e);
      }
    }
    return MoveResult(moved: Map.unmodifiable(moved), failed: Map.unmodifiable(failed));
  }

  /// The folder a typed "Move to" answer means (port of `promptMove`): a
  /// path inside the project ("" or "." = the project's top folder). Throws
  /// [FilesError] with "Use a folder inside the project." or "There is no
  /// folder x in this project.".
  Future<String> resolveMoveFolder(String root, String typed) async {
    final rel = typed.trim().replaceAll(RegExp(r'^\.?/+|/+$'), '');
    final parts = rel == '.' ? const <String>[] : rel.split('/').where((p) => p.isNotEmpty).toList();
    if (parts.any((p) => p == '..' || p == '.')) {
      throw FilesError(FilesErrorKind.invalidName, FilesTexts.moveInsideProject, raw: typed);
    }
    final dest = [trimSep(root), ...parts].join('/');
    if (!await isDir(dest)) {
      throw FilesError(FilesErrorKind.notFound, FilesTexts.noFolder(rel.isEmpty ? '.' : rel), raw: typed);
    }
    return dest;
  }

  /// Moves [path] to the computer's Trash (`delete_path`).
  Future<void> trash(String path) => _call('delete_path', {'path': path}, write: true);

  /// Moves [paths] to the Trash (entries inside another one go with it).
  Future<TrashResult> trashMany(Iterable<String> paths) async {
    final removed = <String>[];
    final failed = <String, String>{};
    for (final p in topLevel(paths)) {
      try {
        await trash(p);
        removed.add(p);
      } catch (e) {
        failed[p] = filesErrorText(e);
      }
    }
    return TrashResult(removed: List.unmodifiable(removed), failed: Map.unmodifiable(failed));
  }

  /// Uploads [bytes] as [name] into [dir] (`import_file`); a taken name gets
  /// " (1)" and so on. Returns the path it got. Over 10 MB: refused here
  /// with "`<name>` is over 10 MB: not uploaded.".
  Future<String> importBytes(String dir, String name, List<int> bytes) async {
    final n = name.trim();
    final why = badFileName(n);
    if (why != null) throw FilesError(FilesErrorKind.invalidName, why, raw: name);
    if (bytes.length > maxUploadBytes) {
      throw FilesError(FilesErrorKind.tooLarge, FilesTexts.uploadTooBig(n), raw: 'upload size');
    }
    final r = await _call('import_file', {'dir': dir, 'name': n, 'dataBase64': base64Encode(bytes)}, timeout: uploadTimeout, write: true);
    return r is String ? r : joinPath(dir, n);
  }

  /// Uploads a file of this device (a picked file's path). The size is
  /// checked before the file is read.
  Future<String> importLocalFile(String dir, String localPath, {String? name}) async {
    final f = File(localPath);
    final n = (name ?? baseName(localPath)).trim();
    final size = await f.length();
    if (size > maxUploadBytes) {
      throw FilesError(FilesErrorKind.tooLarge, FilesTexts.uploadTooBig(n), raw: 'upload size');
    }
    return importBytes(dir, n, await f.readAsBytes());
  }

  // ------------------------------------------------------------- watching

  /// Watches [path] (a project folder, recursively) until the returned
  /// handle is cancelled. Several screens may watch the same folder.
  FsWatch watch(String path) {
    final p = trimSep(path);
    var w = _watches.where((x) => x.path == p).firstOrNull;
    if (w == null) {
      w = _Watch(p);
    } else {
      _watches.remove(w);
    }
    _watches.add(w); // the newest last: it wins on a desktop with one watch
    w.count++;
    _sendWatch(w);
    return FsWatch._(this, w);
  }

  /// The folders watched now, oldest first.
  List<String> get watched => [for (final w in _watches) w.path];

  void _release(_Watch w) {
    if (--w.count > 0 || _disposed) return;
    _watches.remove(w);
    if (link.status.online) {
      unawaited(_call('fs_unwatch', {'path': w.path}, timeout: const Duration(seconds: 10)).then<void>((_) {}, onError: (_) {}));
      // A desktop before S-D7 dropped every watch: the newest one comes back.
      if (_watches.isNotEmpty) _sendWatch(_watches.last);
    }
  }

  void _sendWatch(_Watch w) {
    if (_disposed || !link.status.online) return;
    // `keep` (S-D7): add this folder to the device's set instead of
    // replacing it; a desktop before S-D7 ignores it (one folder, the
    // newest wins, as above).
    _call('fs_watch', {'path': w.path, 'keep': true}, timeout: const Duration(seconds: 10)).then<void>(
      (_) {
        w.error = null;
        if (!w.ready.isCompleted) w.ready.complete(null);
      },
      onError: (Object e) {
        final fe = filesError(e);
        // Link trouble: the next reconnect sends it again.
        if (fe.transient) return;
        w.error = fe;
        if (w.ready.isCompleted) w.ready = Completer<FilesError?>();
        w.ready.complete(fe);
      },
    );
  }

  void _resendAll() {
    for (final w in List.of(_watches)) {
      _sendWatch(w);
    }
  }

  void dispose() {
    if (_disposed) return;
    final l = _bound;
    if (l != null && l.status.online) {
      for (final w in _watches) {
        unawaited(l.rpc('fs_unwatch', {'path': w.path}, timeout: const Duration(seconds: 5)).then<void>((_) {}, onError: (_) {}));
      }
    }
    _disposed = true;
    _watches.clear();
    for (final off in _offs) {
      off();
    }
    _offs.clear();
    unawaited(_statusSub?.cancel());
    unawaited(_changes.close());
    unawaited(_reconnects.close());
  }
}

/// Texts of the file actions, ported from the desktop
/// (`PD/src/lib/fileActions.ts`, `groups.svelte.ts`) so the screens of
/// W4-B / W4-C say the same thing.
abstract final class FilesTexts {
  static const moveInsideProject = 'Use a folder inside the project.';
  static String noFolder(String rel) => 'There is no folder $rel in this project.';
  static String uploadTooBig(String name) => '$name is over 10 MB: not uploaded.';
  static String uploaded(List<String> names) => names.length == 1 ? 'Uploaded ${names.first}' : 'Uploaded ${names.length} files';
  static String moved(int n, String dir) => 'Moved $n items to ${baseName(dir)}';
  static String trashed(int n) => 'Moved $n items to Trash';

  /// The delete confirm: `Move "x" to Trash?` or
  /// `Move 6 items (a, b, c, d, ...) to Trash?`.
  static String deleteQuestion(Iterable<String> paths) {
    final list = topLevel(paths);
    final names = list.map(baseName).toList();
    final what = list.length == 1
        ? '"${names.first}"'
        : '${list.length} items (${names.take(4).join(', ')}${list.length > 4 ? ', ...' : ''})';
    return 'Move $what to Trash?';
  }

  static const deleteTitle = 'Delete';
  static String moveTitle(List<String> paths) =>
      paths.length == 1 ? 'Move ${baseName(paths.first)} to folder' : 'Move ${paths.length} items to folder';
  static const movePlaceholder = 'e.g. docs/notes  (. = top folder)';

  // Save conflict (groups.svelte.ts `saveNow`; the tablet's message from
  // remote/core.ts).
  static const conflictTitle = 'Save';
  static const conflict = 'This file changed on the computer since you opened it.';
  static const conflictQuestion =
      'Replace it with your version, or drop your changes and load the server\'s? '
      '"Compare first" keeps your changes unsaved and shows both side by side; save again when you\'ve decided.';
  static const conflictReplace = 'Replace';
  static const conflictUseServer = "Use the server's";
  static const conflictCompare = 'Compare first';
}
