// Photos and files picked for a message that is not sent yet: kept per chat,
// like its text (drafts.dart), while you look elsewhere and across restarts.
//
//   <support>/unsent_files/<chat>/index.json   [{name, mime, size, file}, …]
//                                /<n>          the bytes
//   <support>/unsent_files/picking             the chat a picker is open for:
//                                Android may end the app meanwhile, and what
//                                was picked is asked for on the next start
//
// They are never cleaned up by themselves (housekeeping leaves them alone):
// they go when the message is sent, when the chip's ✕ is tapped, and with the
// computer.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ChangeNotifier, compute;

import '../../app/di/di.dart';
import '../../data/sync/models.dart';

/// In memory only without a [folder] (tests, or no place to keep them). Tells
/// its listeners when the files of a chat change.
class UnsentFiles extends ChangeNotifier {
  UnsentFiles([this.folder]);

  static Directory placeIn(Directory support) => Directory('${support.path}/unsent_files');

  final Directory? folder;
  final Map<String, List<SendFile>> _have = {};
  final Map<String, Future<List<SendFile>>> _reading = {};
  final Set<String> _changed = {};
  String? _picking;
  Future<void> _queue = Future<void>.value();

  Directory _dir(String key) => Directory('${folder!.path}/${base64Url.encode(utf8.encode(key)).replaceAll('=', '')}');

  /// What is known already (from this run); null = [read] it.
  List<SendFile>? peek(String key) => folder == null ? _have[key] ?? const [] : _have[key];

  Future<List<SendFile>> read(String key) async {
    final have = peek(key);
    if (have != null) return have;
    return _reading[key] ??= _load(key).whenComplete(() {
      _reading.remove(key); // not returned: it would wait for itself
    });
  }

  Future<List<SendFile>> _load(String key) async {
    await _queue;
    var files = const <SendFile>[];
    try {
      final dir = _dir(key);
      if (await File('${dir.path}/index.json').exists()) files = await compute(_readAll, dir.path);
    } catch (_) {} // unreadable: as if there were none
    return _have[key] ??= files;
  }

  /// Keeps [files] for the chat [key] (none removes them).
  Future<void> write(String key, List<SendFile> files) {
    _have[key] = List.unmodifiable(files);
    notifyListeners();
    if (folder == null) return Future.value();
    _changed.add(key);
    return _queue = _queue.then((_) async {
      if (!_changed.remove(key)) return; // written with a later change
      final now = _have[key] ?? const <SendFile>[];
      try {
        final dir = _dir(key);
        if (now.isEmpty) {
          if (await dir.exists()) await dir.delete(recursive: true);
        } else {
          final path = dir.path;
          await compute(_writeAll, (path, now));
        }
      } catch (_) {} // still in memory
    });
  }

  /// No screen shows the chat: its bytes need not stay in memory.
  void forget(String key) {
    if (folder == null) return;
    unawaited(_queue.then((_) {
      if (!_changed.contains(key)) _have.remove(key);
    }));
  }

  /// A picker opens for [key] (null: it gave its answer).
  Future<void> picking(String? key) {
    _picking = key;
    if (folder == null) return Future.value();
    return _queue = _queue.then((_) async {
      final f = File('${folder!.path}/picking');
      try {
        if (_picking != null) {
          await f.create(recursive: true);
          await f.writeAsString(_picking!, flush: true);
        } else if (await f.exists()) {
          await f.delete();
        }
      } catch (_) {}
    });
  }

  /// Whether a picker was open for [key] when the last run ended. Said once.
  Future<bool> wasPicking(String key) async {
    if (folder == null || _picking != null) return false;
    try {
      final f = File('${folder!.path}/picking');
      if (!await f.exists() || await f.readAsString() != key || _picking != null) return false;
      await f.delete();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Removes what belongs to computers that are gone.
  Future<void> keepOnly(Set<String> computers) async {
    final all = folder;
    if (all == null || !await all.exists()) return;
    await for (final d in all.list()) {
      if (d is! Directory) continue;
      try {
        final name = d.path.split(Platform.pathSeparator).last;
        final key = utf8.decode(base64Url.decode(base64Url.normalize(name)));
        if (!computers.contains(key.split('\n').first)) await d.delete(recursive: true);
      } catch (_) {}
    }
  }

  /// Everything written so far is on disk.
  Future<void> settled() => _queue;
}

List<SendFile> _readAll(String dir) {
  final index = jsonDecode(File('$dir/index.json').readAsStringSync()) as List;
  return [
    for (final e in index)
      if (e is Map)
        () {
          final bytes = File('$dir/${e['file']}').readAsBytesSync();
          return SendFile(
            name: '${e['name']}',
            mime: '${e['mime']}',
            data: base64Encode(bytes),
            size: bytes.length,
            thumb: e['picture'] == true ? bytes : null,
          );
        }(),
  ];
}

void _writeAll((String, List<SendFile>) job) {
  final (path, files) = job;
  // Beside the old ones, so a half-written set is never read.
  final next = Directory('$path.new');
  if (next.existsSync()) next.deleteSync(recursive: true);
  next.createSync(recursive: true);
  final index = <Object>[];
  for (final (i, f) in files.indexed) {
    final Uint8List bytes = f.thumb ?? base64Decode(f.data);
    File('${next.path}/$i').writeAsBytesSync(bytes);
    index.add({'name': f.name, 'mime': f.mime, 'file': '$i', 'picture': f.thumb != null});
  }
  File('${next.path}/index.json').writeAsStringSync(jsonEncode(index), flush: true);
  final dir = Directory(path);
  if (dir.existsSync()) dir.deleteSync(recursive: true);
  next.renameSync(path);
}

void registerComposerUnsentFiles(Deps deps) {
  // main.dart overrides it with one that keeps them on the device.
  deps.lazy<UnsentFiles>((deps) {
    final files = UnsentFiles();
    deps.onClose(files.dispose);
    return files;
  });
}
