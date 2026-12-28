// The last state of a computer's files and meters, kept on this device so
// they can still be looked at while the computer is offline: folder listings,
// git marks, meter readings. (Chats have their own store,
// data/sync/store.dart; session rows and folders are preferences.)
//
// A second file of the same kind ([OpenFilesStore]) has the text of
// the files open in the editor, and edits in them that are not saved.
//
//   items(computer, key, json, at, used, size, pinned)  PK (computer, key)
//
// One value may be [maxItem] characters; everything together [maxTotal]: the
// least recently used go first, never a pinned one (unsaved edits). A
// computer's items go when it is forgotten.
// Nothing here may break a screen: a write that fails is dropped, a read that
// fails is "nothing kept".

import 'dart:async';
import 'dart:convert';

import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../../app/di/di.dart';
import '../../features/housekeeping/limits.dart' show DiskLimits;
import '../db_space.dart';

/// A kept value and when the computer gave it.
class OfflineItem {
  const OfflineItem(this.value, this.at);

  /// JSON.
  final Object? value;
  final DateTime at;
}

/// Item keys.
abstract final class OfflineKeys {
  static String dir(String path) => 'dir:$path';
  static String git(String root) => 'git:$root';

  /// The names of all files of a project.
  static String index(String root) => 'index:$root';
  static String text(String path) => 'text:$path';

  /// Unsaved edits (pinned).
  static String edits(String path) => 'edits:$path';
  static const meters = 'meters';
}

abstract class OfflineStore {
  static const maxItem = 2 * 1024 * 1024;
  static const maxTotal = DiskLimits.offline;

  /// An open file: the editor saves up to 10 MB.
  static const maxOpenItem = 12 * 1024 * 1024;

  Future<OfflineItem?> get(String computer, String key);

  /// Keeps [value] (JSON) as of [at] (now). A [pinned] one stays until it is
  /// removed.
  Future<void> put(String computer, String key, Object? value, {DateTime? at, bool pinned = false});

  /// The keys of [computer]'s pinned items.
  Future<Set<String>> pinned(String computer);

  /// Bytes in use.
  Future<int> bytes();

  /// Removes the least recently used until at most [target] characters are
  /// left, and gives the room back to the device.
  Future<void> shrink([int? target]);

  Future<void> remove(String computer, String key);

  /// Drops everything of [computer].
  Future<void> forget(String computer);

  /// Drops everything of computers not in [computers].
  Future<void> keepOnly(Set<String> computers);

  Future<void> close();
}

/// Kept only while the app runs (tests, and when the file cannot be opened).
class MemoryOfflineStore implements OfflineStore {
  MemoryOfflineStore({this.maxItem = OfflineStore.maxItem});

  final int maxItem;
  final Set<(String, String)> _pinned = {};
  final Map<(String, String), (String, DateTime)> _items = {};

  @override
  Future<OfflineItem?> get(String computer, String key) async {
    final x = _items[(computer, key)];
    return x == null ? null : OfflineItem(jsonDecode(x.$1), x.$2);
  }

  @override
  Future<void> put(String computer, String key, Object? value, {DateTime? at, bool pinned = false}) async {
    final json = jsonEncode(value);
    if (json.length > maxItem) return remove(computer, key);
    _items[(computer, key)] = (json, at ?? DateTime.now());
    pinned ? _pinned.add((computer, key)) : _pinned.remove((computer, key));
  }

  @override
  Future<Set<String>> pinned(String computer) async => {
    for (final k in _pinned)
      if (k.$1 == computer && _items.containsKey(k)) k.$2,
  };

  @override
  Future<int> bytes() async => 0;

  @override
  Future<void> shrink([int? target]) async {}

  @override
  Future<void> remove(String computer, String key) async {
    _items.remove((computer, key));
    _pinned.remove((computer, key));
  }

  @override
  Future<void> forget(String computer) async => _items.removeWhere((k, _) => k.$1 == computer);

  @override
  Future<void> keepOnly(Set<String> computers) async => _items.removeWhere((k, _) => !computers.contains(k.$1));

  @override
  Future<void> close() async {}
}

class SqfliteOfflineStore implements OfflineStore {
  SqfliteOfflineStore._(this._db, this.maxTotal, this.maxItem);

  static const fileName = 'playdown_offline.db';
  static const openFilesName = 'playdown_open_files.db';

  /// The store of the files open in the editor.
  static Future<SqfliteOfflineStore> openFiles() async => open(
    path: '${(await getApplicationSupportDirectory()).path}/$openFilesName',
    maxTotal: DiskLimits.openFiles,
    maxItem: OfflineStore.maxOpenItem,
  );

  /// Without [factory] / [path]: sqflite in the app's support folder.
  static Future<SqfliteOfflineStore> open({
    DatabaseFactory? factory,
    String? path,
    int maxTotal = OfflineStore.maxTotal,
    int maxItem = OfflineStore.maxItem,
  }) async {
    final db = await (factory ?? databaseFactory).openDatabase(
      path ?? '${(await getApplicationSupportDirectory()).path}/$fileName',
      options: OpenDatabaseOptions(
        version: 2,
        onUpgrade: (db, from, _) async {
          if (from < 2) {
            await db.execute('ALTER TABLE items ADD COLUMN pinned INTEGER NOT NULL DEFAULT 0');
            // Every file ever opened: now only the open ones, in their own file.
            await db.execute("DELETE FROM items WHERE key LIKE 'text:%'");
          }
        },
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE items(computer TEXT NOT NULL, key TEXT NOT NULL, json TEXT NOT NULL, at INTEGER NOT NULL, '
            'used INTEGER NOT NULL, size INTEGER NOT NULL, pinned INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (computer, key))',
          );
          await db.execute('CREATE INDEX items_used ON items(used)');
        },
      ),
    );
    final s = SqfliteOfflineStore._(db, maxTotal, maxItem);
    final r = await db.rawQuery('SELECT IFNULL(SUM(size), 0) AS s, IFNULL(MAX(used), 0) AS u FROM items');
    s._total = r.first['s'] as int;
    s._use = r.first['u'] as int;
    return s;
  }

  final Database _db;
  final int maxTotal;
  final int maxItem;

  /// Characters kept (at least: a replaced item may be counted until [_trim]).
  int _total = 0;

  /// Order of use (a counter: the clock may jump).
  int _use = 0;
  bool _closed = false;

  Future<T?> _try<T>(Future<T> Function() f) async {
    if (_closed) return null;
    try {
      return await f();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<OfflineItem?> get(String computer, String key) => _try<OfflineItem?>(() async {
    // In pieces: Android reads a row through a 2 MB window.
    const piece = 256 * 1024;
    final head = await _db.rawQuery('SELECT at, size FROM items WHERE computer = ? AND key = ?', [computer, key]);
    if (head.isEmpty) return null;
    final size = head.first['size'] as int;
    final json = StringBuffer();
    for (var i = 0; i < size; i += piece) {
      final r = await _db.rawQuery('SELECT substr(json, ?, ?) AS p FROM items WHERE computer = ? AND key = ?', [
        i + 1,
        piece,
        computer,
        key,
      ]);
      if (r.isEmpty) return null;
      json.write(r.first['p'] as String);
    }
    await _db.rawUpdate('UPDATE items SET used = ? WHERE computer = ? AND key = ?', [++_use, computer, key]);
    return OfflineItem(jsonDecode(json.toString()), DateTime.fromMillisecondsSinceEpoch(head.first['at'] as int));
  });

  @override
  Future<void> put(String computer, String key, Object? value, {DateTime? at, bool pinned = false}) => _try(() async {
    final json = jsonEncode(value);
    if (json.length > maxItem) return remove(computer, key);
    final when = (at ?? DateTime.now()).millisecondsSinceEpoch;
    await _db.rawInsert('INSERT OR REPLACE INTO items(computer, key, json, at, used, size, pinned) VALUES (?, ?, ?, ?, ?, ?, ?)', [
      computer,
      key,
      json,
      when,
      ++_use,
      json.length,
      pinned ? 1 : 0,
    ]);
    _total += json.length;
    if (_total > maxTotal) await _trim(maxTotal);
  });

  @override
  Future<Set<String>> pinned(String computer) async =>
      await _try(() async {
        final rows = await _db.rawQuery('SELECT key FROM items WHERE computer = ? AND pinned = 1', [computer]);
        return {for (final r in rows) r['key'] as String};
      }) ??
      const {};

  @override
  Future<int> bytes() async => await _try(() => dbUsed(_db)) ?? 0;

  @override
  Future<void> shrink([int? target]) => _try(() async {
    await _trim(target ?? maxTotal);
    await dbShrink(_db);
  });

  Future<void> _trim(int target) async {
    final rows = await _db.rawQuery('SELECT computer, key, size, pinned FROM items ORDER BY pinned DESC, used DESC');
    var kept = 0;
    final b = _db.batch();
    for (final r in rows) {
      final size = r['size'] as int;
      if (r['pinned'] != 1 && kept + size > target) {
        b.rawDelete('DELETE FROM items WHERE computer = ? AND key = ?', [r['computer'], r['key']]);
      } else {
        kept += size;
      }
    }
    await b.commit(noResult: true);
    _total = kept;
  }

  @override
  Future<void> remove(String computer, String key) =>
      _try(() => _db.rawDelete('DELETE FROM items WHERE computer = ? AND key = ?', [computer, key]));

  @override
  Future<void> forget(String computer) => _try(() => _db.rawDelete('DELETE FROM items WHERE computer = ?', [computer]));

  @override
  Future<void> keepOnly(Set<String> computers) => _try(
    () => _db.rawDelete(
      'DELETE FROM items WHERE computer NOT IN (${List.filled(computers.length, '?').join(', ')})',
      computers.toList(),
    ),
  );

  @override
  Future<void> close() async {
    _closed = true;
    await _db.close();
  }
}

/// The text of files open in the editor, and unsaved edits in them.
class OpenFilesStore extends Held<OfflineStore> {
  const OpenFilesStore(super.it);
}

void registerDataOfflineStore(Deps deps) {
  // main.dart opens the file; without it, kept while the app runs.
  deps.lazy<OfflineStore>((deps) => MemoryOfflineStore());
  deps.lazy<OpenFilesStore>((deps) => OpenFilesStore(MemoryOfflineStore(maxItem: OfflineStore.maxOpenItem)));
}
