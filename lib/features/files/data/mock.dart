// The design's files as data (P7c "web-app › src › chats", P8 list.ts), so
// goldens and the gallery draw the live screens without a computer:
//
//   ProviderScope(overrides: [filesFixtureProvider.overrideWithValue(FilesFixture.design())], …)
//
// Every value is built from lib/data/mock/fixtures.dart (names, branch,
// marks, code) so no mockup string is typed twice. The sizes and times give
// back the fixture's meta texts with [FilesFixture.now] ("4.1 KB · 14:01",
// "2.3 KB · Mon", "0.9 KB · Dec 19", "6 items").
//
// Owner: W4-A (files data).

import 'package:flutter/foundation.dart';

import '../../../data/mock/fixtures.dart';
import '../../../data/models.dart' show GitMark;
import 'doc_store.dart';
import 'folder_view.dart';
import 'models.dart';
import 'notes.dart';
import 'paths.dart';

/// Fixed files data for one screen state.
@immutable
class FilesFixture {
  const FilesFixture({
    required this.now,
    required this.folders,
    this.docs = const {},
    this.notes = NotesSnapshot.empty,
    this.trees = const {},
  });

  /// The design's state: the P7c clock (Friday 2026-12-25, 14:05). Rows keep
  /// the fixture's order (the design draws `components` before `__tests__`;
  /// a live listing sorts like the desktop, `__tests__` first).
  factory FilesFixture.design() {
    final now = DateTime(2026, 12, 25, 14, 5);
    final view = designFolderView(now);
    final list = joinPath(view.path, Mock.editorFile);
    final text = [for (final l in Mock.codeListTs) l.tokens.map((t) => t.text).join()].join('\n');
    return FilesFixture(
      now: now,
      folders: {view.path: view},
      docs: {list: Doc(path: list, content: text, saved: text, stamp: 'design', loaded: true)},
    );
  }

  /// "Now" for the meta texts (P7c times).
  final DateTime now;

  /// By folder path; a folder not listed reads as an empty, loaded folder.
  final Map<String, FolderView> folders;

  /// By file path; a file not listed reads as not open (null).
  final Map<String, Doc> docs;
  final NotesSnapshot notes;

  /// By project root.
  final Map<String, FileTree> trees;

  FolderView folder(FolderQuery q) =>
      folders[trimSep(q.path)] ?? FolderView(root: q.root, path: q.path, loaded: true);

  Doc? doc(String path) => docs[trimSep(path)];

  FileTree tree(String root) => trees[trimSep(root)] ?? FileTree(root: root, nodes: const []);
}

/// The project root of the design's files (`~/work/web-app` on "MacBook Kerja").
const designRoot = '/Users/me/work/web-app';

/// P7c: web-app › src › chats.
FolderView designFolderView(DateTime now) {
  final dir = [designRoot, ...Mock.crumbs.skip(1)].join('/');
  final today = DateTime(now.year, now.month, now.day);
  final monday = today.subtract(Duration(days: now.weekday - 1));
  // Meta texts of the fixture rows, back into sizes and times.
  (int?, DateTime?) parse(String? meta) {
    if (meta == null) return (null, null);
    final parts = meta.split(' · ');
    int? size;
    DateTime? at;
    for (final p in parts) {
      final kb = RegExp(r'^([\d.]+) KB$').firstMatch(p);
      final hm = RegExp(r'^(\d\d):(\d\d)$').firstMatch(p);
      final md = RegExp(r'^([A-Z][a-z]{2}) (\d+)$').firstMatch(p);
      const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
      if (kb != null) {
        size = (double.parse(kb.group(1)!) * 1024).round();
      } else if (hm != null) {
        at = today.add(Duration(hours: int.parse(hm.group(1)!), minutes: int.parse(hm.group(2)!)));
      } else if (days.contains(p)) {
        at = monday.add(Duration(days: days.indexOf(p), hours: 10));
      } else if (md != null && months.contains(md.group(1))) {
        at = DateTime(now.year, months.indexOf(md.group(1)!) + 1, int.parse(md.group(2)!), 10);
      }
    }
    return (size, at);
  }

  final entries = <FsEntry>[];
  final marks = <String, FileMark>{};
  for (final f in Mock.filesInChats) {
    final path = joinPath(dir, f.name);
    if (f.isDir) {
      final items = int.tryParse((f.meta ?? '').split(' ').first);
      entries.add(FsEntry(name: f.name, path: path, isDir: true, items: items));
    } else {
      final (size, at) = parse(f.meta);
      entries.add(FsEntry(name: f.name, path: path, isDir: false, size: size, modified: at));
    }
    if (f.git == GitMark.modified) marks[path] = FileMark.modified;
    if (f.git == GitMark.untracked) marks[path] = FileMark.untracked;
  }
  return FolderView(
    root: designRoot,
    path: dir,
    entries: List.unmodifiable(entries),
    git: GitStatus(branch: Mock.filesBranch, marks: Map.unmodifiable(marks)),
    branch: Mock.filesBranch,
    loaded: true,
    detailed: true,
  );
}
