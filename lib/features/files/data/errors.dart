// Errors of the files data, with the text a screen shows for each (FILE-1:
// an error is shown as text, never as an empty list).
//
// The computer answers a refused or failed `rpc` with a plain message. The
// ones the app must tell apart (FEATURE_MAP FILE-1):
//
//   "this device is view-only"                 companion / desktop, a write
//   "outside the folders open in Playdown"     desktop, a view-only read
//   "not available remotely[: cmd]"            an op this computer lacks
//   "Playdown is not running"                  companion, desktop closed
//   "not available on this connection"         a /dev token link (no `dt`)
//   "request too large"                        companion, over 16 MiB
//
// plus the link's own ("not connected to the computer", "connection lost",
// "<cmd>: the computer did not answer") and the desktop's file messages
// (`A file with that name already exists`, `No such file or directory (os
// error 2)`, `stream did not contain valid UTF-8`, …).
//
// Owner: W4-A (files data).

import 'dart:async';

import '../../../data/link/link.dart' show LinkError;

enum FilesErrorKind {
  /// This device may only look.
  viewOnly,

  /// A view-only device asked about a path outside the open folders.
  outside,

  /// The computer has no such op (an older Playdown or companion).
  unsupported,

  /// The companion is up but Playdown is not running.
  playdownClosed,

  /// The link is a per-run token link (`/dev`): files need a paired app.
  wrongConnection,

  /// Not connected, or the connection dropped during the call.
  offline,

  /// The computer did not answer in time.
  timeout,

  /// Over a size limit (the link's 16 MiB, the 10 MB upload / save cap,
  /// the 25 MB picture cap).
  tooLarge,

  /// The name is taken.
  exists,

  /// The file or folder is not there (any more).
  notFound,

  /// The computer's OS refused access.
  denied,

  /// The path is not a folder.
  notADirectory,

  /// The file is not UTF-8 text.
  notText,

  /// A name with separators, `..` or control characters.
  invalidName,

  /// Anything else: [FilesError.text] is the computer's message.
  other,
}

/// A failed files call. [text] is what a screen shows; [raw] is the
/// computer's message (or the exception's text).
class FilesError implements Exception {
  const FilesError(this.kind, this.text, {this.raw = ''});

  final FilesErrorKind kind;
  final String text;
  final String raw;

  /// The computer lacks the op: the caller falls back.
  bool get unsupported => kind == FilesErrorKind.unsupported;

  /// Worth trying again later without changing anything (link trouble).
  bool get transient =>
      kind == FilesErrorKind.offline || kind == FilesErrorKind.timeout || kind == FilesErrorKind.playdownClosed;

  @override
  String toString() => text;
}

/// The texts shown for each kind (D-3: the Tauri app shows the computer's
/// message; these say the same in a sentence).
abstract final class FilesErrorTexts {
  static const viewOnly = 'This device is view-only.';
  static const outside = 'Outside the folders open in Playdown.';
  static const unsupported = 'Not available remotely: this needs a newer Playdown on the computer.';
  static const playdownClosed = 'Playdown is not running on the computer.';
  static const wrongConnection = 'Not available on this connection: pair this device to use files.';
  static const offline = 'Not connected to the computer.';
  static const timeout = 'The computer did not answer.';
  static const tooLarge = 'Too large to send over the connection.';
  static const notFound = 'Not found on this computer.';
  static const denied = 'Permission denied on the computer.';
  static const notText = 'This file is not text.';
}

bool _has(String m, String part) => m.contains(part);

/// [e] as a [FilesError] (a [FilesError] is returned as it is).
FilesError filesError(Object e) {
  if (e is FilesError) return e;
  if (e is TimeoutException) return const FilesError(FilesErrorKind.timeout, FilesErrorTexts.timeout, raw: 'timeout');
  final raw = e is LinkError ? e.message : '$e';
  return filesErrorFromMessage(raw);
}

/// The kind and text for a message from the computer or the link.
FilesError filesErrorFromMessage(String raw) {
  final m = raw.toLowerCase();
  FilesError k(FilesErrorKind kind, String text) => FilesError(kind, text, raw: raw);
  if (_has(m, 'view-only') || _has(m, 'view only')) return k(FilesErrorKind.viewOnly, FilesErrorTexts.viewOnly);
  if (_has(m, 'outside the folders')) return k(FilesErrorKind.outside, FilesErrorTexts.outside);
  if (_has(m, 'not available on this connection')) {
    return k(FilesErrorKind.wrongConnection, FilesErrorTexts.wrongConnection);
  }
  if (_has(m, 'not available remotely') || _has(m, 'unknown command') || _has(m, 'not allowed remotely')) {
    return k(FilesErrorKind.unsupported, FilesErrorTexts.unsupported);
  }
  if (_has(m, 'playdown is not running')) return k(FilesErrorKind.playdownClosed, FilesErrorTexts.playdownClosed);
  if (_has(m, 'not connected') || _has(m, 'connection lost') || _has(m, 'connection closed')) {
    return k(FilesErrorKind.offline, FilesErrorTexts.offline);
  }
  if (_has(m, 'did not answer')) return k(FilesErrorKind.timeout, FilesErrorTexts.timeout);
  if (_has(m, 'request too large')) return k(FilesErrorKind.tooLarge, FilesErrorTexts.tooLarge);
  if (_has(m, 'too large') || _has(m, 'over 10 mb') || _has(m, '>25 mb')) return k(FilesErrorKind.tooLarge, _sentence(raw));
  if (_has(m, 'already exists')) return k(FilesErrorKind.exists, _sentence(raw));
  if (_has(m, 'not a directory')) return k(FilesErrorKind.notADirectory, _sentence(raw));
  if (_has(m, 'os error 2') || _has(m, 'no such file') || _has(m, 'cannot find the') || _has(m, 'not found')) {
    return k(FilesErrorKind.notFound, FilesErrorTexts.notFound);
  }
  if (_has(m, 'os error 13') || _has(m, 'permission denied') || _has(m, 'operation not permitted') || _has(m, 'os error 1)')) {
    return k(FilesErrorKind.denied, FilesErrorTexts.denied);
  }
  if (_has(m, 'valid utf-8') || _has(m, 'invalid utf-8')) return k(FilesErrorKind.notText, FilesErrorTexts.notText);
  if (_has(m, 'not a file name')) return k(FilesErrorKind.invalidName, _sentence(raw));
  return k(FilesErrorKind.other, _sentence(raw.isEmpty ? 'failed' : raw));
}

/// The text a screen shows for [e].
String filesErrorText(Object e) => filesError(e).text;

/// `Couldn't <verb> <name>: <reason>` (the desktop's toast form, e.g.
/// "Couldn't save list.ts: Not connected to the computer.").
String couldNot(String verb, String name, Object e) {
  final t = filesError(e).text;
  return "Couldn't $verb $name: ${t.endsWith('.') ? t.substring(0, t.length - 1) : t}";
}

/// First letter up, a full stop at the end.
String _sentence(String s) {
  var t = s.trim();
  if (t.isEmpty) return t;
  t = t[0].toUpperCase() + t.substring(1);
  return RegExp(r'[.!?)]$').hasMatch(t) ? t : '$t.';
}
