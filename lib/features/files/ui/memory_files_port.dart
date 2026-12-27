// An in-memory computer for the file browser: the design's files for
// goldens and the gallery ([filesDesignOverrides]), and the fake the W4-B
// tests drive. Writable, watchable, with a call log.
//
//   ProviderScope(overrides: filesDesignOverrides(), child: P7cLiveScreen(
//       computerId: designComputerId, root: designRoot, path: 'src/chats'))
//
// draws P7c exactly as the mock screen does (test/features/files/ui: same pixels as
// test/goldens/P7c.png). Every name, mark and meta comes from
// lib/data/mock/fixtures.dart: no mockup string is typed twice.
//
// Owner: W4-B (file browser).

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import '../../../data/mock/fixtures.dart';
import '../../../data/models.dart' show FileEntry, GitMark;
import 'files_format.dart';
import 'files_port.dart';
import 'files_providers.dart';

class MemoryNode {
  MemoryNode({this.dir = false, this.size, this.mtime, this.items});

  final bool dir;
  int? size;
  DateTime? mtime;

  /// A folder's shown item count when its children are not modelled.
  int? items;
}

class _MemoryWatch implements FilesWatch {
  _MemoryWatch(this.port, this.path);

  final MemoryFilesPort port;
  final String path;
  final ctl = StreamController<List<String>>.broadcast();

  @override
  Stream<List<String>> get changes => ctl.stream;

  @override
  void close() {
    port.watches.remove(this);
    port.calls.add('unwatch $path');
    unawaited(ctl.close());
  }
}

/// Listing keeps insertion order (a desktop sorts; the design fixture keeps
/// the mockup's order).
class MemoryFilesPort implements FilesPort {
  MemoryFilesPort({this.online = true, this.viewOnly = false, this.git, this.windowBranch, this.gitDelay});

  @override
  bool online;
  @override
  bool viewOnly;
  GitSnapshot? git;
  String? windowBranch;
  Duration? gitDelay;

  /// Absolute path → node, in listing order.
  final nodes = <String, MemoryNode>{};

  /// What was asked, in order ('list /p', 'rename /a -> /b', 'watch /p', …).
  final calls = <String>[];
  final trashed = <String>[];
  final imported = <String, Uint8List>{};
  final watches = <FilesWatch>[];

  /// Thrown by every listing while set.
  Object? listError;

  /// Thrown by the next write, once.
  Object? writeError;

  final _status = StreamController<void>.broadcast();

  void setOnline(bool v) {
    online = v;
    _status.add(null);
  }

  void setViewOnly(bool v) {
    viewOnly = v;
    _status.add(null);
  }

  void dir(String path, {int? items}) => nodes[trimSep(path)] = MemoryNode(dir: true, items: items);
  void file(String path, {int? size, DateTime? mtime}) => nodes[trimSep(path)] = MemoryNode(size: size, mtime: mtime);

  /// Tells the watches that [paths] changed (as `fs_change`).
  void emitChange(List<String> paths) {
    for (final w in List.of(watches)) {
      if (w is _MemoryWatch && (paths.isEmpty || paths.any((p) => isUnder(p, w.path)))) w.ctl.add(paths);
    }
  }

  @override
  Stream<void> get statusChanges => _status.stream;

  List<String> _children(String dir) => [
    for (final p in nodes.keys)
      if (parentDir(p) == trimSep(dir) && p != trimSep(dir)) p,
  ];

  @override
  Future<BrowserListing> list(String dir) async {
    calls.add('list $dir');
    await Future<void>.delayed(Duration.zero);
    if (!online) throw BrowserError.offline;
    if (listError != null) throw listError!;
    final d = nodes[trimSep(dir)];
    if (d == null || !d.dir) throw const BrowserError('failed', 'No such file or directory.');
    return BrowserListing([
      for (final p in _children(dir))
        BrowserEntry(
          name: baseName(p),
          path: p,
          isDir: nodes[p]!.dir,
          size: nodes[p]!.size,
          modified: nodes[p]!.mtime,
          items: nodes[p]!.dir ? (nodes[p]!.items ?? _children(p).length) : null,
        ),
    ]);
  }

  @override
  Future<GitSnapshot?> gitStatus(String root) async {
    calls.add('git $root');
    if (gitDelay != null) await Future<void>.delayed(gitDelay!);
    return git;
  }

  @override
  String? branchOf(String root) => windowBranch;

  @override
  Future<bool> isDir(String path) async => nodes[trimSep(path)]?.dir ?? false;

  Future<void> _write(String what) async {
    calls.add(what);
    await Future<void>.delayed(Duration.zero);
    if (!online) throw BrowserError.offline;
    if (viewOnly) throw BrowserError.readonly;
    final e = writeError;
    if (e != null) {
      writeError = null;
      throw e;
    }
  }

  void _parents(String path) {
    var p = parentDir(path);
    final made = <String>[];
    while (!nodes.containsKey(p) && p.length > 1) {
      made.add(p);
      p = parentDir(p);
    }
    for (final m in made.reversed) {
      nodes[m] = MemoryNode(dir: true);
    }
  }

  void _bumpItems(String dir, int by) {
    final d = nodes[trimSep(dir)];
    if (d != null && d.items != null) d.items = d.items! + by;
  }

  @override
  Future<void> createFile(String path) async {
    await _write('create_file $path');
    if (nodes.containsKey(trimSep(path))) throw const BrowserError('failed', 'Already exists.');
    _parents(path);
    nodes[trimSep(path)] = MemoryNode(size: 0, mtime: DateTime.now());
  }

  @override
  Future<void> createDir(String path) async {
    await _write('create_dir $path');
    if (nodes.containsKey(trimSep(path))) throw const BrowserError('failed', 'Already exists.');
    _parents(path);
    nodes[trimSep(path)] = MemoryNode(dir: true);
  }

  @override
  Future<void> rename(String from, String to) async {
    await _write('rename $from -> $to');
    if (nodes.containsKey(trimSep(to))) throw const BrowserError('failed', 'Already exists.');
    final moved = {
      for (final p in nodes.keys)
        if (isUnder(p, from)) p: nodes[p]!,
    };
    for (final p in moved.keys) {
      nodes.remove(p);
    }
    for (final e in moved.entries) {
      nodes[trimSep(to) + e.key.substring(trimSep(from).length)] = e.value;
    }
    if (parentDir(from) != parentDir(to)) {
      _bumpItems(parentDir(from), -1);
      _bumpItems(parentDir(to), 1);
    }
  }

  @override
  Future<void> trash(String path) async {
    await _write('delete $path');
    trashed.add(path);
    nodes.removeWhere((p, _) => isUnder(p, path));
    _bumpItems(parentDir(path), -1);
  }

  @override
  Future<String> importFile(String dir, String name, Uint8List bytes) async {
    await _write('import $dir $name');
    var target = joinPath(dir, name);
    var n = 1;
    while (nodes.containsKey(target)) {
      final dot = name.lastIndexOf('.');
      final stem = dot > 0 ? name.substring(0, dot) : name;
      final ext = dot > 0 ? name.substring(dot) : '';
      target = joinPath(dir, '$stem ($n)$ext');
      n++;
    }
    nodes[target] = MemoryNode(size: bytes.length, mtime: DateTime.now());
    imported[target] = bytes;
    return target;
  }

  @override
  FilesWatch watch(String path) {
    calls.add('watch $path');
    final w = _MemoryWatch(this, trimSep(path));
    watches.add(w);
    return w;
  }
}

// --------------------------------------------------------------- design

/// The design's computer id and project (`Mock.macbook`, `Mock.webApp`).
final designComputerId = Mock.macbook.id;
final designRoot = Mock.webApp.path;

/// "Now" for the design meta: a Saturday 14:05 (P7c clock), so "Mon" is
/// this week and "Dec 19" a week ago.
final designNow = DateTime(2026, 12, 26, 14, 5);

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// The time a design meta part ("14:01", "Mon", "Dec 19") stands for.
@visibleForTesting
DateTime? designWhen(String s, DateTime now) {
  final hm = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(s);
  if (hm != null) return DateTime(now.year, now.month, now.day, int.parse(hm[1]!), int.parse(hm[2]!));
  final wd = _weekdays.indexOf(s);
  if (wd >= 0) {
    for (var back = 1; back < 7; back++) {
      final d = now.subtract(Duration(days: back));
      if (d.weekday - 1 == wd) return DateTime(d.year, d.month, d.day, 10);
    }
  }
  final md = RegExp(r'^([A-Z][a-z]{2}) (\d{1,2})$').firstMatch(s);
  if (md != null && _months.contains(md[1])) return DateTime(now.year, _months.indexOf(md[1]!) + 1, int.parse(md[2]!), 10);
  return null;
}

/// Reads a design row (`FileEntry.meta`: "6 items", "4.1 KB · 14:01").
void _addDesign(MemoryFilesPort port, String dir, FileEntry e, DateTime now) {
  final path = joinPath(dir, e.name);
  final meta = e.meta ?? '';
  if (e.isDir) {
    final items = RegExp(r'^(\d+) items?$').firstMatch(meta);
    port.dir(path, items: items == null ? null : int.parse(items[1]!));
    return;
  }
  final parts = meta.split(' · ');
  final kb = RegExp(r'^([\d.]+) KB$').firstMatch(parts.first);
  port.file(
    path,
    size: kb == null ? null : (double.parse(kb[1]!) * 1024).round(),
    mtime: parts.length > 1 ? designWhen(parts[1], now) : null,
  );
}

/// The design's project: P7c's `src/chats` (`Mock.filesInChats`) and the T3
/// tree (`Mock.treeT3`), with the design's marks and branch.
MemoryFilesPort designFilesPort({bool viewOnly = false}) {
  final root = designRoot;
  final chats = joinPath(root, 'src/chats');
  final marks = <String, GitMark>{};
  final port = MemoryFilesPort(viewOnly: viewOnly);
  port.dir(root);
  // T3 tree: depth-indented rows → paths (the inline input row is not a file).
  final stack = <String>[root];
  for (final e in Mock.treeT3) {
    if (e.editing) continue;
    stack.length = e.depth + 1;
    final path = joinPath(stack.last, e.name);
    if (e.isDir) {
      if (!port.nodes.containsKey(path)) port.dir(path);
      stack.add(path);
    } else {
      port.file(path);
    }
    if (e.git != GitMark.none) marks[path] = e.git;
  }
  // P7c folder: the design's rows in its order, with sizes and times.
  for (final p in [...port.nodes.keys]) {
    if (parentDir(p) == chats) port.nodes.remove(p);
  }
  for (final e in Mock.filesInChats) {
    _addDesign(port, chats, e, designNow);
    if (e.git != GitMark.none) marks[joinPath(chats, e.name)] = e.git;
  }
  port.git = GitSnapshot(branch: Mock.webApp.branch, marks: marks);
  return port;
}

/// Overrides that draw the browser with the design's files (goldens,
/// gallery): the port, the clock and the computer's name.
List<Override> filesDesignOverrides({MemoryFilesPort? port}) {
  final p = port ?? designFilesPort();
  return [
    filesPortProvider.overrideWith((ref, _) => p),
    browserNowProvider.overrideWithValue(() => designNow),
    filesComputerNameProvider.overrideWith((ref, id) => id == Mock.macbook.id ? Mock.macbook.name : ''),
  ];
}
