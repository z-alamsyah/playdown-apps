// Search over W4-A's FilesRepo instead of the raw link: same rpcs, but with
// the files data's error texts, capability tracking and its one `fs_change`
// fan-out (S-D7 `root` included). The integrator switches to it with
//
//   searchSourceProvider.overrideWith((ref) => FilesRepoSearchSource((c) => ref.read(filesRepoProvider(c)))),
//
// (or makes it the default in search_source.dart). Written against the
// W4-A API of 2026-12-25: FilesRepo.tree / search / changesUnder /
// reconnects, FileTree.files + truncated, FsNode.path, SearchHit.path /
// line / text, FilesError.text.
//
// Owner: W4-D (search).

import 'dart:async';

import '../../files/data/errors.dart' show FilesError, FilesErrorKind;
import '../../files/data/files_repo.dart';
import 'search_models.dart';
import 'search_source.dart';

class FilesRepoSearchSource extends SearchSource {
  FilesRepoSearchSource(this.repoOf, {this.copied, this.searchCopy});

  /// The files of [root] in its offline copy; null = there is none.
  final Future<List<String>?> Function(String computer, String root)? copied;

  /// Searches the offline copy of [root]; null = there is none.
  final Future<List<SearchHit>?> Function(String computer, String root, String query)? searchCopy;

  static bool _away(Object e) =>
      e is FilesError && (e.kind == FilesErrorKind.offline || e.kind == FilesErrorKind.timeout);

  /// The files data of a computer (`filesRepoProvider(computer)`).
  final FilesRepo Function(String computer) repoOf;

  Never _fail(Object e) => throw SearchFailure(e is FilesError ? e.text : searchErrorText(e));

  @override
  Future<FileIndex> files(String computer, String root) async {
    try {
      final t = await repoOf(computer).tree(root);
      return FileIndex(
        root: root,
        files: List.unmodifiable([for (final n in t.files) IndexedFile(path: n.path, rel: searchRelative(root, n.path))]),
        truncated: t.truncated,
      );
    } catch (e) {
      if (_away(e)) {
        final kept = await copied?.call(computer, root);
        if (kept != null) {
          return FileIndex(root: root, files: [for (final p in kept) IndexedFile(path: p, rel: searchRelative(root, p))]);
        }
      }
      _fail(e);
    }
  }

  @override
  Future<List<SearchHit>> searchInFiles(String computer, String root, String query) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    try {
      final hits = await repoOf(computer).search(root, q);
      return [for (final h in hits) SearchHit(path: h.path, line: h.line, text: h.text)];
    } catch (e) {
      if (_away(e)) {
        final kept = await searchCopy?.call(computer, root, q);
        if (kept != null) return kept;
      }
      _fail(e);
    }
  }

  /// Changes under the folder, and a reconnect (the list may be stale).
  @override
  Stream<void> changes(String computer, String root) {
    final repo = repoOf(computer);
    late StreamController<void> out;
    final subs = <StreamSubscription<void>>[];
    out = StreamController<void>.broadcast(
      onListen: () {
        subs
          ..add(repo.changesUnder(root).listen((_) => out.add(null)))
          ..add(repo.reconnects.listen((_) => out.add(null)));
      },
      onCancel: () {
        for (final s in subs) {
          unawaited(s.cancel());
        }
        subs.clear();
      },
    );
    return out.stream;
  }
}
