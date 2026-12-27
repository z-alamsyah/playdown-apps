// Messages that were not sent stay across a restart, until they are in the
// chat, deleted, or their computer is removed; and `ChatView.fetching`.

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/sync/chat_sync.dart';
import 'package:playdown_mobile/data/sync/models.dart';
import 'package:playdown_mobile/data/sync/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support.dart';

class _Run {
  final file = StoreFile();
  final clock = FakeClock();
  final desk = FakeDesktop('c1', 10);
  FakeLink link = FakeLink();
  late ChatStore store;
  ChatSync? sync;

  /// The app starts (again).
  Future<ChatSync> start({bool online = true, int maxChats = 60}) async {
    if (sync != null) {
      await sync!.close();
      await store.close();
    }
    store = await file.open(clock: clock, maxChats: maxChats);
    link = FakeLink(online: online)..offline = !online;
    final s = sync = ChatSync(
      link: link,
      store: Future.value(store),
      computer: 'mac',
      rowId: 'c1',
      clock: clock,
      random: Random(clock.now().millisecondsSinceEpoch),
    );
    await s.open();
    await settle();
    return s;
  }

  void answer() => link.deliver(desk.attachReply(link.last('ui_attach')!));

  Future<void> end() async {
    await sync?.close();
    await store.close();
    file.delete();
  }
}

void main() {
  test('text and files are back after a restart, in order; Retry sends the same message', () async {
    final r = _Run();
    await r.start();
    r.answer();
    r.link.offline = true;
    r.link.goOffline();
    // Larger than the pieces it is read back in.
    final bytes = Uint8List.fromList(List.generate(700000, (i) => i % 251));
    final f = SendFile(name: 'a.bin', mime: 'application/pdf', size: bytes.length, data: base64Encode(bytes), thumb: Uint8List.fromList([1, 2]));
    final a = r.sync!.send('first')!;
    r.clock.advance(const Duration(seconds: 1));
    r.sync!.send('second', files: [f]);

    var s = await r.start(online: false);
    expect([for (final p in s.view.sends) (p.text, p.state)], [('first', SendState.failed), ('second', SendState.failed)]);
    final back = s.view.sends.last.files.single;
    expect((back.name, back.mime, back.size), ('a.bin', 'application/pdf', bytes.length));
    expect(back.thumb, [1, 2]);
    expect(back.data == f.data, isTrue);
    expect(r.link.ops('ui_send'), isEmpty, reason: 'nothing goes out by itself');

    s = await r.start();
    r.answer();
    expect(s.view.sends.length, 2);
    s.retry(a.cid);
    expect(r.link.last('ui_send')!['cid'], a.cid);
    // It is in the chat now: gone from here, for good.
    r.desk.add({...r.desk.userTurn('first'), 'cid': a.cid});
    r.link.deliver(r.desk.ui(fromIx: 10));
    expect([for (final p in s.view.sends) p.text], ['second']);
    s = await r.start(online: false);
    expect([for (final p in s.view.sends) p.text], ['second']);

    s.discard(s.view.sends.single.cid);
    s = await r.start(online: false);
    expect(s.view.sends, isEmpty);
    await r.end();
  });

  test('sent, but the app closed before the answer: no second copy once the chat has it', () async {
    final r = _Run();
    await r.start();
    r.answer();
    final p = r.sync!.send('on its way')!;
    r.desk.add({...r.desk.userTurn('on its way'), 'cid': p.cid});
    final s = await r.start();
    expect(s.view.sends.single.cid, p.cid);
    r.answer();
    expect(s.view.sends, isEmpty);
    expect(s.view.turns.last.json['u'], 'on its way');
    await r.end();
  });

  test('they move with the chat to its session id', () async {
    final r = _Run();
    await r.start();
    r.answer();
    r.link.offline = true;
    r.link.goOffline();
    r.sync!.send('stay');
    r.link.offline = false;
    r.link.goOnline();
    r.desk.sid = 'sess-1';
    r.answer();
    r.link.deliver(r.desk.ui(fromIx: 9));
    expect(r.sync!.chatKey, ChatKeys.sid('mac', 'sess-1'));
    final s = await r.start(online: false);
    expect(s.chatKey, ChatKeys.sid('mac', 'sess-1'));
    expect(s.view.sends.single.text, 'stay');
    await r.end();
  });

  test('a removed computer takes its chats and messages along, no other', () async {
    final file = StoreFile();
    final store = await file.open();
    final mac = ChatKeys.row('mac', 'c1'), other = ChatKeys.row('mac2', 'c1');
    for (final k in [mac, other]) {
      store.putTurns(k, [const SyncTurn(ix: 0, h: 'h', json: {'k': 'a', 'u': 'x'})]);
      store.saveSend(
        k,
        PendingSend(cid: k, text: 't', files: const [], state: SendState.failed, baseN: 0, created: DateTime(2026)),
      );
    }
    await store.forgetComputer('mac');
    expect((await store.turnCount(mac), (await store.sends(mac)).length), (0, 0));
    expect((await store.turnCount(other), (await store.sends(other)).length), (1, 1));
    await store.close();
    file.delete();
  });

  test('a store of the version before opens, with its chats', () async {
    final file = StoreFile();
    sqfliteFfiInit();
    final old = await databaseFactoryFfiNoIsolate.openDatabase(
      file.path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE turns(chat TEXT NOT NULL, ix INTEGER NOT NULL, h TEXT NOT NULL, json TEXT NOT NULL, '
            'PRIMARY KEY (chat, ix)) WITHOUT ROWID',
          );
          await db.execute(
            'CREATE TABLE chats(chat TEXT PRIMARY KEY, n INTEGER NOT NULL DEFAULT 0, meta TEXT, '
            'updated INTEGER NOT NULL DEFAULT 0, computer TEXT, rid TEXT)',
          );
          await db.insert('turns', {'chat': 'k', 'ix': 0, 'h': 'h', 'json': '{}'});
        },
      ),
    );
    await old.close();
    final store = await file.open();
    expect(await store.turnCount('k'), 1);
    expect(await store.sends('k'), isEmpty);
    await store.close();
    file.delete();
  });

  test('fetching: from the connection until the answer, or 12 s', () async {
    final r = _Run();
    final s = await r.start();
    expect(s.view.fetching, isTrue);
    r.answer();
    expect(s.view.fetching, isFalse);
    r.link.goOffline();
    expect(s.view.fetching, isFalse);
    r.link.goOnline();
    expect(s.view.fetching, isTrue);
    r.clock.advance(ChatSync.fetchTimeout);
    expect(s.view.fetching, isFalse);
    r.link.goOffline();
    r.link.goOnline();
    r.link.goOffline();
    expect(s.view.fetching, isFalse, reason: 'the connection went away meanwhile');
    await r.end();
  });
}
