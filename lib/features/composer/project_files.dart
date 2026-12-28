// "@path" (CHAT-4, P4b "File"): a picker over this project's folder that puts
// `@relative/path ` into the message. The folder comes from the desktop's
// read rpc `list_dir_tree {path}` → `{nodes:[{name, path, is_dir, children?}],
// truncated}` (paired connections only; view-only devices only inside the
// computer's roots). The desktop skips node_modules, .git, target… and cuts
// deep levels of big folders (`truncated`).
//
// Owner: W3-B (composer).

import 'dart:async';
import 'dart:convert';
import 'dart:io' show gzip;

import 'package:flutter/foundation.dart' show compute, immutable;
import 'package:flutter/services.dart';

import '../../app/di/di.dart';
import '../../data/cubits.dart';
import '../../data/link/link.dart';
import '../../data/offline/offline_store.dart';
import '../files/ui/files_cubits.dart' show FilesRoot;
import '../offline_copy/data/copy_source.dart';

/// One file of the project, its path relative to the project folder.
class ProjectFile {
  ProjectFile({required this.rel, required this.path, this.size, this.modified});

  late final String _lower = rel.toLowerCase();

  /// e.g. `src/chats/list.ts`.
  final String rel;

  /// Absolute path on the computer.
  final String path;

  /// When the computer says.
  final int? size;
  final DateTime? modified;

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
  /// [rels] relative to [root].
  ProjectTree.of(this.root, Iterable<String> rels, {this.truncated = false})
    : files = List.unmodifiable([for (final r in rels) ProjectFile(rel: r, path: '${_trimSlash(root)}/$r')]);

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
  final rel = f._lower;
  final name = rel.substring(rel.lastIndexOf('/') + 1);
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

/// How long an older companion and the desktop get for the whole tree.
const projectTreeTimeout = Duration(seconds: 60);

class ProjectTreeSource extends Held<ProjectTreeLoader> {
  const ProjectTreeSource(super.it);
}

/// The names of all files of a project, for searching.
@immutable
class ProjectIndex {
  const ProjectIndex({this.tree, this.loading = false, this.error, this.at});

  final ProjectTree? tree;
  final bool loading;

  /// Why the names could not be had (an older [tree] may still be there).
  final String? error;
  final DateTime? at;
}

/// Shows the names kept on this device at once, and asks the computer for
/// new ones when those are older than [fresh].
class ProjectIndexCubit extends AppCubit<ProjectIndex> {
  ProjectIndexCubit(this.deps, this.project) : super(const ProjectIndex(loading: true)) {
    scheduleMicrotask(() => unawaited(_start()));
  }

  final Deps deps;

  final FilesRoot project;

  static const fresh = Duration(minutes: 1);

  Future<void> _start() async {
    if (isClosed) return;
    final kept = await readIndex(deps.read<OfflineStore>(), project);
    if (isClosed) return;
    if (kept != null) {
      emit(ProjectIndex(tree: kept.$1, at: kept.$2));
      if (DateTime.now().difference(kept.$2) < fresh) return;
    }
    await refresh();
  }

  Future<void> refresh() async {
    if (isClosed) return;
    final store = deps.read<OfflineStore>();
    emit(ProjectIndex(tree: state.tree, at: state.at, loading: true));
    try {
      final tree = await deps.read<ProjectTreeSource>().it(project.computer, project.root);
      unawaited(keepIndex(store, project, tree));
      if (!isClosed) emit(ProjectIndex(tree: tree, at: DateTime.now()));
    } catch (e) {
      if (isClosed) return;
      final why = '$e'.replaceFirst(RegExp(r'^(LinkError|Exception): '), '').replaceFirst('list_dir_tree: ', '');
      emit(ProjectIndex(tree: state.tree, at: state.at, error: why));
    }
  }
}

/// More names than this are packed away from the screen's thread.
const _many = 2000;

/// Keeps the names of [tree] on this device (packed: 25,000 take about 200 KB).
Future<void> keepIndex(OfflineStore store, FilesRoot at, ProjectTree tree) async {
  // One line per file: its name, then size and time (seconds) when known.
  final rels = [
    for (final f in tree.files)
      if (!f.rel.contains('\t'))
        f.size == null ? f.rel : '${f.rel}\t${f.size}\t${(f.modified?.millisecondsSinceEpoch ?? 0) ~/ 1000}',
  ];
  final z = rels.length > _many ? await compute(_pack, rels) : _pack(rels);
  await store.put(at.computer, OfflineKeys.index(_trimSlash(at.root)), {'z': z, 'cut': tree.truncated});
}

Future<(ProjectTree, DateTime)?> readIndex(OfflineStore store, FilesRoot at) async {
  final x = await store.get(at.computer, OfflineKeys.index(_trimSlash(at.root)));
  final j = x?.value;
  if (j is! Map || j['z'] is! String) return null;
  final z = j['z'] as String;
  try {
    final rels = z.length > 16 * 1024 ? await compute(_unpack, z) : _unpack(z);
    final top = _trimSlash(at.root);
    ProjectFile file(String line) {
      final p = line.split('\t');
      final s = p.length > 2 ? int.tryParse(p[2]) ?? 0 : 0;
      return ProjectFile(
        rel: p[0],
        path: '$top/${p[0]}',
        size: p.length > 1 ? int.tryParse(p[1]) : null,
        modified: s > 0 ? DateTime.fromMillisecondsSinceEpoch(s * 1000) : null,
      );
    }

    return (
      ProjectTree(root: at.root, files: List.unmodifiable(rels.map(file)), truncated: j['cut'] == true),
      x!.at,
    );
  } catch (_) {
    return null;
  }
}

String _pack(List<String> rels) => base64Encode(gzip.encode(utf8.encode(rels.where((r) => !r.contains('\n')).join('\n'))));

List<String> _unpack(String z) {
  final text = utf8.decode(gzip.decode(base64Decode(z)));
  return text.isEmpty ? const [] : text.split('\n');
}

void registerComposerProjectFiles(Deps deps) {
  deps.lazy<ProjectTreeSource>((deps) {
    return ProjectTreeSource((computer, root) async {
      final link = deps.read<PdLink>(computer);
      if (link.proto >= copyProto && (link.target?.paired ?? false)) {
        final source = deps.read<CopySources>(computer).it();
        try {
          final all = await source.list(root);
          final top = _trimSlash(root);
          return ProjectTree(
            root: root,
            files: List.unmodifiable([
              for (final f in all.files)
                ProjectFile(
                  rel: f.rel,
                  path: '$top/${f.rel}',
                  size: f.size,
                  modified: DateTime.fromMicrosecondsSinceEpoch(f.changed ~/ 1000),
                ),
            ]),
          );
        } catch (_) {
          // Too many files, or not over this address: the desktop is asked.
        } finally {
          source.close();
        }
      }
      return parseProjectTree(root, await link.rpc<Object?>('list_dir_tree', {'path': root}, projectTreeTimeout));
    });
  });
  deps.keyed<ProjectIndexCubit, FilesRoot>(ProjectIndexCubit.new, temporary: true);
}
