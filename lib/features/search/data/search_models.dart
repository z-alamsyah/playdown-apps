// Search data shapes (FILE-4).
//
// Wire formats (desktop `PD/src-tauri/src/lib.rs`, unchanged by S-D6/S-D7):
// - `list_dir_tree {path}` → `{nodes:[{name, path, is_dir, children?}],
//   truncated}` (older desktops: a bare node list). At most 60 000 nodes;
//   skips node_modules .git target dist build .svelte-kit .next .cache.
// - `search_in_files {root, query}` → `[{path, line, text}]`: absolute path,
//   0-based line, the line trimmed and cut to 200 characters. Case-insensitive
//   substring, at most 500 results, files over 1.5 MB skipped, no cancel.
//
// Owner: W4-D (search).

/// Most results `search_in_files` returns (the desktop stops there).
const int maxSearchResults = 500;

/// Most rows quick open lists (Tauri QuickOpen).
const int maxQuickOpenResults = 100;

String _trimSlash(String p) => p.length > 1 && p.endsWith('/') ? p.substring(0, p.length - 1) : p;

/// [path] relative to [root] (`/` separators); [path] itself when outside.
String searchRelative(String root, String path) {
  final r = _trimSlash(root);
  if (path == r) return '';
  if (path.startsWith('$r/')) return path.substring(r.length + 1);
  if (r == '/' && path.startsWith('/')) return path.substring(1);
  return path;
}

/// Last part of a path (`/a/b/list.ts` → `list.ts`; also `\` separators).
String searchBaseName(String path) {
  final p = _trimSlash(path);
  final i = p.lastIndexOf(RegExp(r'[/\\]'));
  return i < 0 ? p : p.substring(i + 1);
}

/// The folder part of a relative path ('' at the top).
String searchDirOf(String rel) {
  final i = rel.lastIndexOf('/');
  return i < 0 ? '' : rel.substring(0, i);
}

/// Whether [path] is [root] or inside it.
bool searchIsUnder(String root, String path) {
  final r = _trimSlash(root);
  return path == r || path.startsWith(r == '/' ? '/' : '$r/');
}

/// One file of the project folder.
class IndexedFile {
  const IndexedFile({required this.path, required this.rel});

  /// Absolute path on the computer.
  final String path;

  /// Path relative to the project folder (`src/chats/list.ts`).
  final String rel;

  String get name => searchBaseName(rel.isEmpty ? path : rel);
  String get dir => searchDirOf(rel);

  @override
  bool operator ==(Object other) => other is IndexedFile && other.path == path && other.rel == rel;

  @override
  int get hashCode => Object.hash(path, rel);

  @override
  String toString() => 'IndexedFile($rel)';
}

/// Every file of a project folder, in the tree's order (depth first).
class FileIndex {
  const FileIndex({required this.root, required this.files, this.truncated = false});

  final String root;
  final List<IndexedFile> files;

  /// The desktop left part of a very large folder out.
  final bool truncated;

  static const empty = FileIndex(root: '', files: []);
}

/// Reads a `list_dir_tree` answer into a [FileIndex] (files only, in the
/// desktop's node order, depth first like the Tauri `workspace.files`).
FileIndex parseFileIndex(String root, Object? result) {
  final files = <IndexedFile>[];
  var truncated = false;
  List<dynamic> nodes = const [];
  if (result is Map) {
    if (result['nodes'] is List) nodes = result['nodes'] as List;
    truncated = result['truncated'] == true;
  } else if (result is List) {
    nodes = result;
  }
  void walk(List<dynamic> level, int depth) {
    if (depth > 128) return;
    for (final n in level) {
      if (n is! Map) continue;
      final path = n['path'];
      if (path is! String || path.isEmpty) continue;
      if (n['is_dir'] == true) {
        final kids = n['children'];
        if (kids is List) walk(kids, depth + 1);
      } else {
        files.add(IndexedFile(path: path, rel: searchRelative(root, path)));
      }
    }
  }

  walk(nodes, 0);
  return FileIndex(root: root, files: List.unmodifiable(files), truncated: truncated);
}

/// One `search_in_files` match.
class SearchHit {
  const SearchHit({required this.path, required this.line, required this.text});

  /// Absolute path on the computer.
  final String path;

  /// 0-based line (as the desktop sends it). Show [displayLine].
  final int line;

  /// The matching line, trimmed, at most 200 characters.
  final String text;

  /// 1-based line number for the UI and for opening the editor.
  int get displayLine => line + 1;

  @override
  bool operator ==(Object other) =>
      other is SearchHit && other.path == path && other.line == line && other.text == text;

  @override
  int get hashCode => Object.hash(path, line, text);

  @override
  String toString() => 'SearchHit($path:$line)';
}

/// Reads a `search_in_files` answer (rows without a path are skipped).
List<SearchHit> parseSearchHits(Object? result) {
  final out = <SearchHit>[];
  final rows = result is List ? result : (result is Map && result['matches'] is List ? result['matches'] as List : const []);
  for (final r in rows) {
    if (r is! Map) continue;
    final path = r['path'];
    if (path is! String || path.isEmpty) continue;
    final line = r['line'];
    final text = r['text'];
    out.add(SearchHit(
      path: path,
      line: line is num ? line.toInt() : 0,
      text: text is String ? text : '',
    ));
  }
  return out;
}

/// The hits of one file, in result order.
class SearchGroup {
  const SearchGroup({required this.path, required this.rel, required this.hits});

  final String path;
  final String rel;
  final List<SearchHit> hits;

  String get name => searchBaseName(path);
  String get dir => searchDirOf(rel);
}

/// [hits] grouped per file, keeping the order files first appear in.
List<SearchGroup> groupHits(String root, List<SearchHit> hits) {
  final map = <String, List<SearchHit>>{};
  for (final h in hits) {
    (map[h.path] ??= []).add(h);
  }
  return [
    for (final e in map.entries) SearchGroup(path: e.key, rel: searchRelative(root, e.key), hits: List.unmodifiable(e.value)),
  ];
}

/// [text] split around the first case-insensitive [query] for highlighting:
/// (before, hit, after). No match → (text, '', '').
(String, String, String) highlightParts(String text, String query) {
  final q = query.trim();
  if (q.isEmpty) return (text, '', '');
  // A RegExp rather than toLowerCase().indexOf: lower-casing can change the
  // length of some characters, which would shift the indexes.
  final m = RegExp(RegExp.escape(q), caseSensitive: false).firstMatch(text);
  if (m == null) return (text, '', '');
  return (text.substring(0, m.start), text.substring(m.start, m.end), text.substring(m.end));
}

/// What a tap on a result opens: a file, at a 1-based [line] for a content
/// match (null for quick open).
class SearchTarget {
  const SearchTarget({required this.path, required this.rel, this.line});

  final String path;
  final String rel;

  /// 1-based line to scroll to, or null.
  final int? line;

  String get name => searchBaseName(path);

  @override
  bool operator ==(Object other) => other is SearchTarget && other.path == path && other.line == line;

  @override
  int get hashCode => Object.hash(path, line);

  @override
  String toString() => 'SearchTarget($rel${line == null ? '' : ':$line'})';
}

/// Called with the result the user tapped.
typedef SearchOpen = void Function(SearchTarget target);
