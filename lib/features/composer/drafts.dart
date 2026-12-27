// Drafts (CHAT-4): the text typed in each chat, kept while you look elsewhere
// and across app restarts (Tauri lib.ts `drafts`, which only lived in memory).
//
// Own table in its own SQLite file (playdown_drafts.db):
//   drafts(k TEXT PRIMARY KEY, text TEXT NOT NULL, at INTEGER NOT NULL)
// k = computer id + "\n" + the desktop's row id of the chat. Every draft is
// loaded when the store opens (drafts are few), so reads are synchronous and a
// composer fills its field in its first frame. Writes reach the file in order.
// Drafts older than [DraftStore.maxAge] are dropped when the store opens, and
// at most [DraftStore.maxDrafts] are kept.
//
// Owner: W3-B (composer). main.dart overrides draftStoreProvider with the
// opened SqfliteDraftStore; tests and goldens get a fresh memory store.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../../data/sync/chat_sync.dart' show ChatRef;

/// The draft key of a chat.
String draftKey(ChatRef chat) => '${chat.computer}\n${chat.rowId}';

abstract class DraftStore {
  static const maxAge = Duration(days: 30);
  static const maxDrafts = 200;

  /// The kept text, or null.
  String? read(String key);

  /// Keeps [text] ('' or blank removes the draft).
  Future<void> write(String key, String text);

  Future<void> clear(String key) => write(key, '');

  Future<void> close();
}

abstract class _MemoryBacked extends DraftStore {
  _MemoryBacked(this._texts, this._at, this._now);

  final Map<String, String> _texts;
  final Map<String, int> _at;
  final DateTime Function() _now;
  Future<void> _queue = Future<void>.value();

  @override
  String? read(String key) => _texts[key];

  @override
  Future<void> write(String key, String text) {
    if (text.trim().isEmpty) {
      if (_texts.remove(key) == null) return _queue;
      _at.remove(key);
      return _enqueue(() => _delete(key));
    }
    if (_texts[key] == text) return _queue;
    final at = _now().millisecondsSinceEpoch;
    _texts[key] = text;
    _at[key] = at;
    final drop = <String>[];
    if (_texts.length > DraftStore.maxDrafts) {
      final oldest = _at.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
      for (final e in oldest.take(_texts.length - DraftStore.maxDrafts)) {
        drop.add(e.key);
      }
      for (final k in drop) {
        _texts.remove(k);
        _at.remove(k);
      }
    }
    return _enqueue(() async {
      await _persist(key, text, at);
      for (final k in drop) {
        await _delete(k);
      }
    });
  }

  Future<void> _enqueue(Future<void> Function() job) {
    final next = _queue.then((_) => job()).catchError((Object _) {});
    _queue = next;
    return next;
  }

  @override
  Future<void> close() async {
    await _queue;
    await _closeBacking();
  }

  Future<void> _persist(String key, String text, int at);
  Future<void> _delete(String key);
  Future<void> _closeBacking();
}

/// Drafts in memory only (tests, goldens, and the fallback when the file
/// cannot be opened).
class MemoryDraftStore extends _MemoryBacked {
  MemoryDraftStore({Map<String, String> initial = const {}, DateTime Function()? now})
    : super(Map.of(initial), {for (final k in initial.keys) k: 0}, now ?? DateTime.now);

  @override
  Future<void> _persist(String key, String text, int at) async {}

  @override
  Future<void> _delete(String key) async {}

  @override
  Future<void> _closeBacking() async {}
}

/// Drafts in their own SQLite file in the app's support folder.
class SqfliteDraftStore extends _MemoryBacked {
  SqfliteDraftStore._(this._db, Map<String, String> texts, Map<String, int> at, DateTime Function() now)
    : super(texts, at, now);

  static const fileName = 'playdown_drafts.db';

  final Database _db;

  /// Opens (or creates) the store, drops old drafts and loads the rest.
  static Future<SqfliteDraftStore> open({DatabaseFactory? factory, String? path, DateTime Function()? now}) async {
    final clock = now ?? DateTime.now;
    final f = factory ?? databaseFactory;
    final p = path ?? '${(await getApplicationSupportDirectory()).path}/$fileName';
    final db = await f.openDatabase(
      p,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) =>
            db.execute('CREATE TABLE drafts(k TEXT PRIMARY KEY, text TEXT NOT NULL, at INTEGER NOT NULL) WITHOUT ROWID'),
      ),
    );
    final cut = clock().subtract(DraftStore.maxAge).millisecondsSinceEpoch;
    await db.rawDelete('DELETE FROM drafts WHERE at < ?', [cut]);
    final texts = <String, String>{}, at = <String, int>{};
    final rows = await db.rawQuery('SELECT k, text, at FROM drafts ORDER BY at DESC LIMIT ?', [DraftStore.maxDrafts]);
    for (final r in rows) {
      final k = r['k'], t = r['text'], a = r['at'];
      if (k is String && t is String) {
        texts[k] = t;
        at[k] = a is int ? a : 0;
      }
    }
    return SqfliteDraftStore._(db, texts, at, clock);
  }

  @override
  Future<void> _persist(String key, String text, int at) =>
      _db.rawInsert('INSERT OR REPLACE INTO drafts(k, text, at) VALUES(?, ?, ?)', [key, text, at]);

  @override
  Future<void> _delete(String key) => _db.rawDelete('DELETE FROM drafts WHERE k = ?', [key]);

  @override
  Future<void> _closeBacking() => _db.close();
}

/// The composer drafts. main.dart overrides it with the opened
/// [SqfliteDraftStore]; without an override each container gets a fresh
/// [MemoryDraftStore] (drafts then survive leaving a chat, not a restart).
final draftStoreProvider = Provider<DraftStore>((ref) {
  final store = MemoryDraftStore();
  ref.onDispose(() => unawaited(store.close()));
  return store;
});
