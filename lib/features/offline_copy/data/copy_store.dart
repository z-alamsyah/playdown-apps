// Projects kept on this device to read without a connection: what is in them
// (a small database) and the files themselves, as they are on the computer.
//
//   copies(id, computer, root, synced, skipped)
//   files(copy, dir, name, size, changed, file)   PK (copy, dir, name)
//
// [dir] is relative to the project ('' = its top). A file lies in
// `<copy id>/<file>`, a number: names of the computer never become names
// here. A new version of a file gets a new number, so what is being read is
// never half written.
//
// On Android all of it is in the folder that system backups leave out.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

/// A version of a file: when it was written (ns) and its size, as the
/// computer's own stamps have it.
String stampOf(int changed, int size) => '$changed-$size';

@immutable
class CopyRow {
  const CopyRow({
    required this.id,
    required this.computer,
    required this.root,
    this.synced,
    this.skipped = 0,
    this.files = 0,
    this.bytes = 0,
  });

  final int id;
  final String computer;
  final String root;

  /// When everything was last the same as on the computer; null = never yet.
  final DateTime? synced;

  /// Files the computer could not give.
  final int skipped;
  final int files;
  final int bytes;
}

@immutable
class CopyFile {
  const CopyFile({required this.rel, required this.size, required this.changed, this.file = 0});

  /// Relative to the project, with `/`.
  final String rel;
  final int size;
  final int changed;

  /// Its number on this device; 0 = not here.
  final int file;

  String get stamp => stampOf(changed, size);
}

/// A file read from a copy.
@immutable
class KeptFile {
  const KeptFile({required this.file, required this.size, required this.stamp, required this.at});

  final File file;
  final int size;
  final String stamp;

  /// When the copy was last the same as on the computer.
  final DateTime at;

  /// Its text; null when it is not text.
  Future<String?> text() async {
    try {
      return utf8.decode(await file.readAsBytes());
    } on FormatException {
      return null;
    }
  }
}

/// A folder of a copy.
@immutable
class KeptFolder {
  const KeptFolder({required this.folders, required this.files, this.at});

  /// Names.
  final List<String> folders;
  final List<CopyFile> files;

  /// Null while the first copy is still on its way.
  final DateTime? at;
}

String _dirOf(String rel) {
  final i = rel.lastIndexOf('/');
  return i < 0 ? '' : rel.substring(0, i);
}

String _join(String dir, String name) => dir.isEmpty ? name : '$dir/$name';

/// [path] inside [root], relative; null when it is not in it.
String? _inside(String root, String path) {
  if (path == root) return '';
  final top = root.endsWith('/') ? root : '$root/';
  return path.startsWith(top) ? path.substring(top.length) : null;
}

/// Without a `/` at the end.
String cleanRoot(String p) => p.length > 1 && p.endsWith('/') ? cleanRoot(p.substring(0, p.length - 1)) : p;

class CopyStore {
  CopyStore._(this._db, this.folder);

  static const folderName = 'offline_copies';

  /// The app's own folder is [support]; Android's folder without backups is
  /// beside it.
  static Directory placeIn(Directory support) =>
      Directory(Platform.isAndroid ? '${support.parent.path}/no_backup/$folderName' : '${support.path}/$folderName');

  static Future<CopyStore> open(Directory folder, {DatabaseFactory? factory}) async {
    await folder.create(recursive: true);
    final db = await (factory ?? databaseFactory).openDatabase(
      '${folder.path}/copies.db',
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE copies(id INTEGER PRIMARY KEY AUTOINCREMENT, computer TEXT NOT NULL, root TEXT NOT NULL, '
            'synced INTEGER, skipped INTEGER NOT NULL DEFAULT 0, UNIQUE(computer, root))',
          );
          await db.execute(
            'CREATE TABLE files(copy INTEGER NOT NULL, dir TEXT NOT NULL, name TEXT NOT NULL, size INTEGER NOT NULL, '
            'changed INTEGER NOT NULL, file INTEGER NOT NULL, PRIMARY KEY(copy, dir, name)) WITHOUT ROWID',
          );
        },
      ),
    );
    final s = CopyStore._(db, folder);
    final r = await db.rawQuery('SELECT IFNULL(MAX(file), 0) AS n FROM files');
    s._last = r.first['n'] as int;
    return s;
  }

  final Database _db;
  final Directory folder;
  int _last = 0;

  // ---- the copies ----

  Future<List<CopyRow>> all() async {
    final rows = await _db.rawQuery(
      'SELECT c.*, COUNT(f.name) AS n, IFNULL(SUM(f.size), 0) AS b FROM copies c '
      'LEFT JOIN files f ON f.copy = c.id GROUP BY c.id ORDER BY c.id',
    );
    return [
      for (final r in rows)
        CopyRow(
          id: r['id'] as int,
          computer: r['computer'] as String,
          root: r['root'] as String,
          synced: _time(r['synced']),
          skipped: r['skipped'] as int,
          files: r['n'] as int,
          bytes: r['b'] as int,
        ),
    ];
  }

  static DateTime? _time(Object? v) => v is int ? DateTime.fromMillisecondsSinceEpoch(v) : null;

  Future<int> add(String computer, String root) async {
    await _db.rawInsert('INSERT OR IGNORE INTO copies(computer, root) VALUES (?, ?)', [computer, cleanRoot(root)]);
    final r = await _db.rawQuery('SELECT id FROM copies WHERE computer = ? AND root = ?', [computer, cleanRoot(root)]);
    return r.first['id'] as int;
  }

  Future<void> remove(int id) async {
    await _db.transaction((t) async {
      await t.rawDelete('DELETE FROM files WHERE copy = ?', [id]);
      await t.rawDelete('DELETE FROM copies WHERE id = ?', [id]);
    });
    await _delete(_folderOf(id));
  }

  /// Drops the copies of computers not in [computers].
  Future<void> keepOnly(Set<String> computers) async {
    for (final c in await all()) {
      if (!computers.contains(c.computer)) await remove(c.id);
    }
  }

  Future<void> setSynced(int id, DateTime at, {int skipped = 0}) => _db.rawUpdate(
    'UPDATE copies SET synced = ?, skipped = ? WHERE id = ?',
    [at.millisecondsSinceEpoch, skipped, id],
  );

  // ---- writing ----

  Directory _folderOf(int id) => Directory('${folder.path}/$id');
  File fileOf(int id, int file) => File('${folder.path}/$id/$file');

  /// A new number for a file that is on its way, and its folder.
  Future<int> newFile(int id) async {
    final n = ++_last;
    await _folderOf(id).create(recursive: true);
    return n;
  }

  /// Everything in copy [id] by its relative path.
  Future<Map<String, CopyFile>> filesOf(int id) async {
    // In pages: a big project at once would hold up the screen.
    const page = 1000;
    final out = <String, CopyFile>{};
    var dir = '', name = '';
    while (true) {
      final rows = await _db.rawQuery(
        'SELECT dir, name, size, changed, file FROM files WHERE copy = ? AND dir >= ? AND (dir > ? OR name > ?) '
        'ORDER BY dir, name LIMIT $page',
        [id, dir, dir, name],
      );
      for (final r in rows) {
        final f = _file(r);
        out[f.rel] = f;
      }
      if (rows.length < page) return out;
      dir = rows.last['dir'] as String;
      name = rows.last['name'] as String;
    }
  }

  static CopyFile _file(Map<String, Object?> r) => CopyFile(
    rel: _join(r['dir'] as String, r['name'] as String),
    size: r['size'] as int,
    changed: r['changed'] as int,
    file: r['file'] as int,
  );

  /// [got] are here now, [gone] no longer on the computer. The files they
  /// were before go. Nothing when the copy was removed meanwhile.
  Future<void> change(int id, {Iterable<CopyFile> got = const [], Iterable<String> gone = const []}) async {
    final old = <int>[];
    final there = await _db.transaction((t) async {
      if ((await t.rawQuery('SELECT 1 FROM copies WHERE id = ?', [id])).isEmpty) return false;
      Future<void> was(String dir, String name) async {
        final r = await t.rawQuery('SELECT file FROM files WHERE copy = ? AND dir = ? AND name = ?', [id, dir, name]);
        if (r.isNotEmpty) old.add(r.first['file'] as int);
      }

      for (final f in got) {
        final dir = _dirOf(f.rel), name = f.rel.substring(dir.isEmpty ? 0 : dir.length + 1);
        await was(dir, name);
        await t.rawInsert('INSERT OR REPLACE INTO files(copy, dir, name, size, changed, file) VALUES (?, ?, ?, ?, ?, ?)', [
          id,
          dir,
          name,
          f.size,
          f.changed,
          f.file,
        ]);
      }
      for (final rel in gone) {
        final dir = _dirOf(rel), name = rel.substring(dir.isEmpty ? 0 : dir.length + 1);
        await was(dir, name);
        await t.rawDelete('DELETE FROM files WHERE copy = ? AND dir = ? AND name = ?', [id, dir, name]);
      }
      return true;
    });
    if (!there) return;
    for (final n in old) {
      await _delete(fileOf(id, n));
    }
  }

  /// Removes files of copy [id] that are in no list: the app ended while they
  /// were on their way.
  Future<void> tidy(int id) async {
    final keep = {for (final f in (await filesOf(id)).values) '${f.file}'};
    try {
      await for (final e in _folderOf(id).list(followLinks: false)) {
        if (!keep.contains(e.path.split(Platform.pathSeparator).last)) await _delete(e);
      }
    } on FileSystemException catch (_) {} // no folder yet
  }

  /// Removes the folders of copies that are none of [ids].
  Future<void> tidyFolders(Set<int> ids) async {
    try {
      await for (final e in folder.list(followLinks: false)) {
        final id = int.tryParse(e.path.split(Platform.pathSeparator).last);
        if (id != null && !ids.contains(id)) await _delete(e);
      }
    } on FileSystemException catch (_) {}
  }

  static Future<void> _delete(FileSystemEntity e) async {
    try {
      await e.delete(recursive: true);
    } on FileSystemException catch (_) {} // gone already
  }

  // ---- reading ----

  /// The copy [path] lies in (the innermost), and where in it.
  Future<({int id, String rel, DateTime? at})?> _find(String computer, String path) async {
    final p = cleanRoot(path);
    final rows = await _db.rawQuery('SELECT id, root, synced FROM copies WHERE computer = ?', [computer]);
    ({int id, String rel, DateTime? at})? best;
    for (final r in rows) {
      final rel = _inside(r['root'] as String, p);
      if (rel != null && (best == null || rel.length < best.rel.length)) {
        best = (id: r['id'] as int, rel: rel, at: _time(r['synced']));
      }
    }
    return best;
  }

  /// Folder [path] of a computer; null when no copy has it.
  Future<KeptFolder?> folderAt(String computer, String path) async {
    try {
      final c = await _find(computer, path);
      if (c == null) return null;
      final files = await _db.rawQuery('SELECT dir, name, size, changed, file FROM files WHERE copy = ? AND dir = ?', [c.id, c.rel]);
      // '0' comes right after '/': everything below the folder.
      final below = c.rel.isEmpty
          ? await _db.rawQuery("SELECT DISTINCT dir FROM files WHERE copy = ? AND dir > ''", [c.id])
          : await _db.rawQuery('SELECT DISTINCT dir FROM files WHERE copy = ? AND dir > ? AND dir < ?', [
              c.id,
              '${c.rel}/',
              '${c.rel}0',
            ]);
      final skip = c.rel.isEmpty ? 0 : c.rel.length + 1;
      final folders = {for (final r in below) (r['dir'] as String).substring(skip).split('/').first};
      if (files.isEmpty && folders.isEmpty && c.rel.isNotEmpty) return null;
      if (files.isEmpty && folders.isEmpty && c.at == null) return null;
      return KeptFolder(folders: folders.toList(), files: [for (final r in files) _file(r)], at: c.at);
    } catch (_) {
      return null;
    }
  }

  /// File [path] of a computer; null when no copy has it.
  Future<KeptFile?> fileAt(String computer, String path) async {
    try {
      final c = await _find(computer, path);
      if (c == null || c.rel.isEmpty) return null;
      final dir = _dirOf(c.rel);
      final r = await _db.rawQuery('SELECT dir, name, size, changed, file FROM files WHERE copy = ? AND dir = ? AND name = ?', [
        c.id,
        dir,
        c.rel.substring(dir.isEmpty ? 0 : dir.length + 1),
      ]);
      if (r.isEmpty) return null;
      final f = _file(r.first);
      final on = fileOf(c.id, f.file);
      if (!await on.exists()) return null;
      return KeptFile(file: on, size: f.size, stamp: f.stamp, at: c.at ?? DateTime.now());
    } catch (_) {
      return null;
    }
  }

  /// The full paths of all files kept under [path]; null when no copy has it.
  Future<List<String>?> pathsUnder(String computer, String path) async {
    try {
      final c = await _find(computer, path);
      if (c == null) return null;
      final top = c.rel.isEmpty ? '' : '${c.rel}/';
      final base = cleanRoot(path);
      return [
        for (final rel in (await filesOf(c.id)).keys)
          if (rel.startsWith(top)) '$base/${rel.substring(top.length)}',
      ]..sort();
    } catch (_) {
      return null;
    }
  }

  Future<void> close() => _db.close();
}

/// main.dart opens it; null = this build keeps no copies (mock mode, tests),
/// and nothing of them shows.
final copyStoreProvider = Provider<CopyStore?>((ref) => null);
