// Where search reads from (FILE-4): the file list of a project folder (quick
// open) and the desktop's `search_in_files` (search in files), per computer.
//
// The default [LinkSearchSource] talks to the computer's link directly
// (`PdLink.rpc` with the read rpcs `list_dir_tree` and `search_in_files`,
// both in the companion's RPC_READ and allowed for view-only devices inside
// the computer's roots) and refreshes the file list on `fs_change` events of
// the folder (sent while the folder is watched; the watch itself belongs to
// the files data, W4-A). When W4-A's `FilesRepo` is wired, the integrator may
// override [searchSourceProvider] with an adapter over it (see the unit
// report); nothing else changes.
//
// Owner: W4-D (search).

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/link/link.dart' show LinkError;
import '../../../data/providers.dart' show linkProvider;
import '../search_texts.dart';
import 'search_models.dart';

/// The folder of a search: a project root on one computer.
typedef SearchScope = ({String computer, String root});

/// A failed list or search, with the text to show.
class SearchFailure implements Exception {
  const SearchFailure(this.text);

  /// The reason, already readable ("outside the folders open in Playdown",
  /// "not connected to the computer", "the computer did not answer").
  final String text;

  @override
  String toString() => text;
}

/// Readable reason of a list / search error. Strips the `cmd: ` prefix the
/// link puts on its own timeout text.
String searchErrorText(Object e) {
  if (e is SearchFailure) return e.text;
  if (e is TimeoutException) return SearchTexts.noAnswer;
  var text = e is LinkError ? e.message : '$e';
  text = text.replaceFirst(RegExp(r'^(list_dir_tree|search_in_files): '), '');
  if (text.startsWith('Exception: ')) text = text.substring('Exception: '.length);
  return text.trim().isEmpty ? 'failed' : text.trim();
}

abstract class SearchSource {
  /// Every file of [root] on [computer] (quick open, the P7c names).
  Future<FileIndex> files(String computer, String root);

  /// `search_in_files` over [root]. [query] is sent trimmed; empty → [].
  Future<List<SearchHit>> searchInFiles(String computer, String root, String query);

  /// Fires when files under [root] changed (the file list is re-read).
  Stream<void> changes(String computer, String root) => const Stream.empty();
}

/// Runs a read rpc on a computer: `PdLink.rpc` in the app, a fake in tests.
typedef SearchRpc = Future<Object?> Function(String computer, String cmd, Map<String, Object?> args, Duration timeout);

/// Events named `ev` from a computer's link (`PdLink.events`).
typedef SearchEvents = Stream<Map<String, dynamic>> Function(String computer, String ev);

class LinkSearchSource extends SearchSource {
  LinkSearchSource({
    required this.rpc,
    this.events,
    this.listTimeout = const Duration(seconds: 30),
    this.searchTimeout = const Duration(seconds: 60),
  });

  final SearchRpc rpc;
  final SearchEvents? events;

  /// `list_dir_tree` walks up to 60 000 nodes.
  final Duration listTimeout;

  /// `search_in_files` reads every file under 1.5 MB until 500 matches.
  final Duration searchTimeout;

  @override
  Future<FileIndex> files(String computer, String root) async {
    try {
      final r = await rpc(computer, 'list_dir_tree', {'path': root}, listTimeout);
      return parseFileIndex(root, r);
    } catch (e) {
      throw SearchFailure(searchErrorText(e));
    }
  }

  @override
  Future<List<SearchHit>> searchInFiles(String computer, String root, String query) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    try {
      final r = await rpc(computer, 'search_in_files', {'root': root, 'query': q}, searchTimeout);
      return parseSearchHits(r);
    } catch (e) {
      throw SearchFailure(searchErrorText(e));
    }
  }

  @override
  Stream<void> changes(String computer, String root) {
    final ev = events;
    if (ev == null) return const Stream.empty();
    return ev(computer, 'fs_change').where((e) {
      // S-D7 may name the watched folder the change belongs to.
      final changedRoot = e['root'];
      if (changedRoot is String && (searchIsUnder(root, changedRoot) || searchIsUnder(changedRoot, root))) {
        return true;
      }
      final paths = e['paths'];
      // No list = something changed somewhere: re-read.
      if (paths is! List) return true;
      return paths.any((p) => p is String && searchIsUnder(root, p));
    }).map((_) {});
  }
}

/// An in-memory folder: [contents] maps absolute paths to file text. It
/// answers like the desktop (case-insensitive substring per line, 0-based
/// lines, trimmed text cut to 200 characters, at most 500 results). For tests,
/// goldens and the gallery.
class MemorySearchSource extends SearchSource {
  MemorySearchSource(this.contents, {this.truncated = false, this.failList, this.failSearch, this.delay});

  final Map<String, String> contents;
  final bool truncated;

  /// When set, `files` / `searchInFiles` throw a [SearchFailure] with it.
  String? failList;
  String? failSearch;

  /// Wait this long before answering (to see "Searching…").
  final Duration? delay;

  final _changes = StreamController<void>.broadcast();

  /// Calls made, for tests: `files:<root>` / `search:<query>`.
  final calls = <String>[];

  /// Fire a change (as an `fs_change` would).
  void changed() => _changes.add(null);

  @override
  Future<FileIndex> files(String computer, String root) async {
    calls.add('files:$root');
    if (delay != null) await Future<void>.delayed(delay!);
    if (failList != null) throw SearchFailure(failList!);
    final paths = contents.keys.where((p) => searchIsUnder(root, p) && p != root).toList()..sort();
    return FileIndex(
      root: root,
      files: [for (final p in paths) IndexedFile(path: p, rel: searchRelative(root, p))],
      truncated: truncated,
    );
  }

  @override
  Future<List<SearchHit>> searchInFiles(String computer, String root, String query) async {
    calls.add('search:$query');
    if (delay != null) await Future<void>.delayed(delay!);
    if (failSearch != null) throw SearchFailure(failSearch!);
    final q = query.toLowerCase();
    if (q.trim().isEmpty) return const [];
    final out = <SearchHit>[];
    final paths = contents.keys.where((p) => searchIsUnder(root, p)).toList()..sort();
    for (final p in paths) {
      final lines = contents[p]!.split('\n');
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].toLowerCase().contains(q)) {
          final t = lines[i].trim();
          out.add(SearchHit(path: p, line: i, text: t.length > 200 ? t.substring(0, 200) : t));
          if (out.length >= maxSearchResults) return out;
        }
      }
    }
    return out;
  }

  @override
  Stream<void> changes(String computer, String root) => _changes.stream;
}

/// The search source. Default: the computer's link. Tests and goldens
/// override it (e.g. with a [MemorySearchSource]).
final searchSourceProvider = Provider<SearchSource>((ref) {
  return LinkSearchSource(
    rpc: (computer, cmd, args, timeout) => ref.read(linkProvider(computer)).rpc<Object?>(cmd, args, timeout),
    events: (computer, ev) => ref.read(linkProvider(computer)).events(ev),
  );
});

/// The file list of a folder, re-read 150 ms after a change under it (Tauri
/// `Workspace.svelte` refreshes 150 ms after `fs_change`). Kept while a
/// search widget of that folder is on screen. No automatic retry: the
/// widgets show the reason and a "Try again" (which invalidates this).
final searchIndexProvider = FutureProvider.autoDispose.family<FileIndex, SearchScope>(
  (ref, scope) async {
    final source = ref.watch(searchSourceProvider);
    Timer? later;
    final sub = source.changes(scope.computer, scope.root).listen((_) {
      later?.cancel();
      later = Timer(const Duration(milliseconds: 150), ref.invalidateSelf);
    });
    ref.onDispose(() {
      later?.cancel();
      unawaited(sub.cancel());
    });
    return source.files(scope.computer, scope.root);
  },
  retry: (_, _) => null,
);
