// The values the files data hands to screens, read from the desktop's
// answers (FEATURE_MAP FILE-1…3, section 3 S-D6):
//
//   list_dir {path}        → [{name, path, is_dir, size, mtime, items?}]   (S-D6a)
//   list_dir_tree {path}   → {nodes:[{name, path, is_dir, children?}], truncated}
//   git_status {root}      → {branch, files:[{path, mark:"M"|"U"|"A"|"D"}]} (S-D6)
//   stat {path}            → {size, mtime, dir, text}                       (S-D6)
//   fs_read_stamped {path} → {text, stamp}
//   fs_write_stamped       → {stamp} | {conflict}
//   search_in_files        → [{path, line, text}]   (line 0-based)
//   fs_change event        → {paths:[...]}   (+ `path`/`root` with S-D7)
//
// `mtime` is read as seconds or milliseconds (a value above 1e11 is ms), the
// same rule as the sessions data's `DirEntry`.
//
// Owner: W4-A (files data).

import 'package:flutter/foundation.dart';

import '../../../data/models.dart' show GitMark;
import 'paths.dart';

DateTime? _time(Object? v) {
  if (v is! num) return null;
  final ms = v > 1e11 ? v.toInt() : (v * 1000).toInt();
  return DateTime.fromMillisecondsSinceEpoch(ms);
}

int? _int(Object? v) => v is num ? v.toInt() : null;

/// One file or folder of a listed folder.
@immutable
class FsEntry {
  const FsEntry({required this.name, required this.path, required this.isDir, this.size, this.modified, this.items});

  /// One `list_dir` row; null when it lacks a name or path.
  static FsEntry? fromListDir(Object? j) {
    if (j is! Map || j['path'] is! String) return null;
    final path = j['path'] as String;
    final name = j['name'] is String && (j['name'] as String).isNotEmpty ? j['name'] as String : baseName(path);
    return FsEntry(
      name: name,
      path: path,
      isDir: j['is_dir'] == true || j['dir'] == true,
      size: _int(j['size']),
      modified: _time(j['mtime']),
      items: _int(j['items']),
    );
  }

  final String name;

  /// Absolute path on the computer.
  final String path;
  final bool isDir;

  /// Bytes (files; null when the computer does not say).
  final int? size;

  /// Last change (null when the computer does not say).
  final DateTime? modified;

  /// Entries inside a folder (null when unknown).
  final int? items;

  @override
  bool operator ==(Object other) =>
      other is FsEntry &&
      other.path == path &&
      other.name == name &&
      other.isDir == isDir &&
      other.size == size &&
      other.modified == modified &&
      other.items == items;

  @override
  int get hashCode => Object.hash(path, name, isDir, size, modified, items);

  @override
  String toString() => 'FsEntry($path${isDir ? '/' : ''})';
}

/// Folders first, then by name ignoring case (the desktop's tree order).
int compareEntries(FsEntry a, FsEntry b) =>
    a.isDir != b.isDir ? (a.isDir ? -1 : 1) : a.name.toLowerCase().compareTo(b.name.toLowerCase());

/// One folder level.
@immutable
class DirListing {
  const DirListing({required this.path, required this.entries, this.detailed = false, this.truncated = false});

  final String path;

  /// Sorted by [compareEntries].
  final List<FsEntry> entries;

  /// From `list_dir`: sizes, times and item counts are known. False = read
  /// from `list_dir_tree` (no size / time; item counts only when complete).
  final bool detailed;

  /// The tree fallback cut deeper levels (a huge folder).
  final bool truncated;
}

/// A node of `list_dir_tree`.
@immutable
class FsNode {
  const FsNode({required this.name, required this.path, required this.isDir, this.children});

  static FsNode? fromJson(Object? j, [int depth = 0]) {
    if (j is! Map || j['path'] is! String || depth > 128) return null;
    final path = j['path'] as String;
    final kids = j['children'];
    return FsNode(
      name: j['name'] is String ? j['name'] as String : baseName(path),
      path: path,
      isDir: j['is_dir'] == true,
      children: kids is List
          ? List.unmodifiable([
              for (final k in kids) ?FsNode.fromJson(k, depth + 1),
            ])
          : null,
    );
  }

  final String name;
  final String path;
  final bool isDir;

  /// A folder's entries; empty for a folder at the depth cut of a truncated tree.
  final List<FsNode>? children;
}

/// A whole project folder (`list_dir_tree`): for quick open, the T3 tree and
/// the fallback listing.
@immutable
class FileTree {
  const FileTree({required this.root, required this.nodes, this.truncated = false});

  /// Reads a `list_dir_tree` answer (an object, or a bare node list).
  factory FileTree.fromJson(String root, Object? result) {
    List<dynamic> raw = const [];
    var truncated = false;
    if (result is Map) {
      if (result['nodes'] is List) raw = result['nodes'] as List;
      truncated = result['truncated'] == true;
    } else if (result is List) {
      raw = result;
    }
    return FileTree(
      root: root,
      nodes: List.unmodifiable([for (final n in raw) ?FsNode.fromJson(n)]),
      truncated: truncated,
    );
  }

  final String root;
  final List<FsNode> nodes;
  final bool truncated;

  /// Every file (not folders), depth first in the tree's order.
  List<FsNode> get files {
    final out = <FsNode>[];
    void walk(List<FsNode> level) {
      for (final n in level) {
        if (n.isDir) {
          walk(n.children ?? const []);
        } else {
          out.add(n);
        }
      }
    }

    walk(nodes);
    return out;
  }

  /// The node at [path], or null.
  FsNode? find(String path) {
    final p = trimSep(path);
    FsNode? hit;
    void walk(List<FsNode> level) {
      for (final n in level) {
        if (hit != null) return;
        if (trimSep(n.path) == p) {
          hit = n;
          return;
        }
        if (n.isDir && isInside(p, n.path)) walk(n.children ?? const []);
      }
    }

    walk(nodes);
    return hit;
  }

  /// The top level as entries. A folder's item count is its children's when
  /// the tree is complete, or when it has children (a level is listed whole
  /// or not at all); null for an empty folder of a truncated tree.
  List<FsEntry> get topEntries => [
    for (final n in nodes)
      FsEntry(
        name: n.name,
        path: n.path,
        isDir: n.isDir,
        items: !n.isDir
            ? null
            : (!truncated || (n.children?.isNotEmpty ?? false))
            ? n.children?.length ?? 0
            : null,
      ),
  ]..sort(compareEntries);
}

/// A git mark (S-D6 `git status --porcelain`).
enum FileMark {
  modified('M'),
  untracked('U'),
  added('A'),
  deleted('D');

  const FileMark(this.letter);

  final String letter;

  static FileMark? parse(Object? v) => switch (v) {
    'M' || 'm' || 'R' || 'C' || 'T' => FileMark.modified,
    'U' || '?' || '??' => FileMark.untracked,
    'A' => FileMark.added,
    'D' => FileMark.deleted,
    _ => null,
  };

  /// The design's two marks (P7c / T3): M for a changed file, U for a new
  /// one. An added file shows U, a deleted one M.
  GitMark get gitMark => switch (this) {
    FileMark.modified || FileMark.deleted => GitMark.modified,
    FileMark.untracked || FileMark.added => GitMark.untracked,
  };
}

/// `git_status {root}`: the branch and the mark of every changed file.
@immutable
class GitStatus {
  const GitStatus({this.branch, this.marks = const {}, this.repo = true});

  /// Not a git work tree (or git failed): no marks, no branch.
  static const notRepo = GitStatus(repo: false);

  /// Reads an answer. File paths may be absolute or relative to the work
  /// tree (`top` when the desktop sends it, else [root]).
  factory GitStatus.fromJson(String root, Object? j) {
    if (j is! Map) return const GitStatus();
    final base = j['top'] is String && (j['top'] as String).isNotEmpty ? j['top'] as String : root;
    final marks = <String, FileMark>{};
    final files = j['files'];
    if (files is List) {
      for (final f in files) {
        if (f is! Map || f['path'] is! String) continue;
        final mark = FileMark.parse(f['mark']);
        if (mark == null) continue;
        final p = f['path'] as String;
        final abs = p.startsWith('/') || RegExp(r'^[A-Za-z]:[\\/]').hasMatch(p) ? p : joinPath(base, p);
        marks[trimSep(abs)] = mark;
      }
    }
    final b = j['branch'];
    return GitStatus(branch: b is String && b.isNotEmpty ? b : null, marks: Map.unmodifiable(marks));
  }

  final String? branch;

  /// Absolute path → mark.
  final Map<String, FileMark> marks;
  final bool repo;

  FileMark? markOf(String path) => marks[trimSep(path)];

  /// A changed file is inside [dir] (for a folder dot, if a screen wants one).
  bool hasChangesUnder(String dir) => marks.keys.any((p) => p != trimSep(dir) && isInside(p, dir));

  int get changed => marks.length;
}

/// `stat {path}` (S-D6).
@immutable
class FileStat {
  const FileStat({required this.size, required this.isDir, this.modified, this.text});

  static FileStat? fromJson(Object? j) {
    if (j is! Map) return null;
    return FileStat(
      size: _int(j['size']) ?? 0,
      isDir: j['dir'] == true || j['is_dir'] == true,
      modified: _time(j['mtime']),
      text: j['text'] is bool ? j['text'] as bool : null,
    );
  }

  final int size;
  final bool isDir;
  final DateTime? modified;

  /// Small UTF-8 text (null when the computer does not say).
  final bool? text;
}

/// A file's text and its version on the computer (null on an old desktop
/// without `fs_read_stamped`).
@immutable
class StampedText {
  const StampedText(this.text, this.stamp);

  final String text;
  final String? stamp;
}

/// What a `fs_write_stamped` did.
@immutable
sealed class WriteResult {
  const WriteResult();
}

/// Written; [stamp] is the new version (null on an old desktop).
final class WriteSaved extends WriteResult {
  const WriteSaved(this.stamp);

  final String? stamp;
}

/// Not written: the file changed on the computer since it was read; [theirs]
/// is its version now.
final class WriteConflict extends WriteResult {
  const WriteConflict(this.theirs);

  final String theirs;
}

/// One `search_in_files` hit.
@immutable
class SearchHit {
  const SearchHit({required this.path, required this.line, required this.text});

  static SearchHit? fromJson(Object? j) {
    if (j is! Map || j['path'] is! String) return null;
    return SearchHit(path: j['path'] as String, line: _int(j['line']) ?? 0, text: j['text'] is String ? j['text'] as String : '');
  }

  final String path;

  /// 0-based.
  final int line;
  final String text;

  /// 1-based, as shown.
  int get lineNumber => line + 1;
}

/// A picture read from the computer.
@immutable
class ImageData {
  const ImageData({required this.mime, required this.bytes});

  /// Decodes a `data:<mime>;base64,<data>` URL; null when it is not one.
  static ImageData? fromDataUrl(String url, Uint8List Function(String b64) decode) {
    final m = RegExp(r'^data:([^;,]*)(;base64)?,').firstMatch(url);
    if (m == null || m.group(2) == null) return null;
    return ImageData(mime: m.group(1)!.isEmpty ? 'application/octet-stream' : m.group(1)!, bytes: decode(url.substring(m.end)));
  }

  final String mime;
  final Uint8List bytes;
}

/// Files changed on the computer (`fs_change`), a burst at a time.
@immutable
class FsChange {
  const FsChange(this.paths, {this.root});

  final List<String> paths;

  /// The watched folder the change belongs to (S-D7), when the desktop says.
  final String? root;

  /// Whether a change touches [dir] or anything inside it.
  bool touches(String dir) => (root != null && isInside(root!, dir)) || paths.any((p) => isInside(p, dir));

  /// Whether a change is [path] itself or inside it (a folder that was
  /// removed takes its files along).
  bool hits(String path) => paths.any((p) => isInside(path, p));
}

/// Whether the editor may open a file (from `stat`, S-D6).
enum OpenCheck {
  /// Text that fits: open it.
  text,

  /// A picture: the viewer.
  image,

  /// A folder.
  folder,

  /// Bigger than [maxOpenTextBytes] (pictures: [maxImageBytes]).
  tooBig,

  /// Not text (binary).
  binary,

  /// The computer cannot say (no `stat`): open and let the read fail.
  unknown,
}

/// The biggest text file the phone opens by itself (the desktop's
/// `MAX_OPEN_TEXT`, 2 MiB). A screen may offer "open anyway".
const maxOpenTextBytes = 2 << 20;

/// The biggest picture the computer sends (`read_image_data_url`).
const maxImageBytes = 25 * 1024 * 1024;

/// The biggest file a device uploads or saves (the link carries 16 MiB as
/// base64 / JSON; `fileActions.ts` `UPLOAD_MAX`, `fs.ts` `SAVE_MAX`).
const maxUploadBytes = 10 * 1024 * 1024;

// ------------------------------------------------------------ formatting

/// `4.1 KB`, `0.9 KB`, `12.4 MB` (P7c meta; 1 KB = 1024 bytes).
String formatSize(int bytes) {
  if (bytes <= 0) return '0 KB';
  const k = 1024;
  if (bytes < k * k) {
    final v = bytes / k;
    return '${(v < 0.1 ? 0.1 : v).toStringAsFixed(1)} KB';
  }
  if (bytes < k * k * k) return '${(bytes / (k * k)).toStringAsFixed(1)} MB';
  return '${(bytes / (k * k * k)).toStringAsFixed(1)} GB';
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// `14:01` today, `Mon` earlier this week (weeks start on Monday),
/// `Dec 19` this year, `Dec 19, 2025` before.
String formatModified(DateTime t, DateTime now) {
  final lt = t.toLocal(), ln = now.toLocal();
  final day = DateTime(lt.year, lt.month, lt.day);
  final today = DateTime(ln.year, ln.month, ln.day);
  String two(int v) => v.toString().padLeft(2, '0');
  if (day == today) return '${two(lt.hour)}:${two(lt.minute)}';
  final weekStart = today.subtract(Duration(days: ln.weekday - 1));
  if (!day.isBefore(weekStart) && day.isBefore(today)) return _days[lt.weekday - 1];
  final md = '${_months[lt.month - 1]} ${lt.day}';
  return lt.year == ln.year ? md : '$md, ${lt.year}';
}

/// P7c's second line: `6 items` for a folder, `4.1 KB · 14:01` for a file;
/// null when nothing is known.
String? entryMeta(FsEntry e, DateTime now) {
  if (e.isDir) {
    final n = e.items;
    if (n == null) return null;
    return n == 1 ? '1 item' : '$n items';
  }
  final parts = [
    if (e.size != null) formatSize(e.size!),
    if (e.modified != null) formatModified(e.modified!, now),
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}
