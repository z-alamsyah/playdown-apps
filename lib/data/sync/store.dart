// The phone's own copy of its chats (CHAT_SYNC.md 5, "Store"): SQLite through
// sqflite, the system's SQLite on Android and iOS.
//
//   turns(chat, ix, h, json)  PK (chat, ix)   one row per turn
//   chats(chat, n, meta, updated, computer, rid)
//   sends(cid, chat, text, …) and send_files(cid, n, …)
//                                             messages typed here that the
//                                             chat does not show yet
//
// `chat` is the computer id + the Claude session id (`meta.sid`), or + the row
// id until the session id is known. `rid` is the newest row id seen for the
// chat, so a chat opened by row id finds its copy before `sid` arrives.
// At most 60 chats are kept: the least recently opened go (not one with a
// message that was not sent), and before that the limit in bytes that
// housekeeping keeps ([ChatStore.shrink]).
//
// Writes are queued and run together in one transaction a moment later, never
// on the event that caused them. A read first waits for the queued writes, so
// it always sees them.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../db_space.dart';
import '../json_worker.dart';
import 'clock.dart';
import 'models.dart';

/// Store keys of a chat.
abstract final class ChatKeys {
  static String sid(String computer, String sid) => '$computer/s:$sid';
  static String row(String computer, String rid) => '$computer/r:$rid';
}

/// What the store knows about one chat.
class StoredChat {
  const StoredChat({required this.chat, required this.n, this.meta});

  final String chat;
  final int n;
  final Json? meta;
}

class ChatStore {
  ChatStore._(this._db, {this.maxChats = 60, this.clock = const SyncClock(), this.flushDelay = const Duration(milliseconds: 40)});

  static const fileName = 'playdown_chats.db';

  /// Opens (or creates) the store. Without [factory] / [path]: sqflite in the
  /// app's support folder (not backed up, not visible to the user).
  static Future<ChatStore> open({
    DatabaseFactory? factory,
    String? path,
    int maxChats = 60,
    SyncClock clock = const SyncClock(),
    Duration flushDelay = const Duration(milliseconds: 40),
  }) async {
    final f = factory ?? databaseFactory;
    final p = path ?? '${(await getApplicationSupportDirectory()).path}/$fileName';
    final db = await f.openDatabase(
      p,
      options: OpenDatabaseOptions(
        version: 2,
        onUpgrade: (db, from, _) async {
          if (from < 2) await _createSends(db);
        },
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE turns(chat TEXT NOT NULL, ix INTEGER NOT NULL, h TEXT NOT NULL, json TEXT NOT NULL, '
            'PRIMARY KEY (chat, ix)) WITHOUT ROWID',
          );
          await db.execute(
            'CREATE TABLE chats(chat TEXT PRIMARY KEY, n INTEGER NOT NULL DEFAULT 0, meta TEXT, '
            'updated INTEGER NOT NULL DEFAULT 0, computer TEXT, rid TEXT)',
          );
          await db.execute('CREATE INDEX chats_rid ON chats(computer, rid)');
          await db.execute('CREATE INDEX chats_updated ON chats(updated)');
          await _createSends(db);
        },
      ),
    );
    return ChatStore._(db, maxChats: maxChats, clock: clock, flushDelay: flushDelay);
  }

  static Future<void> _createSends(Database db) async {
    await db.execute(
      'CREATE TABLE sends(cid TEXT PRIMARY KEY, chat TEXT NOT NULL, text TEXT NOT NULL, base_n INTEGER NOT NULL, '
      'created INTEGER NOT NULL, queue INTEGER NOT NULL)',
    );
    await db.execute('CREATE INDEX sends_chat ON sends(chat)');
    await db.execute(
      'CREATE TABLE send_files(cid TEXT NOT NULL, n INTEGER NOT NULL, name TEXT NOT NULL, mime TEXT NOT NULL, '
      'size INTEGER NOT NULL, thumb BLOB, data TEXT NOT NULL, PRIMARY KEY (cid, n))',
    );
  }

  final Database _db;
  final int maxChats;
  final SyncClock clock;
  final Duration flushDelay;

  final List<void Function(Batch b)> _queue = [];

  /// Turns of [_queue] not made into JSON yet.
  final List<_TurnText> _texts = [];
  bool _evict = false;
  Timer? _timer;
  Future<void> _running = Future.value();
  bool _closed = false;

  // ---- reads ----

  /// The chat a row id belongs to: its own key, or the session-id key it moved to.
  Future<StoredChat?> findChat(String computer, String rid) async {
    await flush();
    final rows = await _db.rawQuery(
      'SELECT chat, n, meta FROM chats WHERE chat = ? OR (computer = ? AND rid = ?) '
      'ORDER BY (chat = ?) ASC, updated DESC LIMIT 1',
      [ChatKeys.row(computer, rid), computer, rid, ChatKeys.row(computer, rid)],
    );
    return rows.isEmpty ? null : _chatOf(rows.first);
  }

  Future<StoredChat?> chat(String chat) async {
    await flush();
    final rows = await _db.rawQuery('SELECT chat, n, meta FROM chats WHERE chat = ?', [chat]);
    return rows.isEmpty ? null : _chatOf(rows.first);
  }

  /// Every chat key, most recently opened first.
  Future<List<String>> chats() async {
    await flush();
    final rows = await _db.rawQuery('SELECT chat FROM chats ORDER BY updated DESC');
    return [for (final r in rows) r['chat'] as String];
  }

  // ---- size ----

  /// Characters written since the last [shrink]: whether it is worth a look.
  int written = 0;

  /// Chats opened since [since].
  Future<int> openedSince(DateTime since) async {
    await flush();
    final r = await _db.rawQuery('SELECT COUNT(*) AS c FROM chats WHERE updated > ?', [since.millisecondsSinceEpoch]);
    return r.first['c'] as int;
  }

  /// Bytes of files that wait to be sent.
  Future<int> attachmentBytes() async {
    final r = await _db.rawQuery('SELECT IFNULL(SUM(size), 0) AS s FROM send_files');
    // They are kept as base64.
    return (r.first['s'] as int) * 4 ~/ 3;
  }

  /// Bytes of the chats, without files that wait to be sent.
  Future<int> chatBytes() async {
    await flush();
    final n = await dbUsed(_db) - await attachmentBytes();
    return n < 0 ? 0 : n;
  }

  /// Removes whole chats, the least recently opened first, until they take at
  /// most [target] bytes. Never one of [keep], nor one with a message that was
  /// not sent. [pause] between two chats lets reads and frames through.
  /// Returns the bytes freed.
  Future<int> shrink(int target, {Set<String> keep = const {}, Duration pause = Duration.zero}) async {
    written = 0;
    final before = await chatBytes();
    var now = before;
    if (now > target) {
      final rows = await _db.rawQuery(
        'SELECT chat FROM chats WHERE chat NOT IN (SELECT chat FROM sends) ORDER BY updated ASC',
      );
      for (final r in rows) {
        if (now <= target || _closed) break;
        final chat = r['chat'] as String;
        if (keep.contains(chat)) continue;
        _add((b) {
          // It may have got a message meanwhile.
          const free = 'chat = ? AND chat NOT IN (SELECT chat FROM sends)';
          b.rawDelete('DELETE FROM turns WHERE $free', [chat]);
          b.rawDelete('DELETE FROM chats WHERE $free', [chat]);
        });
        now = await chatBytes();
        if (pause > Duration.zero) await Future<void>.delayed(pause);
      }
    }
    if (!_closed) await dbShrink(_db);
    return before > now ? before - now : 0;
  }

  /// The newest [limit] turns of [chat], ascending (gaps possible; the engine
  /// keeps only what is contiguous).
  Future<List<SyncTurn>> newest(String chat, {int limit = 50}) async {
    await flush();
    final rows = await _db.rawQuery(
      'SELECT ix, h, json FROM turns WHERE chat = ? ORDER BY ix DESC LIMIT ?',
      [chat, limit],
    );
    return _turnsOf(rows);
  }

  /// Up to [limit] turns of [chat] with `ix` in `[before - limit, before)`, ascending.
  Future<List<SyncTurn>> before(String chat, int before, {int limit = 50}) async {
    await flush();
    final rows = await _db.rawQuery(
      'SELECT ix, h, json FROM turns WHERE chat = ? AND ix < ? AND ix >= ? ORDER BY ix DESC',
      [chat, before, before - limit],
    );
    return _turnsOf(rows);
  }

  Future<int> turnCount(String chat) async {
    await flush();
    final r = await _db.rawQuery('SELECT COUNT(*) AS c FROM turns WHERE chat = ?', [chat]);
    return (r.first['c'] as int?) ?? 0;
  }

  /// The messages of [chat] that were typed here and never showed up in it,
  /// oldest first: not sent, as far as this device knows.
  Future<List<PendingSend>> sends(String chat) async {
    await flush();
    final out = <PendingSend>[];
    for (final r in await _db.rawQuery('SELECT * FROM sends WHERE chat = ? ORDER BY created, rowid', [chat])) {
      final cid = r['cid'] as String;
      final files = <SendFile>[];
      final rows = await _db.rawQuery(
        'SELECT n, name, mime, size, thumb, length(data) AS len FROM send_files WHERE cid = ? ORDER BY n',
        [cid],
      );
      for (final f in rows) {
        // In pieces: Android reads a row through a 2 MB window.
        const piece = 256 * 1024;
        final data = StringBuffer();
        for (var i = 0; i < (f['len'] as int); i += piece) {
          final p = await _db.rawQuery('SELECT substr(data, ?, ?) AS p FROM send_files WHERE cid = ? AND n = ?', [
            i + 1,
            piece,
            cid,
            f['n'],
          ]);
          if (p.isNotEmpty) data.write(p.first['p'] as String);
        }
        files.add(
          SendFile(
            name: f['name'] as String,
            mime: f['mime'] as String,
            size: f['size'] as int,
            thumb: f['thumb'] as Uint8List?,
            data: data.toString(),
          ),
        );
      }
      out.add(
        PendingSend(
          cid: cid,
          text: r['text'] as String,
          files: List.unmodifiable(files),
          state: SendState.failed,
          why: 'offline',
          baseN: r['base_n'] as int,
          created: DateTime.fromMillisecondsSinceEpoch(r['created'] as int),
          queue: r['queue'] == 1,
        ),
      );
    }
    return out;
  }

  // ---- writes (queued) ----

  /// Keeps [p] until the chat shows it ([dropSend]): written at once, as the
  /// app may be closed any moment.
  void saveSend(String chat, PendingSend p) {
    _add((b) {
      b.rawInsert('INSERT OR REPLACE INTO sends(cid, chat, text, base_n, created, queue) VALUES (?, ?, ?, ?, ?, ?)', [
        p.cid,
        chat,
        p.text,
        p.baseN,
        p.created.millisecondsSinceEpoch,
        p.queue ? 1 : 0,
      ]);
      for (final (n, f) in p.files.indexed) {
        b.rawInsert('INSERT OR REPLACE INTO send_files(cid, n, name, mime, size, thumb, data) VALUES (?, ?, ?, ?, ?, ?, ?)', [
          p.cid,
          n,
          f.name,
          f.mime,
          f.size,
          f.thumb,
          f.data,
        ]);
      }
    });
    unawaited(flush());
  }

  /// [cid] is in the chat now, or was given up.
  void dropSend(String cid) {
    _add((b) {
      b.rawDelete('DELETE FROM sends WHERE cid = ?', [cid]);
      b.rawDelete('DELETE FROM send_files WHERE cid = ?', [cid]);
    });
    unawaited(flush());
  }

  /// The messages [cids] belong to [chat] now.
  void moveSends(Iterable<String> cids, String chat) {
    final list = cids.toList();
    if (list.isEmpty) return;
    _add((b) {
      for (final cid in list) {
        b.rawUpdate('UPDATE sends SET chat = ? WHERE cid = ?', [chat, cid]);
      }
    });
  }

  /// Drops every chat of [computer] (it was removed from this device).
  Future<void> forgetComputer(String computer) {
    final key = '$computer/';
    _add((b) {
      const of = 'substr(chat, 1, ?) = ?';
      final args = [key.length, key];
      b.rawDelete('DELETE FROM send_files WHERE cid IN (SELECT cid FROM sends WHERE $of)', args);
      for (final t in const ['sends', 'turns', 'chats']) {
        b.rawDelete('DELETE FROM $t WHERE $of', args);
      }
    });
    return flush();
  }

  /// Put turns at their `ix` (replacing what was there).
  void putTurns(String chat, Iterable<SyncTurn> turns) {
    final list = turns.toList(growable: false);
    if (list.isEmpty) return;
    final now = clock.now().millisecondsSinceEpoch;
    final texts = [for (final t in list) _TurnText(t)];
    _texts.addAll(texts);
    _add((b) {
      b.rawInsert('INSERT OR IGNORE INTO chats(chat, updated) VALUES (?, ?)', [chat, now]);
      for (final (i, t) in list.indexed) {
        b.rawInsert('INSERT OR REPLACE INTO turns(chat, ix, h, json) VALUES (?, ?, ?, ?)', [
          chat,
          t.ix,
          t.h,
          texts[i].text,
        ]);
      }
    });
  }

  /// The chat has [n] turns now: drop every turn at `ix >= n` (a rewind or fork).
  void truncate(String chat, int n) {
    _add((b) {
      b.rawDelete('DELETE FROM turns WHERE chat = ? AND ix >= ?', [chat, n]);
      b.rawUpdate('UPDATE chats SET n = ? WHERE chat = ?', [n, chat]);
    });
  }

  /// Save what is known about the chat (only the given fields change).
  /// A new one that was not [opened] goes first when room is needed.
  void saveChat(String chat, {int? n, Json? meta, String? computer, String? rid, bool opened = true}) {
    final now = opened ? clock.now().millisecondsSinceEpoch : 0;
    final metaText = meta == null ? null : jsonEncode(meta);
    _add((b) {
      b.rawInsert('INSERT OR IGNORE INTO chats(chat, updated) VALUES (?, ?)', [chat, now]);
      if (n != null) b.rawUpdate('UPDATE chats SET n = ? WHERE chat = ?', [n, chat]);
      if (metaText != null) b.rawUpdate('UPDATE chats SET meta = ? WHERE chat = ?', [metaText, chat]);
      if (computer != null) b.rawUpdate('UPDATE chats SET computer = ? WHERE chat = ?', [computer, chat]);
      if (rid != null) {
        // A row id belongs to one chat only.
        b.rawUpdate('UPDATE chats SET rid = NULL WHERE computer = ? AND rid = ? AND chat <> ?', [computer, rid, chat]);
        b.rawUpdate('UPDATE chats SET rid = ? WHERE chat = ?', [rid, chat]);
      }
    });
  }

  /// The chat was opened: it becomes the most recent, and the oldest beyond
  /// [maxChats] are removed.
  void touch(String chat) {
    final now = clock.now().millisecondsSinceEpoch;
    _add((b) {
      b.rawInsert('INSERT OR IGNORE INTO chats(chat, updated) VALUES (?, ?)', [chat, now]);
      b.rawUpdate('UPDATE chats SET updated = ? WHERE chat = ?', [now, chat]);
    });
    _evict = true;
  }

  /// Move a chat to a new key (its session id became known). Turns already
  /// under [to] stay unless [from] has the same `ix` ([from] is newer).
  void migrate(String from, String to) {
    if (from == to) return;
    _add((b) {
      b.rawInsert(
        'INSERT OR IGNORE INTO chats(chat, n, meta, updated, computer, rid) '
        'SELECT ?, n, meta, updated, computer, rid FROM chats WHERE chat = ?',
        [to, from],
      );
      b.rawUpdate(
        'UPDATE chats SET updated = MAX(updated, IFNULL((SELECT updated FROM chats WHERE chat = ?), 0)), '
        'n = IFNULL((SELECT n FROM chats WHERE chat = ?), n) WHERE chat = ?',
        [from, from, to],
      );
      b.rawInsert('INSERT OR REPLACE INTO turns(chat, ix, h, json) SELECT ?, ix, h, json FROM turns WHERE chat = ?', [
        to,
        from,
      ]);
      b.rawUpdate('UPDATE sends SET chat = ? WHERE chat = ?', [to, from]);
      b.rawDelete('DELETE FROM turns WHERE chat = ?', [from]);
      b.rawDelete('DELETE FROM chats WHERE chat = ?', [from]);
    });
  }

  void forget(String chat) {
    _add((b) {
      b.rawDelete('DELETE FROM turns WHERE chat = ?', [chat]);
      b.rawDelete('DELETE FROM chats WHERE chat = ?', [chat]);
      b.rawDelete('DELETE FROM send_files WHERE cid IN (SELECT cid FROM sends WHERE chat = ?)', [chat]);
      b.rawDelete('DELETE FROM sends WHERE chat = ?', [chat]);
    });
  }

  /// Run the queued writes now; completes when they are on disk.
  Future<void> flush() {
    _timer?.cancel();
    _timer = null;
    if (_queue.isEmpty && !_evict) return _running;
    final ops = List.of(_queue);
    _queue.clear();
    final texts = List.of(_texts);
    _texts.clear();
    final evict = _evict;
    _evict = false;
    // A write that fails (disk full, a broken file) is lost, but never stops
    // the writes and reads after it: the chain goes on.
    return _running = _running.then((_) async {
      if (_closed) return;
      // A whole window is 1-2 MB: made in pieces, so frames come between them.
      var size = 0;
      for (final t in texts) {
        size += t.text.length;
        written += t.text.length;
        if (size < 32 * 1024) continue;
        size = 0;
        await Future<void>.delayed(Duration.zero);
      }
      try {
        await _db.transaction((txn) async {
          final b = txn.batch();
          for (final op in ops) {
            op(b);
          }
          if (evict) {
            const old =
                'SELECT chat FROM chats WHERE chat NOT IN (SELECT chat FROM sends) ORDER BY updated DESC LIMIT -1 OFFSET ?';
            b.rawDelete('DELETE FROM turns WHERE chat IN ($old)', [maxChats]);
            b.rawDelete('DELETE FROM chats WHERE chat IN ($old)', [maxChats]);
          }
          await b.commit(noResult: true);
        });
      } catch (_) {}
    });
  }

  Future<void> close() async {
    await flush();
    _closed = true;
    await _db.close();
  }

  // ---- internals ----

  void _add(void Function(Batch b) op) {
    if (_closed) return;
    _queue.add(op);
    _timer ??= clock.timer(flushDelay, () {
      _timer = null;
      unawaited(flush());
    });
  }

  static StoredChat _chatOf(Map<String, Object?> r) {
    Json? meta;
    final m = r['meta'];
    if (m is String) {
      try {
        final v = jsonDecode(m);
        if (v is Map<String, dynamic>) meta = v;
      } catch (_) {}
    }
    return StoredChat(chat: r['chat'] as String, n: (r['n'] as int?) ?? 0, meta: meta);
  }

  static Future<List<SyncTurn>> _turnsOf(List<Map<String, Object?>> rows) async {
    final asc = rows.reversed.toList(growable: false);
    final json = await JsonWorker.shared.decodeAll([for (final r in asc) r['json'] as String]);
    return [
      // A row that does not decode is left out; the computer sends it again.
      for (final (i, r) in asc.indexed)
        if (json[i] case final Map<String, dynamic> v) SyncTurn(ix: r['ix'] as int, h: r['h'] as String, json: v),
    ];
  }
}

class _TurnText {
  _TurnText(this.turn);

  final SyncTurn turn;
  late final String text = jsonEncode(turn.json);
}
