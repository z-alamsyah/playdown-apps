// What the file browser (P7c, tablet Files panel) needs from a computer:
// list a folder, git marks + branch, the write actions of FILE-2, and a
// folder watch. W4-B owns this narrow port so the browser can be built and
// tested while W4-A's `FilesRepo` is written beside it; the integrator either
// keeps [LinkFilesPort] (link_files_port.dart, straight over `PdLink.rpc`) or
// adapts `FilesRepo` to this interface (see docs/wave4/units/W4-B.md).
//
// Wire formats (FEATURE_MAP section 2.5 / 3):
//   list_dir {path} → [{name, path, is_dir, size, mtime, items?}]   (S-D6)
//   list_dir_tree {path} → {nodes:[{name, path, is_dir, children?}], truncated}
//   git_status {root} → {branch, files:[{path, mark:"M"|"U"|"A"|"D"}]} (S-D6)
//   create_file {path} · create_dir {path} · rename_path {from, to} ·
//   delete_path {path} · import_file {dir, name, dataBase64} → final path ·
//   is_dir {path} · fs_watch {path} / fs_unwatch {path} → ev fs_change {paths}
//
// Owner: W4-B (file browser).

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../data/models.dart' show GitMark;

/// One entry of a folder listing.
@immutable
class BrowserEntry {
  const BrowserEntry({
    required this.name,
    required this.path,
    required this.isDir,
    this.size,
    this.modified,
    this.items,
  });

  final String name;

  /// Absolute path on the computer.
  final String path;
  final bool isDir;

  /// Bytes (files), when the computer says (`list_dir`, S-D6).
  final int? size;

  /// Last change, when the computer says.
  final DateTime? modified;

  /// Entries inside a folder: `list_dir.items`, or the `list_dir_tree`
  /// children count when that answer was not truncated.
  final int? items;

  @override
  bool operator ==(Object other) =>
      other is BrowserEntry &&
      other.name == name &&
      other.path == path &&
      other.isDir == isDir &&
      other.size == size &&
      other.modified == modified &&
      other.items == items;

  @override
  int get hashCode => Object.hash(name, path, isDir, size, modified, items);

  @override
  String toString() => 'BrowserEntry($path${isDir ? '/' : ''})';
}

/// A folder listing.
@immutable
class BrowserListing {
  const BrowserListing(this.entries, {this.truncated = false});

  /// Folders first, then files; each by name, case-insensitive.
  final List<BrowserEntry> entries;

  /// The computer listed only part of the folder (`list_dir_tree` cap).
  final bool truncated;
}

/// `git_status` of a project (S-D6): the branch and a mark per changed file.
@immutable
class GitSnapshot {
  const GitSnapshot({this.branch, this.marks = const {}});

  final String? branch;

  /// Absolute path → mark. Only files that show a letter (M, U); deleted
  /// files are not listed by the folder anyway.
  final Map<String, GitMark> marks;
}

/// Why a file action or listing failed; [text] is shown as is.
class BrowserError implements Exception {
  const BrowserError(this.code, this.text);

  static const offline = BrowserError('offline', 'Not connected to the computer.');
  static const readonly = BrowserError('readonly', 'This device can only look at files on this computer.');

  /// 'offline' | 'readonly' | 'unsupported' | 'conflict' | 'failed'.
  final String code;
  final String text;

  @override
  String toString() => text;
}

/// A folder watch held by one screen. [changes] carries the changed paths
/// (an empty list = "anything may have changed", e.g. after a reconnect).
abstract class FilesWatch {
  Stream<List<String>> get changes;

  /// Stops this watch (the computer keeps the folder while another holds it).
  void close();
}

/// The file browser's view of one computer.
abstract class FilesPort {
  /// Connected to the computer now.
  bool get online;

  /// This device may only look (no write actions offered).
  bool get viewOnly;

  /// Fires when [online] or [viewOnly] may have changed.
  Stream<void> get statusChanges;

  /// The entries of folder [dir] (absolute). Throws [BrowserError].
  Future<BrowserListing> list(String dir);

  /// Git marks + branch of project [root]; null when the computer cannot say
  /// (older desktop, not a repository). Never throws.
  Future<GitSnapshot?> gitStatus(String root);

  /// The branch of the open window whose folder is [root] (S-D2), when known.
  String? branchOf(String root);

  /// Throws [BrowserError] (false when the computer says it is not a folder).
  Future<bool> isDir(String path);

  /// Creates an empty file (and its missing parent folders).
  Future<void> createFile(String path);
  Future<void> createDir(String path);

  /// Renames or moves; the computer refuses to overwrite.
  Future<void> rename(String from, String to);

  /// Moves to the computer's Trash.
  Future<void> trash(String path);

  /// Copies [bytes] into [dir] as [name] (" (n)" added when taken). The
  /// final path. Callers check the 10 MB cap first.
  Future<String> importFile(String dir, String name, Uint8List bytes);

  /// Watches folder [path] (recursive on the computer). Re-sent after a reconnect.
  FilesWatch watch(String path);
}
