// The editor's file calls on a computer, over the paired-app `rpc` op
// (FEATURE_MAP FILE-3):
//
//   fs_read_stamped    {path}                  → {text, stamp}
//   fs_write_stamped   {path, contents, expect} → {stamp} | {conflict}; expect null = force
//   git_head_content   {root, path}            → text of the file at HEAD
//   read_image_data_url {path}                 → "data:image/png;base64,…" (≤ 25 MB)
//   stat               {path}                  → {size, mtime, dir, text}   (S-D6, new)
//
// `stat` is new (S-D6): a desktop without it answers `not available
// remotely: stat`; the editor then opens without the size / binary guard
// (FILE-3 "no size guard before reading") and remembers not to ask again.
//
// Owner: W4-C (editor).

import 'dart:convert';
import 'dart:typed_data';

import 'editor_link.dart';
import 'editor_texts.dart';
import 'file_kind.dart';

/// A file's text and its version on the computer (time + size).
class StampedText {
  const StampedText(this.text, this.stamp);
  final String text;
  final String? stamp;
}

/// The answer to a save.
sealed class WriteResult {
  const WriteResult();
}

/// Written; [stamp] is the file's new version.
class WriteSaved extends WriteResult {
  const WriteSaved(this.stamp);
  final String? stamp;
}

/// Not written: the file changed on the computer since it was read.
class WriteConflict extends WriteResult {
  const WriteConflict(this.theirs);

  /// The version now on the computer.
  final String? theirs;
}

/// `stat` (S-D6).
class FileStat {
  const FileStat({required this.size, this.mtime, this.dir = false, this.text = true});

  factory FileStat.fromJson(Map<String, dynamic> j) => FileStat(
    size: (j['size'] as num?)?.toInt() ?? 0,
    mtime: (j['mtime'] as num?)?.toInt(),
    dir: j['dir'] == true,
    text: j['text'] != false,
  );

  final int size;
  final int? mtime;
  final bool dir;
  final bool text;
}

/// A file call that failed, with the text to show.
class EditorFileError implements Exception {
  const EditorFileError(this.text);
  final String text;

  @override
  String toString() => text;
}

/// Error texts from the computer, made readable where the raw text is an OS
/// message. The desktop's own texts ("outside the folders open in
/// Playdown", "not available remotely", "Playdown is not running", view-only)
/// are shown as they come.
String editorErrorText(Object e) {
  final raw = e is EditorFileError ? e.text : rpcErrorText(e);
  final low = raw.toLowerCase();
  if (low.contains('os error 2') || low.contains('no such file')) return EditorTexts.gone;
  if (low.contains('valid utf-8') || low.contains('invalid utf-8')) return EditorTexts.notText;
  return raw;
}

class EditorFiles {
  EditorFiles(this.link);

  final EditorLink link;

  /// Bigger files are not opened (with `stat`): the phone would choke on
  /// highlighting them, and the desktop search skips files over 1.5 MB too.
  static const maxOpenBytes = 2 * 1024 * 1024;

  /// The desktop refuses saves over this size from a device.
  static const maxSaveBytes = 10 * 1024 * 1024;

  /// The computer has no `stat` (older desktop): do not ask again.
  bool _noStat = false;
  bool get hasStat => !_noStat;

  Future<Object?> _rpc(String cmd, Map<String, dynamic> args) {
    if (!link.online) return Future.error(const EditorFileError(EditorTexts.offline));
    return link.rpc(cmd, args);
  }

  static bool _unsupported(Object e) {
    final t = rpcErrorText(e).toLowerCase();
    return t.contains('not available remotely') || t.contains('unknown command') || t.contains('not allowed');
  }

  /// `stat`, or null when the computer does not have it.
  Future<FileStat?> stat(String path) async {
    if (_noStat) return null;
    try {
      final r = await _rpc('stat', {'path': path});
      if (r is Map) return FileStat.fromJson(Map<String, dynamic>.from(r));
      return null;
    } catch (e) {
      if (_unsupported(e)) {
        _noStat = true;
        return null;
      }
      throw EditorFileError(editorErrorText(e));
    }
  }

  /// Checks the file can be opened as text (with `stat`), then reads it with
  /// its version.
  Future<StampedText> open(String path) async {
    final st = await stat(path);
    if (st != null) {
      if (st.dir) throw EditorFileError(EditorTexts.notText);
      if (!st.text) throw const EditorFileError(EditorTexts.notText);
      if (st.size > maxOpenBytes) throw EditorFileError(EditorTexts.tooLarge(formatSize(st.size)));
    }
    return read(path);
  }

  /// `fs_read_stamped`.
  Future<StampedText> read(String path) async {
    try {
      final r = await _rpc('fs_read_stamped', {'path': path});
      if (r is Map) {
        final text = r['text'];
        final stamp = r['stamp'];
        return StampedText(text is String ? text : '', stamp is String ? stamp : null);
      }
      if (r is String) return StampedText(r, null);
      throw const EditorFileError('unexpected answer');
    } on EditorFileError {
      rethrow;
    } catch (e) {
      throw EditorFileError(editorErrorText(e));
    }
  }

  /// `fs_write_stamped`: [expect] = the version read (null = overwrite).
  Future<WriteResult> write(String path, String contents, {String? expect}) async {
    if (contents.length > maxSaveBytes ~/ 3 && utf8.encode(contents).length > maxSaveBytes) {
      throw const EditorFileError(EditorTexts.tooBigToSave);
    }
    try {
      final r = await _rpc('fs_write_stamped', {'path': path, 'contents': contents, 'expect': expect});
      if (r is Map) {
        final conflict = r['conflict'];
        if (conflict != null) return WriteConflict(conflict is String ? conflict : null);
        final stamp = r['stamp'];
        return WriteSaved(stamp is String ? stamp : null);
      }
      return const WriteSaved(null);
    } on EditorFileError {
      rethrow;
    } catch (e) {
      throw EditorFileError(editorErrorText(e));
    }
  }

  /// The file at git HEAD, or null (not in a repository, new, untracked,
  /// outside [root], or offline).
  Future<String?> head(String root, String path) async {
    if (!link.online || !pathInside(path, root)) return null;
    try {
      final r = await link.rpc('git_head_content', {'root': root, 'path': path});
      return r is String ? r : null;
    } catch (_) {
      return null;
    }
  }

  /// A picture's bytes (`read_image_data_url`).
  Future<Uint8List> image(String path) async {
    try {
      final r = await _rpc('read_image_data_url', {'path': path});
      if (r is! String) throw const EditorFileError('unexpected answer');
      final comma = r.indexOf(',');
      return base64Decode(comma < 0 ? r : r.substring(comma + 1));
    } on EditorFileError {
      rethrow;
    } catch (e) {
      throw EditorFileError(editorErrorText(e));
    }
  }
}
