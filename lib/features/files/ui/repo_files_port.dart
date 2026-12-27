// [FilesPort] over W4-A's `FilesRepo` (lib/features/files/data), so the
// browser shares the files stack (watches, capability memory, error texts)
// with the editor once both are wired. Recommended default for
// `filesPortProvider` at integration:
//
//   filesPortProvider.overrideWith((ref, cid) => RepoFilesPort(ref.watch(filesRepoProvider(cid))))
//
// (or make it the provider's body). [LinkFilesPort] stays as the stand-alone
// fallback this unit was built and tested with.
//
// Owner: W4-B (file browser).

import 'dart:async';
import 'dart:typed_data';

import '../data/errors.dart' as data;
import '../data/files_repo.dart' as data;
import '../data/models.dart' as data;
import 'files_format.dart';
import 'files_port.dart';
import 'link_files_port.dart' show withoutSkipped;

/// A W4-A error → the browser's (its text is already the one to show).
BrowserError browserErrorOfRepo(Object e) {
  final fe = data.filesError(e);
  final code = switch (fe.kind) {
    data.FilesErrorKind.offline || data.FilesErrorKind.timeout => 'offline',
    data.FilesErrorKind.viewOnly => 'readonly',
    data.FilesErrorKind.unsupported => 'unsupported',
    _ => 'failed',
  };
  return BrowserError(code, fe.text);
}

class RepoFilesPort implements FilesPort {
  RepoFilesPort(this.repo);

  final data.FilesRepo repo;

  Future<T> _guard<T>(Future<T> Function() f) async {
    try {
      return await f();
    } catch (e) {
      throw browserErrorOfRepo(e);
    }
  }

  @override
  bool get online => repo.online;

  @override
  bool get viewOnly => repo.viewOnly;

  @override
  Stream<void> get statusChanges => repo.link.statusChanges;

  @override
  Future<BrowserListing> list(String dir) => _guard(() async {
    final r = await repo.list(dir);
    // `list_dir` includes .git, node_modules, dist…; drop them like the
    // desktop tree and search do (W4-DEV-9, `kSkippedDirs`).
    return BrowserListing(
      withoutSkipped([
        for (final e in r.entries)
          BrowserEntry(name: e.name, path: e.path, isDir: e.isDir, size: e.size, modified: e.modified, items: e.items),
      ]),
      truncated: r.truncated,
    );
  });

  @override
  Future<GitSnapshot?> gitStatus(String root) async {
    try {
      final g = await repo.gitStatus(root);
      if (g == null) return null;
      if (!g.repo) return const GitSnapshot();
      return GitSnapshot(
        branch: g.branch,
        marks: {
          for (final m in g.marks.entries)
            if (m.value != data.FileMark.deleted) trimSep(m.key): m.value.gitMark,
        },
      );
    } catch (_) {
      return null;
    }
  }

  @override
  String? branchOf(String root) => repo.branchOf(root);

  @override
  Future<bool> isDir(String path) => _guard(() => repo.isDir(path));

  @override
  Future<void> createFile(String path) => _guard(() => repo.createFile(path));

  @override
  Future<void> createDir(String path) => _guard(() => repo.createDir(path));

  @override
  Future<void> rename(String from, String to) => _guard(() => repo.renamePath(from, to));

  @override
  Future<void> trash(String path) => _guard(() => repo.trash(path));

  @override
  Future<String> importFile(String dir, String name, Uint8List bytes) => _guard(() => repo.importBytes(dir, name, bytes));

  @override
  FilesWatch watch(String path) => _RepoWatch(repo, path);
}

class _RepoWatch implements FilesWatch {
  _RepoWatch(data.FilesRepo repo, String path) : _w = repo.watch(path) {
    final dir = trimSep(path);
    _subs.add(repo.changesUnder(dir).listen((c) {
      final mine = [
        for (final p in c.paths)
          if (isUnder(p, dir)) p,
      ];
      // A burst named only by its watched folder: anything may have changed.
      _ctl.add(mine.isEmpty ? const [] : mine);
    }));
    _subs.add(repo.reconnects.listen((_) => _ctl.add(const [])));
  }

  final data.FsWatch _w;
  final _subs = <StreamSubscription<Object?>>[];
  final _ctl = StreamController<List<String>>.broadcast();
  bool _closed = false;

  @override
  Stream<List<String>> get changes => _ctl.stream;

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _w.cancel();
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    unawaited(_ctl.close());
  }
}
