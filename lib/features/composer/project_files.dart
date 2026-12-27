// "@path" (CHAT-4, P4b "File"): a picker over this project's folder that puts
// `@relative/path ` into the message. The folder comes from the desktop's
// read rpc `list_dir_tree {path}` → `{nodes:[{name, path, is_dir, children?}],
// truncated}` (paired connections only; view-only devices only inside the
// computer's roots). The desktop skips node_modules, .git, target… and cuts
// deep levels of big folders (`truncated`).
//
// Owner: W3-B (composer).

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';

/// One file of the project, its path relative to the project folder.
class ProjectFile {
  const ProjectFile({required this.rel, required this.path});

  /// e.g. `src/chats/list.ts`.
  final String rel;

  /// Absolute path on the computer.
  final String path;

  String get name {
    final i = rel.lastIndexOf('/');
    return i < 0 ? rel : rel.substring(i + 1);
  }

  /// The folder part, '' at the top (`src/chats`).
  String get dir {
    final i = rel.lastIndexOf('/');
    return i < 0 ? '' : rel.substring(0, i);
  }

  @override
  String toString() => 'ProjectFile($rel)';
}

/// The files of a project folder (folders themselves are not listed).
class ProjectTree {
  const ProjectTree({required this.root, required this.files, this.truncated = false});

  final String root;
  final List<ProjectFile> files;

  /// The desktop left deeper levels out (big folder).
  final bool truncated;
}

String _trimSlash(String p) => p.length > 1 && p.endsWith('/') ? p.substring(0, p.length - 1) : p;

/// [path] relative to [root] (`/` separators); [path] itself when it is not inside.
String relativeTo(String root, String path) {
  final r = _trimSlash(root);
  if (path == r) return '';
  if (path.startsWith('$r/')) return path.substring(r.length + 1);
  if (r == '/' && path.startsWith('/')) return path.substring(1);
  return path;
}

/// Reads a `list_dir_tree` answer. Top-level files first, then each folder's
/// files depth-first, in the desktop's order (folders before files, by name).
ProjectTree parseProjectTree(String root, Object? result) {
  final files = <ProjectFile>[];
  var truncated = false;
  List<dynamic> nodes = const [];
  if (result is Map) {
    if (result['nodes'] is List) nodes = result['nodes'] as List;
    truncated = result['truncated'] == true;
  } else if (result is List) {
    nodes = result;
  }
  void walk(List<dynamic> level, int depth) {
    if (depth > 64) return;
    final dirs = <Map>[];
    for (final n in level) {
      if (n is! Map) continue;
      final path = n['path'];
      if (path is! String || path.isEmpty) continue;
      if (n['is_dir'] == true) {
        dirs.add(n);
      } else {
        files.add(ProjectFile(rel: relativeTo(root, path), path: path));
      }
    }
    for (final d in dirs) {
      if (d['children'] is List) walk(d['children'] as List, depth + 1);
    }
  }

  walk(nodes, 0);
  return ProjectTree(root: root, files: List.unmodifiable(files), truncated: truncated);
}

/// How well [q] matches a file (lower = better, -1 = no match): the name
/// starts with it, then the name has it, then the path has it, then the
/// letters of the path in order.
int fileScore(String q, ProjectFile f) {
  if (q.isEmpty) return 0;
  final name = f.name.toLowerCase(), rel = f.rel.toLowerCase();
  final i = name.indexOf(q);
  if (i == 0) return 0;
  if (i > 0) return 1;
  if (rel.contains(q)) return 2;
  var k = 0;
  for (var j = 0; j < rel.length && k < q.length; j++) {
    if (rel[j] == q[k]) k++;
  }
  return k == q.length ? 3 : -1;
}

/// The files to show for a search (best first, then the tree's order), at most [max].
List<ProjectFile> filterFiles(List<ProjectFile> files, String query, {int max = 300}) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return files.length <= max ? files : files.sublist(0, max);
  final scored = <(ProjectFile, int, int)>[];
  for (var i = 0; i < files.length; i++) {
    final s = fileScore(q, files[i]);
    if (s >= 0) scored.add((files[i], s, i));
  }
  scored.sort((a, b) => a.$2 != b.$2 ? a.$2.compareTo(b.$2) : a.$3.compareTo(b.$3));
  return [for (final s in scored.take(max)) s.$1];
}

/// `@rel ` as typed into a message. A path with spaces is quoted
/// (`@"my file.md"`), as Claude Code reads it.
String mentionOf(String rel) => rel.contains(' ') ? '@"$rel" ' : '@$rel ';

/// [value] with `@rel ` put in at the cursor (at the end when there is no
/// cursor), with a space before it when the text there does not end in one.
TextEditingValue insertMention(TextEditingValue value, String rel) {
  final text = value.text;
  final sel = value.selection;
  final start = sel.isValid ? sel.start.clamp(0, text.length) : text.length;
  final end = sel.isValid ? sel.end.clamp(0, text.length) : text.length;
  final before = text.substring(0, start);
  final after = text.substring(end);
  final lead = before.isEmpty || RegExp(r'\s$').hasMatch(before) ? '' : ' ';
  var m = mentionOf(rel);
  if (after.startsWith(' ')) m = m.substring(0, m.length - 1);
  final out = '$before$lead$m$after';
  final pos = before.length + lead.length + m.length + (after.startsWith(' ') ? 1 : 0);
  return TextEditingValue(text: out, selection: TextSelection.collapsed(offset: pos.clamp(0, out.length)));
}

/// The last folder name of [root] (`/Users/me/web-app` → `web-app`).
String folderName(String root) {
  final parts = root.split('/').where((p) => p.isNotEmpty).toList();
  return parts.isEmpty ? root : parts.last;
}

/// Lists a project folder on a computer. Tests override it.
typedef ProjectTreeLoader = Future<ProjectTree> Function(String computer, String root);

/// Default: the desktop's `list_dir_tree` over the computer's link (20 s).
final projectTreeLoaderProvider = Provider<ProjectTreeLoader>((ref) {
  return (computer, root) async {
    final link = ref.read(linkProvider(computer));
    final result = await link.rpc<Object?>('list_dir_tree', {'path': root}, const Duration(seconds: 20));
    return parseProjectTree(root, result);
  };
});
