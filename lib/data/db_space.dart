// How much a SQLite file uses, and giving what was deleted back to the
// device: SQLite keeps the pages of deleted rows in the file unless the file
// is in an auto_vacuum mode. (Android's own SQLite makes new files in mode 1,
// which shrinks them by itself.)

import 'package:sqflite/sqflite.dart';

Future<int> _pragma(Database db, String name) async {
  final r = await db.rawQuery('PRAGMA $name');
  final v = r.isEmpty ? null : r.first.values.first;
  return v is int ? v : int.tryParse('$v') ?? 0;
}

/// Bytes in use, without pages that are free again.
Future<int> dbUsed(Database db) async =>
    (await _pragma(db, 'page_count') - await _pragma(db, 'freelist_count')) * await _pragma(db, 'page_size');

/// Gives free pages back. The first time on a file without auto_vacuum it is
/// written anew once.
Future<void> dbShrink(Database db) async {
  final mode = await _pragma(db, 'auto_vacuum');
  if (mode == 0) {
    await db.rawQuery('PRAGMA auto_vacuum = 2');
    await db.execute('VACUUM');
  } else if (mode == 2 && await _pragma(db, 'freelist_count') > 0) {
    await db.rawQuery('PRAGMA incremental_vacuum');
  }
}
