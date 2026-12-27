// Files outside the databases: copies the photo / file pickers leave in the
// cache folder, and how much the browser keeps.

import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Bytes of [f] (a file or a whole folder); 0 when it is not there.
Future<int> bytesOf(FileSystemEntity f) async {
  try {
    if (f is File) return await f.exists() ? await f.length() : 0;
    if (f is! Directory || !await f.exists()) return 0;
  } catch (_) {
    return 0;
  }
  var n = 0;
  try {
    await for (final e in f.list(recursive: true, followLinks: false)) {
      if (e is! File) continue;
      try {
        n += await e.length();
      } catch (_) {} // gone meanwhile
    }
  } catch (_) {}
  return n;
}

/// The pickers' copies in the app's cache folder. Picked bytes are read at
/// once, so a copy is only needed until then.
class PickerCopies {
  PickerCopies(this.cache);

  final Directory cache;

  /// `file_picker/…`, `<uuid>/<name>` (gallery), and at the top `scaled_…`
  /// and `<uuid>….jpg` (shrunk, camera).
  static final _uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}', caseSensitive: false);

  static bool isCopy(FileSystemEntity e) {
    final name = e.path.split(Platform.pathSeparator).last;
    return name == 'file_picker' || name.startsWith('scaled_') || _uuid.hasMatch(name);
  }

  Future<List<FileSystemEntity>> _all() async {
    try {
      return [
        await for (final e in cache.list(followLinks: false))
          if (isCopy(e))
            // One folder for every pick: each copy in it is on its own.
            if (e is Directory && e.path.endsWith('file_picker')) ...await e.list(followLinks: false).toList() else e,
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<int> bytes() async {
    var n = 0;
    for (final e in await _all()) {
      n += await bytesOf(e);
    }
    return n;
  }

  Future<Set<String>> paths() async => {for (final e in await _all()) e.path};

  /// Deletes them, or only those at least [age] old, or not in [except]: a
  /// page may still be uploading a file it was given.
  Future<int> clean({Duration age = Duration.zero, Set<String> except = const {}}) async {
    final before = DateTime.now().subtract(age);
    var freed = 0;
    for (final e in await _all()) {
      try {
        if (except.contains(e.path)) continue;
        if (age > Duration.zero && (await e.stat()).modified.isAfter(before)) continue;
        final n = await bytesOf(e);
        await e.delete(recursive: true);
        freed += n;
      } catch (_) {}
    }
    return freed;
  }
}

/// The pickers' copies on this device; null where there is no cache folder.
Future<PickerCopies?> pickerCopies() async {
  try {
    return PickerCopies(await getTemporaryDirectory());
  } catch (_) {
    return null;
  }
}
