// A live folder for a screen (P7c list, the tablet Files panel): its entries,
// git marks and branch, refreshed when files change on the computer.
//
// While a [FolderController] lives it watches the project folder ([root],
// recursively, through the repo's shared watches), and re-lists 150 ms after
// a burst of `fs_change` under it (the tablet's refresh delay,
// `PD/src/tablet/Workspace.svelte:154-168`), after a reconnect, and on
// [FolderController.refresh] (after a create / rename / move / delete / upload).
// A listing error is kept as [FolderView.error] (shown as text, FILE-1).
//
// Owner: W4-A (files data).

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../data/sync/clock.dart';
import 'errors.dart';
import 'files_repo.dart';
import 'models.dart';
import 'paths.dart';

/// Which folder of which computer; [root] is the project folder (watched,
/// git root, breadcrumb start). [path] defaults to [root].
@immutable
class FolderQuery {
  const FolderQuery(this.computer, this.root, [String? path]) : _path = path;

  final String computer;
  final String root;
  final String? _path;

  String get path => _path ?? root;

  @override
  bool operator ==(Object other) => other is FolderQuery && other.computer == computer && other.root == root && other.path == path;

  @override
  int get hashCode => Object.hash(computer, root, path);

  @override
  String toString() => 'FolderQuery($computer, $root, $path)';
}

/// One breadcrumb part: P7c "web-app › src › chats" (tap = go up).
@immutable
class Crumb {
  const Crumb(this.name, this.path);

  final String name;
  final String path;
}

/// What a folder screen draws.
@immutable
class FolderView {
  const FolderView({
    required this.root,
    required this.path,
    this.entries = const [],
    this.git,
    this.branch,
    this.loading = false,
    this.loaded = false,
    this.detailed = false,
    this.truncated = false,
    this.error,
    this.watchError,
  });

  final String root;
  final String path;
  final List<FsEntry> entries;

  /// Null while unknown or when the computer has no `git_status`.
  final GitStatus? git;

  /// The branch for the header: `git_status`, else the project's
  /// `workspaces` row (S-D2).
  final String? branch;

  /// A listing is running (the old entries stay shown).
  final bool loading;

  /// The first listing finished (with entries or an [error]).
  final bool loaded;

  /// Sizes / times / counts are known (S-D6a `list_dir`).
  final bool detailed;
  final bool truncated;

  /// Why the folder could not be listed (a screen shows [FilesError.text]).
  final FilesError? error;

  /// The computer does not watch this folder (changes need a refresh).
  final FilesError? watchError;

  /// A file's mark (folders carry none in the design).
  FileMark? markOf(FsEntry e) => e.isDir ? null : git?.markOf(e.path);

  /// "web-app", "src", "chats" from [root] down to [path].
  List<Crumb> get crumbs {
    final out = [Crumb(baseName(root), trimSep(root))];
    final rel = relativeTo(root, path);
    if (rel.isEmpty || rel == path) return out;
    var at = trimSep(root);
    for (final part in rel.split('/')) {
      if (part.isEmpty) continue;
      at = joinPath(at, part);
      out.add(Crumb(part, at));
    }
    return out;
  }

  FolderView copyWith({
    List<FsEntry>? entries,
    Object? git = _keep,
    Object? branch = _keep,
    bool? loading,
    bool? loaded,
    bool? detailed,
    bool? truncated,
    Object? error = _keep,
    Object? watchError = _keep,
  }) => FolderView(
    root: root,
    path: path,
    entries: entries ?? this.entries,
    git: identical(git, _keep) ? this.git : git as GitStatus?,
    branch: identical(branch, _keep) ? this.branch : branch as String?,
    loading: loading ?? this.loading,
    loaded: loaded ?? this.loaded,
    detailed: detailed ?? this.detailed,
    truncated: truncated ?? this.truncated,
    error: identical(error, _keep) ? this.error : error as FilesError?,
    watchError: identical(watchError, _keep) ? this.watchError : watchError as FilesError?,
  );
}

const _keep = Object();

/// Keeps one [FolderView] current.
class FolderController {
  FolderController(
    this.repo,
    this.query, {
    this.clock = const SyncClock(),
    this.debounce = const Duration(milliseconds: 150),
    bool watch = true,
  }) : _view = FolderView(root: query.root, path: query.path, loading: true) {
    if (watch) {
      _watch = repo.watch(query.root);
      unawaited(
        _watch!.ready.then((e) {
          if (!_disposed && e != null) _set(_view.copyWith(watchError: e));
        }),
      );
    }
    _subs.add(repo.changesUnder(query.root).listen((_) => _soon()));
    _subs.add(repo.reconnects.listen((_) => _soon()));
    unawaited(refresh());
  }

  final FilesRepo repo;
  final FolderQuery query;
  final SyncClock clock;
  final Duration debounce;
  FsWatch? _watch;
  final List<StreamSubscription<Object?>> _subs = [];
  final _views = StreamController<FolderView>.broadcast(sync: true);
  FolderView _view;
  Timer? _timer;
  int _seq = 0;
  bool _disposed = false;

  FolderView get view => _view;
  Stream<FolderView> get views => _views.stream;

  void _set(FolderView v) {
    if (_disposed) return;
    _view = v;
    _views.add(v);
  }

  void _soon() {
    _timer?.cancel();
    _timer = clock.timer(debounce, () => unawaited(refresh()));
  }

  /// Lists the folder and reads the git marks again; the newest call wins.
  Future<void> refresh() async {
    if (_disposed) return;
    final seq = ++_seq;
    _set(_view.copyWith(loading: true));
    final listing = repo.list(query.path).then<Object>((l) => l, onError: (Object e) => filesError(e));
    final git = repo.gitStatus(query.root).then<GitStatus?>((g) => g, onError: (Object _) => null);
    final l = await listing;
    final g = await git;
    if (_disposed || seq != _seq) return;
    final branch = g?.branch ?? repo.branchOf(query.root);
    if (l is DirListing) {
      _set(
        _view.copyWith(
          entries: l.entries,
          detailed: l.detailed,
          truncated: l.truncated,
          git: g,
          branch: branch,
          loading: false,
          loaded: true,
          error: null,
        ),
      );
    } else {
      _set(_view.copyWith(entries: const [], git: g, branch: branch, loading: false, loaded: true, error: l as FilesError));
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _timer?.cancel();
    _watch?.cancel();
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    unawaited(_views.close());
  }
}
