// Riverpod providers of the file browser (FILE-1, FILE-2).
//
//   filesPortProvider(cid)          FilesPort of a computer (LinkFilesPort by default)
//   filesLinkStateProvider(cid)     online / view-only
//   filesTickProvider(FilesRoot)    the project's folder watch: a new tick
//                                   150 ms after a change (or right after an
//                                   own action / a reconnect)
//   filesGitProvider(FilesRoot)     branch + M/U marks, refreshed on ticks
//   filesFolderProvider(FilesDir)   one folder's entries, refreshed on ticks
//                                   touching it and when the link comes back
//                                   (both kept on this device, and shown from
//                                   there while the computer is offline)
//   filesOpsProvider(FilesRoot)     create / rename / move / delete / upload
//   filesComputerNameProvider(cid)  the computer's shown name
//   filesPickerProvider             picks files on the device (file_picker)
//   filesClipboardProvider          copies text
//   filesNavProvider                where taps go (routes, search entry)
//
// Goldens and tests override filesPortProvider with a fake (or the view
// providers with fixed values).
//
// Owner: W4-B (file browser).

import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../data/models.dart' show GitMark;
import '../../../data/offline/offline_store.dart';
import '../../../data/providers.dart' show linkProvider, savedComputerProvider;
import '../../composer/project_files.dart' show ProjectTree, readIndex;
import '../../offline_copy/data/copy_store.dart' show KeptFolder, copyStoreProvider;
import 'files_format.dart';
import 'files_port.dart';
import 'files_texts.dart';
import 'link_files_port.dart';

/// A project folder on a computer.
@immutable
class FilesRoot {
  const FilesRoot(this.computer, this.root);

  final String computer;

  /// Absolute path of the project folder.
  final String root;

  @override
  bool operator ==(Object other) => other is FilesRoot && other.computer == computer && samePath(other.root, root);

  @override
  int get hashCode => Object.hash(computer, trimSep(root));

  @override
  String toString() => 'FilesRoot($computer, $root)';
}

/// A folder inside a project ([dir] absolute; [dir] == [root] for the top).
@immutable
class FilesDir {
  const FilesDir(this.computer, this.root, this.dir);

  final String computer;
  final String root;
  final String dir;

  FilesRoot get project => FilesRoot(computer, root);

  @override
  bool operator ==(Object other) =>
      other is FilesDir && other.computer == computer && samePath(other.root, root) && samePath(other.dir, dir);

  @override
  int get hashCode => Object.hash(computer, trimSep(root), trimSep(dir));

  @override
  String toString() => 'FilesDir($computer, $dir)';
}

// ------------------------------------------------------------------ port

final filesPortProvider = Provider.family<FilesPort, String>((ref, computer) {
  final port = LinkFilesPort(PdBrowserLink(ref.watch(linkProvider(computer))));
  ref.onDispose(port.dispose);
  return port;
});

@immutable
class FilesLinkState {
  const FilesLinkState({required this.online, required this.viewOnly});

  final bool online;
  final bool viewOnly;

  @override
  bool operator ==(Object other) => other is FilesLinkState && other.online == online && other.viewOnly == viewOnly;

  @override
  int get hashCode => Object.hash(online, viewOnly);
}

final filesLinkStateProvider =
    NotifierProvider.autoDispose.family<FilesLinkStateNotifier, FilesLinkState, String>(FilesLinkStateNotifier.new);

class FilesLinkStateNotifier extends Notifier<FilesLinkState> {
  FilesLinkStateNotifier(this.computer);

  final String computer;

  @override
  FilesLinkState build() {
    final port = ref.watch(filesPortProvider(computer));
    FilesLinkState now() => FilesLinkState(online: port.online, viewOnly: port.viewOnly);
    final sub = port.statusChanges.listen((_) => state = now());
    ref.onDispose(sub.cancel);
    return now();
  }
}

// ----------------------------------------------------------------- ticks

/// A change in a project: [paths] changed (empty = anything may have).
@immutable
class FilesTick {
  const FilesTick(this.n, this.paths);

  final int n;
  final List<String> paths;

  /// Folder [dir] (or the listing of something inside it) may differ now.
  bool touches(String dir) => paths.isEmpty || paths.any((p) => isUnder(p, dir) || isUnder(dir, p));
}

final filesTickProvider = NotifierProvider.autoDispose.family<FilesTickNotifier, FilesTick, FilesRoot>(FilesTickNotifier.new);

class FilesTickNotifier extends Notifier<FilesTick> {
  FilesTickNotifier(this.project);

  final FilesRoot project;

  /// The Tauri tablet waits 150 ms after `fs_change` before re-listing.
  static const settle = Duration(milliseconds: 150);

  Timer? _timer;
  List<String>? _pending; // null = none; empty = everything

  @override
  FilesTick build() {
    final port = ref.watch(filesPortProvider(project.computer));
    final w = port.watch(project.root);
    final sub = w.changes.listen(_queue);
    ref.onDispose(() {
      _timer?.cancel();
      unawaited(sub.cancel());
      w.close();
    });
    return const FilesTick(0, []);
  }

  void _queue(List<String> paths) {
    final p = _pending;
    _pending = (p != null && p.isEmpty) || paths.isEmpty ? const [] : [...?p, ...paths];
    _timer?.cancel();
    _timer = Timer(settle, () {
      final next = _pending ?? const [];
      _pending = null;
      if (ref.mounted) state = FilesTick(state.n + 1, next);
    });
  }

  /// After an own action: re-list the folders holding [paths] now.
  void bump(List<String> paths) => state = FilesTick(state.n + 1, List.unmodifiable(paths));
}

// ------------------------------------------------------------------- git

@immutable
class GitView {
  const GitView({this.git, this.branch});

  final GitSnapshot? git;

  /// `git_status.branch`, else the window's branch (S-D2).
  final String? branch;
}

final filesGitProvider = NotifierProvider.autoDispose.family<FilesGitNotifier, GitView, FilesRoot>(FilesGitNotifier.new);

class FilesGitNotifier extends Notifier<GitView> {
  FilesGitNotifier(this.project);

  final FilesRoot project;
  int _seq = 0;

  @override
  GitView build() {
    final port = ref.watch(filesPortProvider(project.computer));
    ref.listen(filesTickProvider(project), (_, _) => unawaited(_load(port)));
    ref.listen(filesLinkStateProvider(project.computer), (prev, next) {
      if (next.online && prev?.online != true) unawaited(_load(port));
    });
    scheduleMicrotask(() {
      unawaited(_load(port));
      unawaited(_showKept());
    });
    return GitView(branch: port.branchOf(project.root));
  }

  /// The marks this device has, until the computer's answer is there.
  Future<void> _showKept() async {
    if (!ref.mounted) return;
    final kept = _gitOf((await ref.read(offlineStoreProvider).get(project.computer, OfflineKeys.git(trimSep(project.root))))?.value);
    if (kept == null || !ref.mounted || _answered) return;
    state = GitView(git: kept, branch: state.branch ?? kept.branch);
  }

  bool _answered = false;

  /// Asks for the marks again (pull to refresh, ⋮ Refresh).
  Future<void> refresh() => _load(ref.read(filesPortProvider(project.computer)));

  Future<void> _load(FilesPort port) async {
    if (!ref.mounted) return;
    final seq = ++_seq;
    final store = ref.read(offlineStoreProvider);
    final key = OfflineKeys.git(trimSep(project.root));
    final git = await port.gitStatus(project.root);
    if (!ref.mounted || seq != _seq) return;
    _answered = true;
    if (git != null) {
      unawaited(store.put(project.computer, key, _gitJson(git)));
    } else if (!port.online) {
      // Offline: the marks shown, else those kept.
      if (state.git != null) return;
      final kept = _gitOf((await store.get(project.computer, key))?.value);
      if (!ref.mounted || seq != _seq) return;
      state = GitView(git: kept, branch: kept?.branch ?? port.branchOf(project.root));
      return;
    }
    state = GitView(git: git, branch: git?.branch ?? port.branchOf(project.root));
  }
}

/// Keeps the marks of a project / the listing of a folder on this device.
Future<void> keepGit(OfflineStore store, FilesRoot at, GitSnapshot git) =>
    store.put(at.computer, OfflineKeys.git(trimSep(at.root)), _gitJson(git));

Future<void> keepFolder(OfflineStore store, String computer, String dir, BrowserListing r) =>
    store.put(computer, OfflineKeys.dir(trimSep(dir)), _folderJson(r));

Object _gitJson(GitSnapshot g) => {
  'branch': g.branch,
  'marks': {for (final e in g.marks.entries) e.key: e.value.name},
};

GitSnapshot? _gitOf(Object? j) {
  if (j is! Map) return null;
  final marks = j['marks'];
  return GitSnapshot(
    branch: j['branch'] is String ? j['branch'] as String : null,
    marks: {
      if (marks is Map)
        for (final e in marks.entries) '${e.key}': ?GitMark.values.asNameMap()[e.value],
    },
  );
}

// --------------------------------------------------------------- folders

@immutable
class BrowserFolder {
  const BrowserFolder({this.entries = const [], this.loaded = false, this.loading = false, this.error, this.truncated = false, this.at});

  final List<BrowserEntry> entries;

  /// A listing arrived at least once.
  final bool loaded;
  final bool loading;

  /// Why the folder could not be listed (shown instead of the list).
  final String? error;
  final bool truncated;

  /// When the computer gave [entries].
  final DateTime? at;
}

Object _folderJson(BrowserListing r) => {
  'cut': r.truncated,
  'rows': [
    for (final e in r.entries) [e.name, e.path, e.isDir, e.size, e.modified?.millisecondsSinceEpoch, e.items],
  ],
};

BrowserFolder? _folderOf(OfflineItem? x) {
  final j = x?.value;
  if (j is! Map || j['rows'] is! List) return null;
  return BrowserFolder(
    loaded: true,
    truncated: j['cut'] == true,
    at: x!.at,
    entries: [
      for (final r in j['rows'] as List)
        if (r is List && r.length == 6)
          BrowserEntry(
            name: '${r[0]}',
            path: '${r[1]}',
            isDir: r[2] == true,
            size: r[3] as int?,
            modified: r[4] is int ? DateTime.fromMillisecondsSinceEpoch(r[4] as int) : null,
            items: r[5] as int?,
          ),
    ],
  );
}

final filesFolderProvider =
    NotifierProvider.autoDispose.family<FilesFolderNotifier, BrowserFolder, FilesDir>(FilesFolderNotifier.new);

class FilesFolderNotifier extends Notifier<BrowserFolder> {
  FilesFolderNotifier(this.at);

  final FilesDir at;
  int _seq = 0;

  @override
  BrowserFolder build() {
    ref.watch(filesPortProvider(at.computer));
    ref.listen(filesTickProvider(at.project), (_, next) {
      if (next.touches(at.dir)) unawaited(refresh());
    });
    ref.listen(filesLinkStateProvider(at.computer), (prev, next) {
      if (next.online && prev?.online != true) unawaited(refresh());
    });
    scheduleMicrotask(() {
      unawaited(refresh());
      unawaited(_showKept());
    });
    return const BrowserFolder(loading: true);
  }

  /// What this device has is shown until the computer's answer is there.
  Future<void> _showKept() async {
    if (!ref.mounted) return;
    final BrowserFolder? was;
    try {
      was = await _kept(ref.read(offlineStoreProvider), OfflineKeys.dir(trimSep(at.dir)));
    } catch (_) {
      return;
    }
    if (was == null || !ref.mounted || state.loaded || !state.loading) return;
    state = BrowserFolder(entries: was.entries, loaded: true, loading: true, truncated: was.truncated, at: was.at);
  }

  /// What this device has of the folder: the project's offline copy, where
  /// every file opens, else the last listing.
  Future<BrowserFolder?> _kept(OfflineStore store, String key) async {
    final copy = await ref.read(copyStoreProvider)?.folderAt(at.computer, at.dir);
    if (copy?.at != null) return _copiedFolder(at.dir, copy!);
    final was = _folderOf(await store.get(at.computer, key));
    if (was != null) return was;
    if (copy != null) return _copiedFolder(at.dir, copy);
    // Never listed: put together from the names of the project's files.
    final names = await readIndex(store, at.project);
    return names == null ? null : folderFromNames(names.$1, at.dir, names.$2);
  }

  /// Lists the folder again; the old entries stay until the answer, and while
  /// the computer is offline (else the ones this device kept are shown).
  Future<void> refresh() async {
    if (!ref.mounted) return;
    final port = ref.read(filesPortProvider(at.computer));
    final seq = ++_seq;
    final store = ref.read(offlineStoreProvider);
    final key = OfflineKeys.dir(trimSep(at.dir));
    state = BrowserFolder(entries: state.entries, loaded: state.loaded, loading: true, truncated: state.truncated, at: state.at);
    try {
      final r = await port.list(at.dir);
      if (!ref.mounted || seq != _seq) return;
      state = BrowserFolder(entries: r.entries, loaded: true, truncated: r.truncated, at: DateTime.now());
      unawaited(store.put(at.computer, key, _folderJson(r)));
    } catch (e) {
      if (!ref.mounted || seq != _seq) return;
      final err = filesErrorOf(e);
      if (err.code == 'offline') {
        final was = state.loaded ? state : await _kept(store, key);
        if (!ref.mounted || seq != _seq) return;
        if (was != null) {
          state = BrowserFolder(entries: was.entries, loaded: true, truncated: was.truncated, at: was.at);
          return;
        }
        state = BrowserFolder(error: port.online ? err.text : BrowserTexts.notKept);
        return;
      }
      // Gone, or no longer allowed: not kept either.
      if (port.online) unawaited(store.remove(at.computer, key));
      state = BrowserFolder(error: err.text);
    }
  }
}

/// Folder [dir] as the names of the project's files give it; null when no
/// file is inside.
BrowserFolder? folderFromNames(ProjectTree tree, String dir, DateTime at) {
  final below = relativeTo(tree.root, dir);
  final start = below.isEmpty ? '' : '$below/';
  final dirs = <String>{};
  final files = <BrowserEntry>[];
  for (final f in tree.files) {
    if (!f.rel.startsWith(start)) continue;
    final rest = f.rel.substring(start.length);
    final cut = rest.indexOf('/');
    if (cut >= 0) {
      dirs.add(rest.substring(0, cut));
    } else {
      files.add(BrowserEntry(name: rest, path: joinPath(dir, rest), isDir: false, size: f.size, modified: f.modified));
    }
  }
  if (dirs.isEmpty && files.isEmpty) return null;
  return BrowserFolder(
    loaded: true,
    truncated: tree.truncated,
    at: at,
    entries: sortEntries([for (final d in dirs) BrowserEntry(name: d, path: joinPath(dir, d), isDir: true), ...files]),
  );
}

BrowserFolder _copiedFolder(String dir, KeptFolder c) => BrowserFolder(
  loaded: true,
  at: c.at,
  entries: sortEntries([
    for (final n in c.folders) BrowserEntry(name: n, path: joinPath(dir, n), isDir: true),
    for (final f in c.files)
      BrowserEntry(
        name: baseName(f.rel),
        path: joinPath(dir, baseName(f.rel)),
        isDir: false,
        size: f.size,
        modified: DateTime.fromMicrosecondsSinceEpoch(f.changed ~/ 1000),
      ),
  ]),
);

// ------------------------------------------------------------------- ops

/// A file picked on this device for upload.
class PickedFile {
  const PickedFile({required this.name, required this.length, required this.read});

  final String name;
  final Future<int?> Function() length;
  final Future<Uint8List> Function() read;
}

typedef FilesPicker = Future<List<PickedFile>> Function();

/// The device's file picker (photos, PDFs, any file; several at once).
final filesPickerProvider = Provider<FilesPicker>(
  (ref) => () async {
    final files = await FilePicker.pickFiles();
    return [
      for (final f in files)
        PickedFile(name: f.name, length: () async => f.lengthSync() ?? await f.length(), read: f.readAsBytes),
    ];
  },
);

typedef FilesClipboard = Future<void> Function(String text);

final filesClipboardProvider = Provider<FilesClipboard>(
  (ref) => (text) => Clipboard.setData(ClipboardData(text: text)),
);

/// The largest file a device uploads (the link carries it as base64 in one
/// request of at most 16 MiB).
const uploadMax = 10 * 1024 * 1024;

/// What a batch action did: a message to flash (null = nothing to say).
@immutable
class OpResult {
  const OpResult({this.message, this.ok = true, this.paths = const []});

  final String? message;

  /// False when something failed (the message says what).
  final bool ok;

  /// New paths (created / renamed / uploaded).
  final List<String> paths;
}

/// [from] in [project] was renamed / moved to [to], or deleted ([to] null),
/// by an own action (P7c, the tablet Files panel).
typedef FilesPathChanged = void Function(FilesRoot project, String from, String? to);

/// Who follows own renames, moves and deletes: the integrator plugs in the
/// editor (its open file tabs and documents retarget or close, W4-DEV-1;
/// lib/app/files_routes.dart). Default: nobody.
final filesPathChangedProvider = Provider<FilesPathChanged>((ref) => (_, _, _) {});

/// Kept per project (not auto-disposed): an action outlives the frame it was
/// started in, and its refresh must still reach the folders.
final filesOpsProvider = Provider.family<FilesOps, FilesRoot>((ref, project) {
  return FilesOps(
    port: ref.watch(filesPortProvider(project.computer)),
    root: project.root,
    changed: (paths) {
      if (ref.mounted) ref.read(filesTickProvider(project).notifier).bump(paths);
    },
    pathChanged: (from, to) {
      if (ref.mounted) ref.read(filesPathChangedProvider)(project, from, to);
    },
  );
});

/// The FILE-2 actions, ported from fileActions.ts (texts and guards).
class FilesOps {
  FilesOps({
    required this.port,
    required this.root,
    required this.changed,
    this.pathChanged,
    this.reconnectWait = const Duration(seconds: 15),
  });

  final FilesPort port;
  final String root;

  /// Re-list the folders holding these paths.
  final void Function(List<String> paths) changed;

  /// [from] was renamed / moved to [to], or deleted ([to] null).
  final void Function(String from, String? to)? pathChanged;

  /// How long an upload that found the link down waits for it to come
  /// back before it gives up (W4-DEV-2).
  final Duration reconnectWait;

  /// `createEntry`: a file (parents too) or folder named [name] inside [dir].
  Future<OpResult> create(String dir, String name, {required bool isDir}) async {
    final n = name.trim();
    final problem = nameProblem(n, nested: true);
    if (problem != null) return OpResult(ok: false, message: problem.isEmpty ? null : problem);
    final full = joinPath(dir, n);
    try {
      isDir ? await port.createDir(full) : await port.createFile(full);
      changed([full]);
      return OpResult(paths: [full]);
    } catch (e) {
      return OpResult(ok: false, message: BrowserTexts.couldntCreate(n, filesErrorOf(e)));
    }
  }

  /// `promptRename`: [path] gets [newName] in the same folder.
  Future<OpResult> rename(String path, String newName) async {
    final current = baseName(path);
    final n = newName.trim();
    final problem = nameProblem(n);
    if (problem != null) return OpResult(ok: false, message: problem.isEmpty ? null : problem);
    final dest = joinPath(parentDir(path), n);
    if (samePath(dest, path)) return const OpResult();
    try {
      await port.rename(path, dest);
      changed([path, dest]);
      pathChanged?.call(path, dest);
      return OpResult(paths: [dest]);
    } catch (e) {
      return OpResult(ok: false, message: BrowserTexts.couldntRename(current, filesErrorOf(e)));
    }
  }

  /// Can [paths] move into [destDir]? (`resolveDropTarget` guards: not into
  /// itself or below it, and not when all are there already.)
  static bool canMoveInto(List<String> paths, String destDir) {
    final srcs = paths.map(trimSep).toList();
    if (srcs.isEmpty) return false;
    if (srcs.any((s) => isUnder(destDir, s))) return false;
    if (srcs.every((s) => samePath(parentDir(s), destDir))) return false;
    return true;
  }

  /// `moveEntries`: each top-level path into [destDir], refusing a move into
  /// itself; one refresh at the end.
  Future<OpResult> move(List<String> paths, String destDir) async {
    if (!isUnder(destDir, root)) return const OpResult(ok: false, message: BrowserTexts.moveInside);
    final failed = <String>[];
    final moved = <String>[];
    for (final src in topLevel(paths)) {
      final dest = joinPath(destDir, baseName(src));
      if (samePath(dest, src)) continue;
      if (isUnder(destDir, src)) continue;
      try {
        await port.rename(src, dest);
        moved
          ..add(src)
          ..add(dest);
        pathChanged?.call(src, dest);
      } catch (e) {
        failed.add('${baseName(src)}: ${filesErrorOf(e)}');
      }
    }
    if (moved.isNotEmpty || failed.isNotEmpty) changed([...moved, destDir]);
    final count = moved.length ~/ 2;
    if (failed.isNotEmpty) return OpResult(ok: false, message: BrowserTexts.couldntMove(failed));
    return OpResult(
      message: count > 1 ? BrowserTexts.movedMany(count, samePath(destDir, root) ? baseName(root) : baseName(destDir)) : null,
      paths: [for (var i = 1; i < moved.length; i += 2) moved[i]],
    );
  }

  /// `deleteEntries` after the confirm: each top-level path to the Trash.
  Future<OpResult> delete(List<String> paths) async {
    final list = topLevel(paths);
    final failed = <String>[];
    final gone = <String>[];
    for (final p in list) {
      try {
        await port.trash(p);
        gone.add(p);
        pathChanged?.call(p, null);
      } catch (e) {
        failed.add('${baseName(p)}: ${filesErrorOf(e)}');
      }
    }
    if (list.isNotEmpty) changed(list);
    if (failed.isNotEmpty) return OpResult(ok: false, message: BrowserTexts.couldntDelete(failed));
    return OpResult(message: list.length > 1 ? BrowserTexts.deletedMany(list.length) : null, paths: gone);
  }

  /// `uploadFromDevice`: copies [files] into [dir]; over 10 MB is refused.
  /// [flash] gets each problem as it happens (Tauri flashes per file).
  Future<OpResult> upload(String dir, List<PickedFile> files, {void Function(String message)? flash}) async {
    final done = <String>[];
    final paths = <String>[];
    var ok = true;
    for (final f in files) {
      final size = await f.length();
      if (size != null && size > uploadMax) {
        ok = false;
        flash?.call(BrowserTexts.tooBig(f.name));
        continue;
      }
      try {
        final bytes = await f.read();
        if (bytes.length > uploadMax) {
          ok = false;
          flash?.call(BrowserTexts.tooBig(f.name));
          continue;
        }
        paths.add(await _importOnce(dir, f.name, bytes));
        done.add(f.name);
      } catch (e) {
        ok = false;
        flash?.call(BrowserTexts.couldntUpload(f.name, filesErrorOf(e)));
      }
    }
    if (done.isEmpty) return OpResult(ok: ok);
    changed([dir, ...paths]);
    return OpResult(
      ok: ok,
      message: done.length == 1 ? BrowserTexts.uploaded(done.first) : BrowserTexts.uploadedMany(done.length),
      paths: paths,
    );
  }

  /// `import_file`, sent again once when the link was down (W4-DEV-2): the
  /// system picker puts the app in the background, and the link's resume
  /// check may be reconnecting just when the picked file comes back. The
  /// upload waits up to [reconnectWait] for the link instead of failing. A
  /// timeout ("did not answer") is not retried: the file may have landed.
  Future<String> _importOnce(String dir, String name, Uint8List bytes) async {
    try {
      return await port.importFile(dir, name, bytes);
    } on BrowserError catch (e) {
      if (e.code != 'offline' || e.text != BrowserError.offline.text) rethrow;
      if (!await _waitOnline()) rethrow;
      return port.importFile(dir, name, bytes);
    }
  }

  /// Waits until the link is up (true), or [reconnectWait] passed (false).
  Future<bool> _waitOnline() async {
    if (port.online) return true;
    try {
      await port.statusChanges.where((_) => port.online).first.timeout(reconnectWait);
    } catch (_) {
      // timed out (or the status stream ended)
    }
    return port.online;
  }
}

// ------------------------------------------------------------- shell glue

/// "Now" for the meta line (tests fix it).
final browserNowProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// The computer's shown name (alias first).
final filesComputerNameProvider = Provider.family<String, String>(
  (ref, computer) => ref.watch(savedComputerProvider(computer))?.displayName ?? '',
);

/// Locations of the live file screens (FEATURE_MAP wave 4: the integrator
/// adds `/files/:cid?root&path` and `/files/:cid/edit`). [path] is relative
/// to [root] ('' = the project folder).
abstract final class FilesRoutes {
  /// [show]: the name of the file marked in that folder.
  static String browse(String computer, String root, {String path = '', String show = ''}) =>
      '/files/${Uri.encodeComponent(computer)}?root=${Uri.encodeQueryComponent(root)}'
      '${path.isEmpty ? '' : '&path=${Uri.encodeQueryComponent(path)}'}'
      '${show.isEmpty ? '' : '&show=${Uri.encodeQueryComponent(show)}'}';
  static String edit(String computer, String root, String path) =>
      '/files/${Uri.encodeComponent(computer)}/edit?root=${Uri.encodeQueryComponent(root)}'
      '&path=${Uri.encodeQueryComponent(path)}';
}

/// A file or folder the tablet's Files panel should show: its folders open,
/// its row marked. The panel takes it, now or once it is on screen.
typedef FilesReveal = ({String computer, String root, String path, bool isDir});

final filesRevealProvider = NotifierProvider<FilesRevealer, FilesReveal?>(FilesRevealer.new);

class FilesRevealer extends Notifier<FilesReveal?> {
  @override
  FilesReveal? build() => null;

  void show(String computer, String root, String path, {bool isDir = false}) =>
      state = (computer: computer, root: root, path: path, isDir: isDir);

  void taken() => state = null;
}

/// Where the browser's taps go. The integrator overrides [filesNavProvider]
/// to plug in W4-C's editor and W4-D's search.
class FilesNav {
  const FilesNav({this.search});

  /// Opens folder [at] (P7c pushes a new page). False when there is no
  /// router: the screen then changes folder in place.
  bool openFolder(BuildContext context, FilesDir at) {
    final router = GoRouter.maybeOf(context);
    if (router == null) return false;
    unawaited(router.push(FilesRoutes.browse(at.computer, at.root, path: relativeTo(at.root, at.dir))));
    return true;
  }

  /// Opens file [path] (absolute) in the editor (P8, W4-C).
  void openFile(BuildContext context, FilesRoot project, String path) {
    GoRouter.maybeOf(context)?.push(FilesRoutes.edit(project.computer, project.root, relativeTo(project.root, path)));
  }

  /// The 🔍 entry (W4-D: names + contents from folder [at]). Null = the
  /// icon does nothing yet.
  final void Function(BuildContext context, FilesDir at)? search;
}

final filesNavProvider = Provider<FilesNav>((ref) => const FilesNav());
