// Drafts (CHAT-4): own table, survive a reopen (= an app restart), cleared
// when empty, old ones dropped.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/sync/chat_sync.dart' show ChatRef;
import 'package:playdown_mobile/features/composer/drafts.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('draftKey separates computers and chats', () {
    expect(draftKey(const ChatRef('pc', 'c1')), isNot(draftKey(const ChatRef('pc2', 'c1'))));
    expect(draftKey(const ChatRef('pc', 'c1')), isNot(draftKey(const ChatRef('pc', 'c2'))));
  });

  test('memory store: write, read, blank removes', () async {
    final s = MemoryDraftStore();
    expect(s.read('k'), isNull);
    await s.write('k', 'hello');
    expect(s.read('k'), 'hello');
    await s.write('k', '   ');
    expect(s.read('k'), isNull);
    await s.write('k', 'again');
    await s.clear('k');
    expect(s.read('k'), isNull);
  });

  test('memory store keeps at most maxDrafts, dropping the oldest', () async {
    var t = DateTime(2026, 12, 25);
    final s = MemoryDraftStore(now: () => t = t.add(const Duration(seconds: 1)));
    for (var i = 0; i < DraftStore.maxDrafts + 3; i++) {
      await s.write('k$i', 'text $i');
    }
    expect(s.read('k0'), isNull);
    expect(s.read('k2'), isNull);
    expect(s.read('k3'), 'text 3');
    expect(s.read('k${DraftStore.maxDrafts + 2}'), isNotNull);
  });

  group('sqflite', () {
    late Directory dir;
    late String path;
    setUp(() {
      sqfliteFfiInit();
      dir = Directory.systemTemp.createTempSync('pd_drafts_');
      path = '${dir.path}/${SqfliteDraftStore.fileName}';
    });
    tearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('a draft survives closing and reopening the store (app restart)', () async {
      final a = await SqfliteDraftStore.open(factory: databaseFactoryFfiNoIsolate, path: path);
      await a.write('pc\nc1', 'half a thought');
      await a.write('pc\nc2', 'other chat');
      await a.write('pc\nc2', '');
      await a.close();

      final b = await SqfliteDraftStore.open(factory: databaseFactoryFfiNoIsolate, path: path);
      expect(b.read('pc\nc1'), 'half a thought');
      expect(b.read('pc\nc2'), isNull);
      await b.close();
    });

    test('drafts older than 30 days are dropped on open', () async {
      var now = DateTime(2026, 11, 1);
      final a = await SqfliteDraftStore.open(factory: databaseFactoryFfiNoIsolate, path: path, now: () => now);
      await a.write('old', 'from November');
      now = DateTime(2026, 12, 20);
      await a.write('new', 'from December');
      await a.close();

      final b = await SqfliteDraftStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: path,
        now: () => DateTime(2026, 12, 25),
      );
      expect(b.read('old'), isNull);
      expect(b.read('new'), 'from December');
      await b.close();
    });
  });
}
