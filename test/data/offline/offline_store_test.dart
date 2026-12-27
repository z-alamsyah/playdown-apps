// What this device keeps of a computer's files and meters: kept across a
// restart, limited in size, gone with the computer.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/offline/offline_store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory dir;
  setUp(() {
    sqfliteFfiInit();
    dir = Directory.systemTemp.createTempSync('pd_offline_');
  });
  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<OfflineStore> sql({int maxTotal = OfflineStore.maxTotal}) => SqfliteOfflineStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: '${dir.path}/${SqfliteOfflineStore.fileName}',
    maxTotal: maxTotal,
  );
  final at = DateTime(2026, 12, 26, 14, 3);

  for (final (name, open) in [('memory', () async => MemoryOfflineStore() as OfflineStore), ('sqflite', () => sql())]) {
    test('$name: put, replace, remove, forget, keepOnly', () async {
      final s = await open();
      await s.put('A', 'dir:/w', {'x': 1}, at: at);
      expect((await s.get('A', 'dir:/w'))!.value, {'x': 1});
      expect((await s.get('A', 'dir:/w'))!.at, at);
      expect(await s.get('B', 'dir:/w'), isNull);
      await s.put('A', 'dir:/w', {'x': 2}, at: at);
      expect((await s.get('A', 'dir:/w'))!.value, {'x': 2});
      await s.remove('A', 'dir:/w');
      expect(await s.get('A', 'dir:/w'), isNull);

      for (final c in ['A', 'B', 'C']) {
        await s.put(c, 'meters', c);
      }
      await s.forget('A');
      expect(await s.get('A', 'meters'), isNull);
      await s.keepOnly({'C'});
      expect(await s.get('B', 'meters'), isNull);
      expect((await s.get('C', 'meters'))!.value, 'C');
      await s.keepOnly({});
      expect(await s.get('C', 'meters'), isNull);
      await s.close();
    });

    test('$name: a value over the limit is not kept, nor its older copy', () async {
      final s = await open();
      await s.put('A', 'text:/w/a', 'small');
      await s.put('A', 'text:/w/a', 'x' * (OfflineStore.maxItem + 1));
      expect(await s.get('A', 'text:/w/a'), isNull);
      await s.close();
    });
  }

  test('sqflite: pinned items stay when the rest goes; texts of an older version are dropped', () async {
    final s = await sql(maxTotal: 3000);
    await s.put('A', 'edits:/w/a', 'e' * 2500, pinned: true);
    for (var i = 0; i < 5; i++) {
      await s.put('A', 'text:/w/$i', 't' * 900);
    }
    expect(await s.get('A', 'edits:/w/a'), isNotNull);
    expect(await s.get('A', 'text:/w/0'), isNull);
    expect(await s.pinned('A'), {'edits:/w/a'});
    expect(await s.pinned('B'), isEmpty);
    await s.shrink(0);
    expect(await s.get('A', 'text:/w/4'), isNull);
    expect(await s.get('A', 'edits:/w/a'), isNotNull);
    await s.close();

    final old = await databaseFactoryFfiNoIsolate.openDatabase(
      '${dir.path}/old.db',
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE items(computer TEXT NOT NULL, key TEXT NOT NULL, json TEXT NOT NULL, at INTEGER NOT NULL, '
            'used INTEGER NOT NULL, size INTEGER NOT NULL, PRIMARY KEY (computer, key))',
          );
          for (final k in ['text:/w/a', 'dir:/w']) {
            await db.execute("INSERT INTO items VALUES ('A', '$k', '1', 0, 0, 1)");
          }
        },
      ),
    );
    await old.close();
    final now = await SqfliteOfflineStore.open(factory: databaseFactoryFfiNoIsolate, path: '${dir.path}/old.db');
    expect(await now.get('A', 'text:/w/a'), isNull);
    expect((await now.get('A', 'dir:/w'))!.value, 1);
    await now.close();
  });

  test('sqflite: survives a restart; a large text comes back whole', () async {
    final text = List.generate(90000, (i) => 'baris $i é 🙂').join('\n');
    final a = await sql();
    await a.put('A', 'text:/w/a', text, at: at);
    await a.close();
    final b = await sql();
    final x = await b.get('A', 'text:/w/a');
    expect(x!.value == text, isTrue);
    expect(x.at, at);
    await b.close();
  });

  test('sqflite: over the total, the least recently used go first', () async {
    final s = await sql(maxTotal: 1000);
    final v = 'x' * 398; // 400 with quotes
    await s.put('A', '1', v);
    await s.put('A', '2', v);
    await s.get('A', '1'); // used again
    await s.put('A', '3', v);
    expect(await s.get('A', '1'), isNotNull);
    expect(await s.get('A', '2'), isNull);
    expect(await s.get('A', '3'), isNotNull);
    await s.close();
  });
}
