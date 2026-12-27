import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/sync/chat_sync.dart';
import 'package:playdown_mobile/data/sync/models.dart';
import 'package:playdown_mobile/data/sync/store.dart';

import 'support.dart';

class H {
  H({int turns = 230, String? sid, bool online = true, int proto = 3}) {
    desk = FakeDesktop('c1', turns, sid: sid);
    link = FakeLink(online: online, proto: proto);
  }

  final clock = FakeClock();
  final file = StoreFile();
  late final FakeDesktop desk;
  late final FakeLink link;
  ChatStore? _store;
  ChatSync? _sync;
  final List<ChatView> emitted = [];
  StreamSubscription<ChatView>? _sub;

  ChatStore get store => _store!;
  ChatSync get sync => _sync!;
  ChatView get view => sync.view;

  Future<ChatSync> open({String rowId = 'c1'}) async {
    _store ??= await file.open(clock: clock);
    final s = _sync = ChatSync(link: link, store: Future.value(store), computer: 'mac', rowId: rowId, clock: clock, random: Random(7));
    await _sub?.cancel();
    emitted.clear();
    _sub = s.views.listen(emitted.add);
    await s.open();
    await settle();
    return s;
  }

  /// Closes the engine and the store, then opens the store file again.
  Future<void> reopenStore() async {
    await _sub?.cancel();
    _sub = null;
    await _sync?.close();
    await _store?.close();
    _store = await file.open(clock: clock);
  }

  void answerAttach() => link.deliver(desk.attachReply(link.last('ui_attach')!));
  void answerPage() => link.deliver(desk.page(link.last('ui_page')!));

  /// Emissions since the last call.
  Future<int> emits() async {
    await settle();
    final n = emitted.length;
    emitted.clear();
    return n;
  }

  Future<void> dispose() async {
    await _sub?.cancel();
    await _sync?.close();
    await _store?.close();
    file.delete();
  }
}

void main() {
  group('open', () {
    test('without a stored copy: attach v2 with an empty have, then the window', () async {
      final h = H();
      await h.open();
      expect(h.view.loaded, isTrue);
      expect(h.view.turns, isEmpty);
      final a = h.link.last('ui_attach')!;
      expect(a['v'], 2);
      expect(a['have'], isEmpty);
      h.answerAttach();
      expect(isRun(h.view, 180, 229), isTrue);
      expect(h.view.n, 230);
      expect(h.view.seen, isTrue);
      expect(h.view.atTop, isFalse);
      expect(h.view.olderAvailable, isTrue);
      await h.dispose();
    });

    test('store persistence: reopening shows cached turns without the network', () async {
      final h = H(sid: 'sess-1');
      await h.open();
      h.answerAttach();
      await h.reopenStore();
      h.link.online = false;
      h.link.sent.clear();
      await h.open();
      // Shown straight from the store, before the computer said anything.
      expect(isRun(h.view, 180, 229), isTrue);
      expect(h.view.seen, isFalse);
      expect(h.view.meta?['sid'], 'sess-1');
      expect(h.view.connected, isFalse);
      expect(h.link.sent, isEmpty);
      // Back online: only what is missing is asked for, and nothing changes.
      h.link.goOnline();
      final a = h.link.last('ui_attach')!;
      expect((a['have'] as List).length, 50);
      expect((a['have'] as List).first[0], 229);
      final before = h.view.turns;
      h.answerAttach();
      expect(identical(h.view.turns, before), isTrue);
      expect(h.view.seen, isTrue);
      await h.dispose();
    });

    test('reconnect resync: only the new turns come, no duplicates', () async {
      final h = H();
      await h.open();
      h.answerAttach();
      h.link.goOffline();
      expect(h.view.connected, isFalse);
      for (var i = 0; i < 5; i++) {
        h.desk.add(h.desk.replyTurn('while away $i'));
      }
      h.link.goOnline();
      final reply = h.desk.attachReply(h.link.last('ui_attach')!);
      expect([for (final t in reply['turns'] as List) t['ix']], [230, 231, 232, 233, 234]);
      h.link.deliver(reply);
      expect(isRun(h.view, 180, 234), isTrue);
      expect(h.view.connected, isTrue);
      await h.dispose();
    });

    test('a turn being written goes to the store at most every 5 s, and when it is done or the chat closes', () async {
      final h = H();
      await h.open();
      h.answerAttach();
      Future<String> kept() async {
        final t = (await h.store.newest(h.sync.chatKey)).last;
        return ((t.json['rows'] as List).last as Map)['x'] as String;
      }

      h.desk.add(h.desk.replyTurn('One'));
      h.link.deliver(h.desk.ui(fromIx: 230));
      h.desk.grow(' two');
      h.link.deliver(h.desk.ui(fromIx: 230));
      expect(await kept(), 'One');
      h.clock.advance(ChatSync.keepLiveEvery);
      expect(await kept(), 'One two');
      h.desk.grow(' three');
      h.link.deliver(h.desk.ui(fromIx: 230));
      expect(await kept(), 'One two');
      h.desk.turns.last = {...h.desk.turns.last, 'd': true};
      h.link.deliver(h.desk.ui(fromIx: 230));
      expect(await kept(), 'One two three');
      h.desk.grow(' four');
      h.link.deliver(h.desk.ui(fromIx: 230));
      final key = h.sync.chatKey;
      await h.sync.close();
      expect((((await h.store.newest(key)).last.json['rows'] as List).last as Map)['x'], 'One two three four');
      await h.dispose();
    });

    test('rows of a turn that did not change stay the same objects', () async {
      final h = H();
      await h.open();
      h.answerAttach();
      h.desk.add({
        ...h.desk.replyTurn('One'),
        'rows': [
          {'t': 'tool', 'n': 'Read', 'diff': [['+', 'x']]},
          {'t': 'text', 'x': 'a'},
        ],
      });
      h.link.deliver(h.desk.ui(fromIx: 230));
      final was = h.view.turns.last.json['rows'] as List;
      h.desk.grow('b');
      h.link.deliver(h.desk.ui(fromIx: 230));
      final now = h.view.turns.last.json['rows'] as List;
      expect(identical(was[0], now[0]), isTrue);
      expect((now[1] as Map)['x'], 'ab');
      await h.dispose();
    });

    test('row id keyed chat moves to the session id key when sid arrives', () async {
      final h = H();
      await h.open();
      expect(h.sync.chatKey, ChatKeys.row('mac', 'c1'));
      h.answerAttach();
      h.desk.sid = 'sess-9';
      h.link.deliver(h.desk.ui(fromIx: 229));
      expect(h.sync.chatKey, ChatKeys.sid('mac', 'sess-9'));
      await h.store.flush();
      expect(await h.store.turnCount(ChatKeys.row('mac', 'c1')), 0);
      expect(await h.store.turnCount(ChatKeys.sid('mac', 'sess-9')), 50);
      // A new row id for the same session (desktop restarted) finds the copy once sid is known.
      final found = await h.store.findChat('mac', 'c1');
      expect(found?.chat, ChatKeys.sid('mac', 'sess-9'));
      await h.dispose();
    });

    test('after a desktop restart the new row finds its copy through the session id', () async {
      final h = H(sid: 'sess-2');
      await h.open();
      h.answerAttach();
      await h.sync.loadOlder();
      h.answerPage();
      expect(isRun(h.view, 160, 229), isTrue);
      await h.reopenStore();
      // The desktop restarted: new row id, new hashes.
      h.desk.restart();
      final desk2 = FakeDesktop('c2', 0, sid: 'sess-2')..turns.addAll(h.desk.turns);
      h.link.sent.clear();
      await h.open(rowId: 'c2');
      expect(h.view.turns, isEmpty); // the new row id is not known yet
      h.link.deliver(desk2.attachReply(h.link.last('ui_attach')!));
      expect(h.sync.chatKey, ChatKeys.sid('mac', 'sess-2'));
      expect(isRun(h.view, 180, 229), isTrue);
      // Older turns now come from the stored copy at once (no spinner)...
      await h.sync.loadOlder();
      expect(isRun(h.view, 160, 229), isTrue);
      expect(h.view.loadingOlder, isFalse);
      // ...and are checked: after the restart every stored hash is stale, so
      // the check page replaces them in place.
      final check = h.link.last('ui_page')!;
      expect(check['before'], 180);
      expect((check['have'] as List).length, 20);
      h.link.deliver(desk2.page(check));
      expect(isRun(h.view, 160, 229), isTrue);
      for (final t in h.view.turns) {
        expect(t.h, desk2.hashOf(t.ix));
      }
      expect(h.link.ops('ui_page').length, 1);
      await h.dispose();
    });
  });

  group('merge', () {
    test('the same event twice: no change, no emit', () async {
      final h = H();
      await h.open();
      final ev = h.desk.attachReply(h.link.last('ui_attach')!);
      h.link.deliver(ev);
      await h.emits();
      final v = h.view;
      h.link.deliver(ev);
      expect(identical(h.view, v), isTrue);
      expect(await h.emits(), 0);
      // A streaming tick that changes nothing visible: no emit either.
      h.link.deliver(h.desk.ui(fromIx: 229));
      expect(await h.emits(), 0);
      await h.dispose();
    });

    test('a streaming update replaces only the turn that changed', () async {
      final h = H();
      await h.open();
      h.answerAttach();
      final before = h.view.turns;
      h.desk.grow(' and more');
      h.link.deliver(h.desk.ui(fromIx: 229));
      expect(isRun(h.view, 180, 229), isTrue);
      for (var i = 0; i < 49; i++) {
        expect(identical(h.view.turns[i], before[i]), isTrue);
      }
      expect(identical(h.view.turns.last, before.last), isFalse);
      expect(h.view.turns.last.json['d'], isFalse);
      await h.dispose();
    });

    test('window slides past 50: the whole window again only appends', () async {
      final h = H(turns: 50);
      await h.open();
      h.answerAttach();
      expect(isRun(h.view, 0, 49), isTrue);
      expect(h.view.atTop, isTrue);
      final before = h.view.turns;
      for (var i = 0; i < 3; i++) {
        h.desk.add(h.desk.replyTurn('new $i'));
        h.link.deliver(h.desk.ui(fromIx: h.desk.offset)); // v1-compatible: the whole window
      }
      expect(isRun(h.view, 0, 52), isTrue);
      for (var i = 0; i < 50; i++) {
        expect(identical(h.view.turns[i], before[i]), isTrue);
      }
      await h.dispose();
    });

    test('rewind: n shrinks, turns at ix >= n go from the view and the store', () async {
      final h = H();
      await h.open();
      h.answerAttach();
      h.desk.rewind(200);
      h.link.deliver(h.desk.ui(fromIx: 199));
      expect(isRun(h.view, 180, 199), isTrue);
      expect(h.view.n, 200);
      final stored = await h.store.newest(h.sync.chatKey);
      expect(stored.last.ix, 199);
      // The chat goes on from there: a different turn 200.
      h.desk.add(h.desk.userTurn('after the rewind'));
      h.link.deliver(h.desk.ui(fromIx: 200));
      expect(isRun(h.view, 180, 200), isTrue);
      expect(h.view.turns.last.userText, 'after the rewind');
      await h.dispose();
    });

    test('two phones: another phone\'s diff reply (suffix from its first missing turn) changes nothing here', () async {
      final h = H();
      await h.open();
      h.answerAttach();
      await h.emits();
      final otherHave = [for (var i = 180; i <= 200; i++) [i, h.desk.hashOf(i)]];
      final reply = h.desk.attachReply({'have': otherHave});
      expect((reply['turns'] as List).first['ix'], 201);
      h.link.deliver(reply);
      expect(await h.emits(), 0);
      // New turns arrive in another phone's reply: appended once.
      h.desk.add(h.desk.userTurn('q'));
      h.desk.add(h.desk.replyTurn('a'));
      final before = h.view.turns;
      h.link.deliver(h.desk.attachReply({'have': otherHave}));
      expect(isRun(h.view, 180, 231), isTrue);
      for (var i = 0; i < 50; i++) {
        expect(identical(h.view.turns[i], before[i]), isTrue);
      }
      // Events for another chat are ignored.
      final other = FakeDesktop('c9', 3);
      h.link.deliver(other.ui());
      expect(await h.emits(), 1);
      expect(isRun(h.view, 180, 231), isTrue);
      await h.dispose();
    });

    test('desktop restart (all hashes change): replaced by ix, no duplicates', () async {
      final h = H();
      await h.open();
      h.answerAttach();
      final attaches = h.link.ops('ui_attach').length;
      h.clock.advance(const Duration(seconds: 3));
      h.desk.restart();
      h.link.deliver(h.desk.ui(fromIx: 229));
      // win no longer matches: asked again.
      expect(h.link.ops('ui_attach').length, attaches + 1);
      h.answerAttach();
      expect(isRun(h.view, 180, 229), isTrue);
      expect(h.view.turns.every((t) => t.h == h.desk.hashOf(t.ix)), isTrue);
      await h.dispose();
    });

    test('a gap below the window: the newest run shows, paging fills the gap', () async {
      final h = H();
      await h.open();
      h.answerAttach();
      await h.reopenStore();
      h.link.online = false;
      await h.open();
      expect(isRun(h.view, 180, 229), isTrue);
      for (var i = 230; i < 300; i++) {
        h.desk.add(h.desk.replyTurn('later $i'));
      }
      h.link.goOnline();
      h.answerAttach();
      expect(isRun(h.view, 250, 299), isTrue);
      await h.sync.loadOlder();
      final p = h.link.last('ui_page')!;
      expect(p['before'], 250);
      expect((p['have'] as List), isEmpty); // 230..249 were never here
      h.answerPage();
      expect(isRun(h.view, 180, 299), isTrue);
      expect(h.view.loadingOlder, isFalse);
      await h.dispose();
    });
  });

  group('win', () {
    test('a missing turn in win asks again at most once per 2 s; the view never shows a gap', () async {
      final h = H();
      await h.open();
      h.answerAttach();
      h.clock.advance(const Duration(seconds: 5));
      final base = h.link.ops('ui_attach').length;
      // Turn 230 is lost, 231 arrives.
      h.desk.add(h.desk.userTurn('lost'));
      h.desk.add(h.desk.replyTurn('streaming'));
      h.link.deliver(h.desk.ui(fromIx: 231));
      expect(h.link.ops('ui_attach').length, base + 1);
      expect(isRun(h.view, 180, 229), isTrue); // 231 waits for 230
      h.clock.advance(const Duration(milliseconds: 500));
      h.desk.grow('…');
      h.link.deliver(h.desk.ui(fromIx: 231));
      h.clock.advance(const Duration(milliseconds: 500));
      h.link.deliver(h.desk.ui(fromIx: 231));
      expect(h.link.ops('ui_attach').length, base + 1);
      // Still missing 2 s after the last ask: asked once more.
      h.clock.advance(const Duration(seconds: 1));
      expect(h.link.ops('ui_attach').length, base + 2);
      h.answerAttach();
      expect(isRun(h.view, 180, 231), isTrue);
      h.clock.advance(const Duration(seconds: 5));
      h.link.deliver(h.desk.ui(fromIx: 231));
      expect(h.link.ops('ui_attach').length, base + 2);
      await h.dispose();
    });
  });

  group('paging', () {
    test('to the very top, with store hits and misses', () async {
      final h = H();
      // A previous visit paged back to 140.
      await h.open();
      h.answerAttach();
      for (final before in [180, 160]) {
        await h.sync.loadOlder();
        expect(h.link.last('ui_page')!['before'], before);
        h.answerPage();
      }
      expect(isRun(h.view, 140, 229), isTrue);
      await h.reopenStore();
      h.link.sent.clear();
      await h.open();
      h.answerAttach();
      expect(isRun(h.view, 180, 229), isTrue);
      // Store hits: shown at once without a spinner, then checked in the
      // background one page at a time (the addendum's re-validation).
      await h.sync.loadOlder();
      expect(isRun(h.view, 160, 229), isTrue);
      expect(h.view.loadingOlder, isFalse);
      final check1 = h.link.last('ui_page')!;
      expect(check1['before'], 180);
      expect((check1['have'] as List).length, 20);
      await h.sync.loadOlder();
      expect(isRun(h.view, 140, 229), isTrue);
      expect(h.link.ops('ui_page').length, 1);
      expect(h.view.loadingOlder, isFalse);
      final shown = h.view.turns;
      h.answerPage(); // nothing changed: an empty page, no new view
      expect(identical(h.view.turns, shown), isTrue);
      expect(h.link.last('ui_page')!['before'], 160);
      h.answerPage();
      expect(identical(h.view.turns, shown), isTrue);
      expect(h.link.ops('ui_page').length, 2);
      // Store miss: one request in flight.
      await h.sync.loadOlder();
      expect(h.view.loadingOlder, isTrue);
      await h.sync.loadOlder();
      expect(h.link.ops('ui_page').length, 3);
      expect(h.link.last('ui_page')!['before'], 140);
      h.answerPage();
      expect(isRun(h.view, 120, 229), isTrue);
      expect(h.view.loadingOlder, isFalse);
      for (var before = 120; before > 0; before -= 20) {
        await h.sync.loadOlder();
        expect(h.link.last('ui_page')!['before'], before);
        h.answerPage();
      }
      expect(isRun(h.view, 0, 229), isTrue);
      expect(h.view.atTop, isTrue);
      expect(h.view.olderAvailable, isFalse);
      await h.sync.loadOlder();
      expect(h.link.ops('ui_page').length, 9);
      await h.dispose();
    });

    test('out-of-order: a live update while a page is on its way', () async {
      final h = H();
      await h.open();
      h.answerAttach();
      await h.sync.loadOlder();
      final pageOp = h.link.last('ui_page')!;
      h.desk.add(h.desk.userTurn('meanwhile'));
      h.link.deliver(h.desk.ui(fromIx: 230));
      expect(isRun(h.view, 180, 230), isTrue);
      expect(h.view.loadingOlder, isTrue);
      h.link.deliver(h.desk.page(pageOp));
      expect(isRun(h.view, 160, 230), isTrue);
      expect(h.view.loadingOlder, isFalse);
      // The same page again (another phone asked): nothing changes.
      await h.emits();
      h.link.deliver(h.desk.page(pageOp));
      expect(await h.emits(), 0);
      await h.dispose();
    });

    test('a page cut short (2 MB) continues from its `from`', () async {
      final h = H();
      await h.open();
      h.answerAttach();
      await h.sync.loadOlder();
      h.link.deliver(h.desk.page(h.link.last('ui_page')!, budget: 1));
      expect(isRun(h.view, 179, 229), isTrue);
      await h.sync.loadOlder();
      expect(h.link.last('ui_page')!['before'], 179);
      await h.dispose();
    });

    test('a lost page is asked again after a timeout', () async {
      final h = H();
      await h.open();
      h.answerAttach();
      await h.sync.loadOlder();
      expect(h.link.ops('ui_page').length, 1);
      h.clock.advance(ChatSync.pageTimeout);
      expect(h.link.ops('ui_page').length, 2);
      h.clock.advance(ChatSync.pageTimeout);
      expect(h.view.loadingOlder, isFalse);
      await h.sync.loadOlder();
      expect(h.link.ops('ui_page').length, 3);
      await h.dispose();
    });

    test('an older companion (proto < 3): no ui_page, store only', () async {
      final h = H(proto: 2);
      await h.open();
      h.answerAttach();
      expect(h.view.olderAvailable, isTrue); // the store may still have some
      await h.sync.loadOlder();
      expect(h.link.ops('ui_page'), isEmpty);
      expect(h.view.olderAvailable, isFalse);
      await h.dispose();
    });
  });

  group('store', () {
    test('LRU: at most maxChats chats, the least recently opened go', () async {
      final clock = FakeClock();
      final file = StoreFile();
      final store = await file.open(clock: clock, maxChats: 3);
      for (var i = 0; i < 4; i++) {
        store.putTurns('chat$i', [SyncTurn(ix: 0, h: 'h', json: {'k': '$i'})]);
        store.touch('chat$i');
        clock.advance(const Duration(seconds: 1));
        await store.flush();
      }
      expect(await store.chats(), ['chat3', 'chat2', 'chat1']);
      expect(await store.turnCount('chat0'), 0);
      // Opening chat1 again makes it the newest: chat2 goes next.
      store.touch('chat1');
      clock.advance(const Duration(seconds: 1));
      store.putTurns('chat4', [SyncTurn(ix: 0, h: 'h', json: {'k': '4'})]);
      store.touch('chat4');
      await store.flush();
      expect(await store.chats(), ['chat4', 'chat1', 'chat3']);
      await store.close();
      file.delete();
    });

    test('writes are batched: nothing reaches the database until the flush', () async {
      final clock = FakeClock();
      final file = StoreFile();
      final store = await file.open(clock: clock);
      store.putTurns('a', [for (var i = 0; i < 60; i++) SyncTurn(ix: i, h: 'h$i', json: {'k': '$i'})]);
      store.truncate('a', 55);
      expect(clock.timers.where((t) => t.isActive).length, 1); // one flush scheduled
      final newest = await store.newest('a');
      expect(newest.length, 50);
      expect(newest.first.ix, 5);
      expect(newest.last.ix, 54);
      final older = await store.before('a', 5);
      expect([for (final t in older) t.ix], [0, 1, 2, 3, 4]);
      await store.close();
      file.delete();
    });
  });

  group('send', () {
    test('appears at once, resolved in the same emission that adds its turn', () async {
      final h = H();
      await h.open();
      h.answerAttach();
      await h.emits();
      final p = h.sync.send('  hello there  ')!;
      expect(p.state, SendState.sending);
      expect(p.text, 'hello there');
      expect(p.cid.length, greaterThanOrEqualTo(16));
      expect(RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(p.cid), isTrue);
      final op = h.link.last('ui_send')!;
      expect(op['cid'], p.cid);
      expect(op['id'], 'c1');
      expect(h.view.sends.single.cid, p.cid);
      expect(await h.emits(), 1);
      h.clock.advance(const Duration(milliseconds: 300));
      h.desk.add(h.desk.userTurn('hello there', cid: p.cid));
      h.link.deliver(h.desk.ui(fromIx: 230));
      await settle();
      expect(h.emitted.length, 1);
      final v = h.emitted.single;
      expect(v.turns.last.cid, p.cid);
      expect(v.sends, isEmpty);
      // No timeout later.
      h.clock.advance(const Duration(seconds: 30));
      expect(h.view.sends, isEmpty);
      await h.dispose();
    });

    test('busy answer -> failed; retry resends with the same cid', () async {
      final h = H();
      await h.open();
      h.answerAttach();
      final p = h.sync.send('do it')!;
      h.link.deliver(h.desk.ack(p.cid, why: 'busy'));
      expect(h.view.sends.single.state, SendState.failed);
      expect(h.view.sends.single.why, 'busy');
      // An answer for another chat or message changes nothing.
      h.link.deliver({'ev': 'ui_ack', 'id': 'other', 'cid': p.cid, 'ok': false, 'why': 'gone'});
      expect(h.view.sends.single.why, 'busy');
      h.sync.retry(p.cid);
      expect(h.view.sends.single.state, SendState.sending);
      expect(h.link.ops('ui_send').length, 2);
      expect(h.link.ops('ui_send').map((o) => o['cid']).toSet(), {p.cid});
      // ok:true (the fake bridge) keeps it until the turn comes, without a timeout.
      h.link.deliver(h.desk.ack(p.cid, ok: true));
      h.clock.advance(const Duration(seconds: 25));
      expect(h.view.sends.single.state, SendState.sending);
      h.desk.add(h.desk.userTurn('do it', cid: p.cid));
      h.link.deliver(h.desk.ui(fromIx: 230));
      expect(h.view.sends, isEmpty);
      await h.dispose();
    });

    test('offline: waits, then goes on reconnect with the same cid (after the attach)', () async {
      final h = H();
      await h.open();
      h.answerAttach();
      h.link.goOffline();
      final p = h.sync.send('later')!;
      expect(p.state, SendState.waiting);
      expect(h.link.ops('ui_send'), isEmpty);
      h.clock.advance(const Duration(seconds: 60));
      expect(h.view.sends.single.state, SendState.waiting); // no timeout while offline
      h.link.sent.clear();
      h.link.goOnline();
      expect([for (final o in h.link.sent) o['op']], ['ui_attach', 'ui_send']);
      expect(h.link.last('ui_send')!['cid'], p.cid);
      expect(h.view.sends.single.state, SendState.sending);
      await h.dispose();
    });

    test('computer offline: a send fails at once; Retry waits, goes out when it is back', () async {
      final h = H();
      await h.open();
      h.answerAttach();
      h.link.offline = true;
      h.link.goOffline();
      final p = h.sync.send('while away')!;
      expect(h.view.sends.single.state, SendState.failed);
      expect(h.view.sends.single.why, 'offline');
      expect(h.sync.hasUnsent, isFalse);
      h.sync.retry(p.cid);
      expect(h.view.sends.single.state, SendState.waiting);
      // The next attempt to connect failed too.
      h.link.deliver({'ev': 'offline'});
      expect(h.view.sends.single.state, SendState.failed);
      expect(h.link.ops('ui_send'), isEmpty);
      h.sync.retry(p.cid);
      h.link.offline = false;
      h.link.goOnline();
      expect(h.link.last('ui_send')!['cid'], p.cid);
      expect(h.view.sends.single.state, SendState.sending);
      await h.dispose();
    });

    test('a failed offline send does not go out by itself', () async {
      final h = H();
      await h.open();
      h.answerAttach();
      h.link.offline = true;
      h.link.goOffline();
      h.sync.send('while away');
      h.link.offline = false;
      h.link.goOnline();
      expect(h.link.ops('ui_send'), isEmpty);
      expect(h.view.sends.single.state, SendState.failed);
      await h.dispose();
    });

    test('waiting when the connection attempt fails: failed (offline)', () async {
      final h = H();
      await h.open();
      h.answerAttach();
      h.link.goOffline();
      h.sync.send('just dropped');
      expect(h.view.sends.single.state, SendState.waiting);
      h.link
        ..offline = true
        ..deliver({'ev': 'offline'});
      expect(h.view.sends.single.state, SendState.failed);
      expect(h.view.sends.single.why, 'offline');
      await h.dispose();
    });

    test('in flight when the link drops: sent again on reconnect with the same cid', () async {
      final h = H();
      await h.open();
      h.answerAttach();
      final p = h.sync.send('maybe sent')!;
      h.link.goOffline();
      expect(h.view.sends.single.state, SendState.waiting);
      h.link.goOnline();
      expect(h.link.ops('ui_send').map((o) => o['cid']).toList(), [p.cid, p.cid]);
      await h.dispose();
    });

    test('20 s without the turn or an answer: failed (timeout)', () async {
      final h = H();
      await h.open();
      h.answerAttach();
      h.sync.send('anyone?');
      h.clock.advance(const Duration(seconds: 19));
      expect(h.view.sends.single.state, SendState.sending);
      h.clock.advance(const Duration(seconds: 1));
      expect(h.view.sends.single.state, SendState.failed);
      expect(h.view.sends.single.why, 'timeout');
      // The turn still arriving afterwards resolves it.
      final cid = h.view.sends.single.cid;
      h.desk.add(h.desk.userTurn('anyone?', cid: cid));
      h.link.deliver(h.desk.ui(fromIx: 230));
      expect(h.view.sends, isEmpty);
      await h.dispose();
    });

    test('files on a slow network: the wait is as long as the upload may take', () async {
      final h = H();
      await h.open();
      h.answerAttach();
      h.sync.send('look', files: [SendFile(name: 'a.jpg', mime: 'image/jpeg', data: 'x' * (1024 * 1024))]);
      h.clock.advance(const Duration(seconds: 60)); // 41 s of upload + 20
      expect(h.view.sends.single.state, SendState.sending);
      h.clock.advance(const Duration(seconds: 2));
      expect(h.view.sends.single.why, 'timeout');
      await h.dispose();
    });

    test('in parts: each one that arrives starts the wait again and says how far it is', () async {
      final h = H(proto: 11);
      await h.open();
      final p = h.sync.send('look', files: [SendFile(name: 'a.jpg', mime: 'image/jpeg', data: 'x' * (1024 * 1024))])!;
      for (var i = 1; i <= 16; i++) {
        h.clock.advance(const Duration(seconds: 15));
        h.link.deliver({'ev': 'upload', 'id': 'c1', 'cid': p.cid, 'done': i, 'of': 16});
        expect(h.view.sends.single.state, SendState.sending);
        expect(h.view.sends.single.progress, i / 16);
      }
      h.clock.advance(const Duration(seconds: 20));
      expect(h.view.sends.single.why, 'timeout');
      expect(h.view.sends.single.progress, isNull);
      await h.dispose();
    });

    test('files whose connection breaks again and again wait for Retry', () async {
      final h = H();
      await h.open();
      h.answerAttach();
      final p = h.sync.send('look', files: [const SendFile(name: 'a.jpg', mime: 'image/jpeg', data: 'xx')])!;
      for (var i = 0; i < 2; i++) {
        h.link.goOffline();
        expect(h.view.sends.single.state, SendState.waiting);
        h.link.goOnline();
      }
      h.link.goOffline();
      expect(h.view.sends.single.state, SendState.failed);
      h.link.goOnline();
      expect(h.link.ops('ui_send'), hasLength(3));
      h.sync.retry(p.cid);
      expect(h.view.sends.single.state, SendState.sending);
      h.link.goOffline();
      expect(h.view.sends.single.state, SendState.waiting);
      await h.dispose();
    });

    test('queued while Claude works: one per turn, in order; a late busy answer waits too', () async {
      final h = H(turns: 6);
      await h.open();
      h.answerAttach();
      final busy = {...h.desk.meta, 'busy': true};
      final n = h.desk.n;
      h.link.deliver(h.desk.ui(fromIx: n, meta: busy));
      final a = h.sync.send('one', queue: true)!;
      final b = h.sync.send('two', queue: true)!;
      final c = h.sync.send('three', queue: true)!;
      List<String> sent() => [for (final o in h.link.ops('ui_send')) o['cid'] as String];
      List<SendState> states() => [for (final s in h.view.sends) s.state];
      expect(states(), List.filled(3, SendState.queued));
      expect(sent(), isEmpty);
      expect(h.sync.hasUnsent, isTrue, reason: 'the engine stays when the screen is left');
      h.clock.advance(const Duration(minutes: 5));
      expect(states(), List.filled(3, SendState.queued), reason: 'no timeout');

      // Claude is done: the first only, also when the desktop repeats itself.
      h.link.deliver(h.desk.ui(fromIx: n));
      h.link.deliver(h.desk.ui(fromIx: n));
      expect(sent(), [a.cid]);
      // Its turn starts; the next one waits for the end of it.
      h.desk.add(h.desk.userTurn('one', cid: a.cid));
      h.link.deliver(h.desk.ui(fromIx: n, meta: busy));
      expect(states(), [SendState.queued, SendState.queued]);
      expect(sent(), [a.cid]);

      // Taken back: it never goes.
      h.sync.discard(b.cid);
      h.link.deliver(h.desk.ui(fromIx: n));
      expect(sent(), [a.cid, c.cid]);
      // Someone else was first: it waits again instead of failing.
      h.link.deliver(h.desk.ack(c.cid));
      expect(states(), [SendState.queued]);
      h.link.deliver(h.desk.ui(fromIx: n, meta: busy));
      h.link.deliver(h.desk.ui(fromIx: n));
      expect(sent(), [a.cid, c.cid, c.cid]);
      await h.dispose();
    });

    test('queued while offline: stays until the computer says Claude is done', () async {
      final h = H(turns: 6);
      await h.open();
      h.answerAttach();
      final n = h.desk.n;
      final busy = {...h.desk.meta, 'busy': true};
      h.link.deliver(h.desk.ui(fromIx: n, meta: busy));
      h.sync.send('later', queue: true);
      h.link.goOffline();
      h.link.goOnline();
      expect(h.link.ops('ui_send'), isEmpty);
      h.link.deliver(h.desk.ui(fromIx: n));
      expect(h.link.ops('ui_send').length, 1);
      await h.dispose();
    });

    test('view-only device: nothing is sent', () async {
      final h = H();
      h.link.viewOnly = true;
      await h.open();
      expect(h.sync.send('hi'), isNull);
      expect(h.link.ops('ui_send'), isEmpty);
      await h.dispose();
    });
  });

  group('old desktop (v1)', () {
    test('whole window replaces, paging off, first new user turn with the text resolves a send', () async {
      final h = H();
      await h.open();
      h.link.deliver(h.desk.v1ui());
      expect(h.view.legacy, isTrue);
      expect(isRun(h.view, 190, 229), isTrue);
      expect(h.view.olderAvailable, isTrue);
      await h.sync.loadOlder();
      expect(h.link.ops('ui_page'), isEmpty);
      // Streaming: only the changed turn is new.
      final before = h.view.turns;
      h.desk.grow('!');
      h.link.deliver(h.desk.v1ui(fromIx: 229));
      expect(identical(h.view.turns.first, before.first), isTrue);
      expect(identical(h.view.turns.last, before.last), isFalse);
      // A partial update that does not fit (missed one): asks for the whole chat.
      final attaches = h.link.ops('ui_attach').length;
      h.desk.add(h.desk.replyTurn('x'));
      h.desk.add(h.desk.replyTurn('y'));
      h.link.deliver(h.desk.v1ui(fromIx: 231));
      expect(h.link.ops('ui_attach').length, attaches + 1);
      h.link.deliver(h.desk.v1ui());
      expect(isRun(h.view, 192, 231), isTrue);
      // Send: no cid echo from an old desktop.
      final p = h.sync.send('fix the build')!;
      h.desk.add(h.desk.userTurn('fix the build\n\nAttached file: /tmp/x.png'));
      h.link.deliver(h.desk.v1ui());
      expect(h.view.sends.where((s) => s.cid == p.cid), isEmpty);
      expect(h.view.turns.last.userText, startsWith('fix the build'));
      await h.dispose();
    });
  });

  group('hub', () {
    test('one engine per chat, kept a while after the last screen left', () async {
      final clock = FakeClock();
      final file = StoreFile();
      final store = await file.open(clock: clock);
      final link = FakeLink();
      final hub = ChatSyncHub(store: Future.value(store), linkOf: (_) => link, clock: clock);
      const ref = ChatRef('mac', 'c1');
      final a = hub.acquire(ref);
      final b = hub.acquire(ref);
      expect(identical(a, b), isTrue);
      hub.release(ref);
      hub.release(ref);
      clock.advance(const Duration(seconds: 30));
      expect(identical(hub.acquire(ref), a), isTrue);
      hub.release(ref);
      clock.advance(const Duration(seconds: 61));
      expect(a.closed, isTrue);
      expect(identical(hub.acquire(ref), a), isFalse);
      await hub.dispose();
      await store.close();
      file.delete();
    });

    test('preload: the newest 50 go to the store, nothing stays, and it does not count as opened', () async {
      final clock = FakeClock();
      final file = StoreFile();
      final store = await file.open(clock: clock);
      final link = FakeLink(proto: 10);
      final desk = FakeDesktop('c1', 230, sid: 'sid-1');
      final hub = ChatSyncHub(store: Future.value(store), linkOf: (_) => link, clock: clock);
      const ref = ChatRef('mac', 'c1');
      var done = false;
      final f = hub.preload(ref).then((ok) {
        done = true;
        return ok;
      });
      await settle();
      expect(link.last('ui_attach')!['first'], 10);
      link.deliver({
        'ev': 'ui',
        'id': 'c1',
        'part': true,
        'n': 230,
        'win': [for (final p in desk.win) if ((p[0] as int) >= 220) p],
        'turns': [for (var i = 220; i < 230; i++) desk.stamped(i)],
        'meta': desk.meta,
        'pending': <Json>[],
      });
      for (final before in [220, 200]) {
        await settle();
        expect(done, isFalse);
        expect(link.last('ui_page')!['before'], before);
        link.deliver(desk.page(link.last('ui_page')!));
      }
      expect(await f, isTrue);
      expect(hub.chatKeys, isEmpty);
      expect(link.ops('ui_detach').length, 1);
      final key = (await store.chats()).single;
      expect([for (final t in await store.newest(key, limit: 99)) t.ix], [for (var i = 180; i < 230; i++) i]);
      expect(await store.openedSince(DateTime(2000)), 0);

      // Opened by a screen: there at once, also without the computer.
      link.goOffline();
      final sync = hub.acquire(ref);
      for (var i = 0; i < 20; i++) {
        await settle();
      }
      expect(isRun(sync.view, 180, 229), isTrue);
      expect(await store.openedSince(DateTime(2000)), 1);
      await hub.dispose();
      await store.close();
      file.delete();
    });

    test('preload: opened meanwhile it stays; without an answer it ends', () async {
      final clock = FakeClock();
      final file = StoreFile();
      final store = await file.open(clock: clock);
      final link = FakeLink(proto: 10);
      final hub = ChatSyncHub(store: Future.value(store), linkOf: (_) => link, clock: clock);
      const a = ChatRef('mac', 'c1'), b = ChatRef('mac', 'c2');
      final fa = hub.preload(a), fb = hub.preload(b);
      await settle();
      final sync = hub.acquire(a);
      clock.advance(const Duration(seconds: 26));
      expect((await fa, await fb), (false, false));
      expect(sync.closed, isFalse);
      expect(hub.holds(a), isTrue);
      expect(hub.holds(b), isFalse);
      await hub.dispose();
      await store.close();
      file.delete();
    });
  });

  group('off screen', () {
    test('after 30 s the open chats stop; back in front they catch up; unsent messages go first', () async {
      final clock = FakeClock();
      final file = StoreFile();
      final store = await file.open(clock: clock);
      final link = FakeLink();
      final hub = ChatSyncHub(store: Future.value(store), linkOf: (_) => link, maxParked: 2, clock: clock);
      final desk = FakeDesktop('r', 230);
      const ref = ChatRef('mac', 'r');
      final a = hub.acquire(ref);
      await settle();
      await settle();
      link.deliver(desk.attachReply(link.last('ui_attach')!));
      await a.loadOlder();
      link.deliver(desk.page(link.last('ui_page')!));

      hub.background(true);
      clock.advance(const Duration(seconds: 20));
      hub.background(false);
      clock.advance(const Duration(seconds: 60));
      expect(link.ops('ui_detach'), isEmpty, reason: 'a short look elsewhere');

      final p = a.send('on its way')!;
      hub.background(true);
      clock.advance(const Duration(seconds: 15));
      link.deliver(desk.ack(p.cid, ok: true));
      clock.advance(const Duration(seconds: 16));
      expect(link.ops('ui_detach'), isEmpty);
      desk.add(desk.userTurn('on its way', cid: p.cid));
      link.deliver(desk.ui(fromIx: 230));
      expect(a.hasUnsent, isFalse);
      clock.advance(const Duration(seconds: 30));
      expect(link.ops('ui_detach'), hasLength(1));
      expect(a.view.lowestIx, 160, reason: 'the list keeps its place');

      final asked = link.ops('ui_attach').length;
      hub.background(false);
      expect(link.ops('ui_attach'), hasLength(asked + 1));
      expect(a.parked, isFalse);
      await hub.dispose();
      await store.close();
      file.delete();
    });
  });

  group('memory', () {
    test('parked: detached and silent; back at once, asking only for what is new', () async {
      final clock = FakeClock();
      final file = StoreFile();
      final store = await file.open(clock: clock);
      final links = {for (final c in ['c1', 'c2', 'c3']) c: FakeLink()};
      final hub = ChatSyncHub(store: Future.value(store), linkOf: (c) => links[c]!, maxParked: 2, clock: clock);
      final desk = FakeDesktop('r', 230);
      final link = links['c1']!;
      const ref = ChatRef('c1', 'r');
      final a = hub.acquire(ref);
      await settle();
      await settle();
      link.deliver(desk.attachReply(link.last('ui_attach')!));
      await a.loadOlder();
      link.deliver(desk.page(link.last('ui_page')!));
      expect(isRun(a.view, 160, 229), isTrue);

      hub.release(ref);
      clock.advance(const Duration(seconds: 61));
      expect(a.parked, isTrue);
      expect(a.closed, isFalse);
      expect(link.ops('ui_detach').length, 1);
      expect(isRun(a.view, 180, 229), isTrue, reason: 'only the newest stay');
      expect(hub.holds(ref), isFalse, reason: 'a peek attaches by itself');
      final asked = link.ops('ui_attach').length;
      desk.add(desk.userTurn('new'));
      link
        ..deliver(desk.ui())
        ..goOffline()
        ..goOnline();
      expect(a.view.n, 230);
      expect(link.ops('ui_attach').length, asked);

      expect(identical(hub.acquire(ref), a), isTrue);
      final op = link.last('ui_attach')!;
      expect(link.ops('ui_attach').length, asked + 1);
      expect((op['have'] as List).length, 50);
      link.deliver(desk.attachReply(op));
      expect(isRun(a.view, 180, 230), isTrue);
      // (The one below the window is checked first.)
      link.deliver(desk.page(link.last('ui_page')!));
      // Older ones come from the store.
      final pages = link.ops('ui_page').length;
      await a.loadOlder();
      expect(a.view.lowestIx, 160);
      expect(link.ops('ui_page').length, pages + 1, reason: 'the check of stored turns only');
      expect(link.last('ui_page')!['have'], hasLength(20));
      hub.release(ref);

      // The ones left last stay.
      for (final c in ['c2', 'c3']) {
        hub.acquire(ChatRef(c, 'r'));
        await settle();
        hub.release(ChatRef(c, 'r'));
        clock.advance(const Duration(seconds: 61));
      }
      expect(a.closed, isTrue);
      expect(link.ops('ui_detach').length, 2, reason: 'once each time it was left');
      expect(hub.closeParked(1), isTrue);
      expect(hub.closeParked(1), isFalse);
      expect(hub.chatKeys, {ChatKeys.row('c3', 'r')});
      await hub.dispose();
      await store.close();
      file.delete();
    });

    test('letGo keeps the end, and nothing goes without a store or while a page is on its way', () async {
      final h = H();
      await h.open();
      h.answerAttach();
      await h.sync.loadOlder();
      expect(h.sync.letGo(keep: 60), isFalse, reason: 'a page is on its way');
      h.answerPage();
      expect(h.sync.letGo(keep: 60, from: 165), isTrue);
      expect(isRun(h.view, 165, 229), isTrue);
      expect(h.view.olderAvailable, isTrue);
      expect(h.sync.letGo(keep: 70), isFalse);
      await h.sync.loadOlder();
      expect(h.view.lowestIx, lessThan(165));
      await h.dispose();
    });
  });

  group('size', () {
    Future<ChatStore> filled(FakeClock clock, StoreFile file, int chats) async {
      final store = await file.open(clock: clock);
      for (var c = 0; c < chats; c++) {
        store
          ..putTurns('mac/s:$c', [
            for (var i = 0; i < 10; i++) SyncTurn(ix: i, h: '$i', json: {'d': true, 'u': 'x' * 10000}),
          ])
          ..touch('mac/s:$c');
        clock.advance(const Duration(hours: 1));
        await store.flush();
      }
      return store;
    }

    test('shrink removes whole chats, the oldest first, and the file gets smaller', () async {
      final clock = FakeClock();
      final file = StoreFile();
      final store = await filled(clock, file, 20);
      expect(await store.openedSince(clock.now().subtract(const Duration(hours: 5, minutes: 30))), 5);
      final before = await store.chatBytes();
      expect(before, greaterThan(2000000));
      expect(store.written, greaterThan(1900000));
      store.saveSend(
        'mac/s:1',
        PendingSend(cid: 'u', text: 'not sent', files: const [], state: SendState.waiting, baseN: 0, created: clock.now()),
      );
      expect(await store.shrink(before), 0);
      final size = File(file.path).lengthSync();
      final freed = await store.shrink(before ~/ 2, keep: {'mac/s:0'});
      expect(freed, greaterThan(before ~/ 3));
      expect(await store.chatBytes(), lessThanOrEqualTo(before ~/ 2));
      final left = await store.chats();
      expect(left, containsAll(['mac/s:0', 'mac/s:1', 'mac/s:19']), reason: 'open, not sent, newest');
      expect(left, isNot(contains('mac/s:2')));
      expect(await store.turnCount('mac/s:19'), 10);
      expect(File(file.path).lengthSync(), lessThan(size * 2 ~/ 3));
      // And again, now that the file can shrink by itself.
      await store.shrink(0);
      expect(await store.chats(), ['mac/s:1']);
      expect(File(file.path).lengthSync(), lessThan(size ~/ 4));
      await store.close();
      file.delete();
    });
  });

  group('review fixes', () {
    test('a page older than a rewind does not bring the removed turns back', () async {
      final h = H();
      await h.open();
      h.answerAttach();
      await h.sync.loadOlder();
      final pageOp = h.link.last('ui_page')!;
      final stale = h.desk.page(pageOp); // answered before the rewind, delivered after
      h.desk.rewind(150);
      h.link.deliver(h.desk.ui());
      expect(h.view.n, 150);
      expect(h.view.highestIx, 149);
      h.link.deliver(stale);
      expect(h.view.n, 150);
      expect(h.view.highestIx, 149);
      expect(ixs(h.view).toSet().length, h.view.turns.length);
      expect(ixs(h.view).every((ix) => ix < 150), isTrue);
      await h.dispose();
    });

    test('a rewind below the window while no phone watched: stored turns are corrected on scroll', () async {
      final h = H();
      await h.open();
      h.answerAttach();
      await h.sync.loadOlder();
      h.answerPage();
      expect(isRun(h.view, 160, 229), isTrue);
      await h.reopenStore();
      // Meanwhile the chat was rewound to 150 and grew back to 230 with other turns.
      h.desk.rewind(150);
      for (var i = 150; i < 230; i++) {
        h.desk.add(h.desk.replyTurn('new $i'));
      }
      h.link.sent.clear();
      await h.open();
      expect(isRun(h.view, 180, 229), isTrue); // the stale copy shows at once
      h.answerAttach();
      expect(isRun(h.view, 180, 229), isTrue);
      await h.sync.loadOlder(); // stored 160..179, all stale
      expect(isRun(h.view, 160, 229), isTrue);
      expect(h.view.loadingOlder, isFalse);
      final check = h.link.last('ui_page')!;
      expect(check['before'], 180);
      final page = h.desk.page(check);
      expect((page['turns'] as List).length, 20);
      h.link.deliver(page);
      expect(isRun(h.view, 160, 229), isTrue);
      for (final t in h.view.turns) {
        expect(t.h, h.desk.hashOf(t.ix));
      }
      await h.store.flush();
      final again = await h.store.before(h.sync.chatKey, 180, limit: 20);
      for (final t in again) {
        expect(t.h, h.desk.hashOf(t.ix));
      }
      await h.dispose();
    });

    test('scrolling past the store while a check is on its way: the page is asked right after it', () async {
      final h = H();
      await h.open();
      h.answerAttach();
      await h.sync.loadOlder();
      h.answerPage();
      await h.reopenStore();
      h.link.sent.clear();
      await h.open();
      h.answerAttach();
      await h.sync.loadOlder(); // store hit 160..179, check before=180 goes out
      expect(h.link.ops('ui_page').length, 1);
      await h.sync.loadOlder(); // store miss: waits for the check
      expect(h.view.loadingOlder, isTrue);
      expect(h.link.ops('ui_page').length, 1);
      h.answerPage(); // the check
      await settle();
      expect(h.link.ops('ui_page').length, 2);
      expect(h.link.last('ui_page')!['before'], 160);
      expect(h.view.loadingOlder, isTrue);
      h.answerPage();
      expect(isRun(h.view, 140, 229), isTrue);
      expect(h.view.loadingOlder, isFalse);
      await h.dispose();
    });

    test('a reconnect drops a check on its way and checks again after the attach', () async {
      final h = H();
      await h.open();
      h.answerAttach();
      await h.sync.loadOlder();
      h.answerPage();
      await h.reopenStore();
      h.link.sent.clear();
      await h.open();
      h.answerAttach();
      await h.sync.loadOlder();
      expect(h.link.ops('ui_page').length, 1);
      h.link.goOffline();
      h.desk.restart(); // the desktop restarted while the phone was away
      h.link.sent.clear();
      h.link.goOnline();
      expect(h.link.ops('ui_page'), isEmpty); // not resent: hashes may all be new
      expect(h.link.ops('ui_attach').length, 1);
      h.answerAttach();
      final check = h.link.last('ui_page')!;
      expect(check['before'], 180);
      h.answerPage();
      expect(isRun(h.view, 160, 229), isTrue);
      for (final t in h.view.turns) {
        expect(t.h, h.desk.hashOf(t.ix));
      }
      expect(h.view.loadingOlder, isFalse);
      await h.dispose();
    });

    test('a check asks only for the shown turns below the confirmed window', () async {
      final h = H();
      await h.open();
      h.answerAttach();
      for (var i = 0; i < 10; i++) {
        h.desk.add(h.desk.userTurn('more $i'));
        h.link.deliver(h.desk.ui(fromIx: h.desk.n - 1));
      }
      expect(isRun(h.view, 180, 239), isTrue);
      expect(h.link.ops('ui_page'), isEmpty); // all of it came this session
      h.link.goOffline();
      h.link.sent.clear();
      h.link.goOnline();
      h.answerAttach(); // window 190..239 matches; 180..189 not covered by it
      final check = h.link.last('ui_page')!;
      expect(check['before'], 190);
      expect(check['n'], 10);
      expect((check['have'] as List).length, 10);
      final page = h.desk.page(check);
      expect(page['turns'], isEmpty);
      h.link.deliver(page);
      expect(isRun(h.view, 180, 239), isTrue);
      expect(h.link.ops('ui_page').length, 1);
      await h.dispose();
    });
  });

  group('in parts (companion proto 10)', () {
    /// What `shape.rs` sends for the window of [d] from [lo] on.
    Json part(FakeDesktop d, int lo, List<Json> turns, {Json? extra}) => {
      'ev': 'ui',
      'id': d.id,
      'part': true,
      'n': d.n,
      'win': [for (final p in d.win) if ((p[0] as int) >= lo) p],
      'turns': turns,
      ...?extra,
    };
    Json opening(H h, {int first = 10}) {
      final have = {for (final p in h.link.last('ui_attach')!['have'] as List) (p as List)[0]: p[1]};
      final lo = max(0, h.desk.n - first);
      return part(h.desk, lo, [
        for (var i = lo; i < h.desk.n; i++)
          if (have[i] != h.desk.hashOf(i)) h.desk.stamped(i),
      ], extra: {'meta': h.desk.meta, 'pending': <Json>[]});
    }

    test('opens with 10, then 20 and 20 by themselves, then 20 per scroll', () async {
      final h = H(proto: 10);
      await h.open();
      expect(h.link.last('ui_attach')!['first'], 10);
      h.link.deliver(opening(h));
      expect(isRun(h.view, 220, 229), isTrue);
      expect(h.view.loadingOlder, isFalse, reason: 'no spinner for what comes by itself');
      expect(h.link.last('ui_page'), containsPair('before', 220));
      expect(h.link.last('ui_page')!['n'], 20);
      h.answerPage();
      expect(isRun(h.view, 200, 229), isTrue);
      h.answerPage();
      expect(isRun(h.view, 180, 229), isTrue);
      expect(h.link.ops('ui_page').length, 2);
      await h.sync.loadOlder();
      expect(h.view.loadingOlder, isTrue);
      expect([h.link.last('ui_page')!['before'], h.link.last('ui_page')!['n']], [180, 20]);
      h.answerPage();
      expect(isRun(h.view, 160, 229), isTrue);
      expect(h.link.ops('ui_page').length, 3);
      await h.dispose();
    });

    test('a kept copy: shown in steps; what is the same is only checked', () async {
      final h = H(proto: 10, sid: 's');
      await h.open();
      h.link.deliver(opening(h));
      h.answerPage();
      h.answerPage();
      await h.reopenStore();
      h.link.sent.clear();
      await h.open();
      expect({for (final v in h.emitted) if (v.turns.isNotEmpty) v.turns.length}, {10, 30, 50});
      final shown = h.view.turns;
      h.link.deliver(opening(h));
      expect(h.link.last('ui_page')!['have'], hasLength(20));
      h.answerPage();
      h.answerPage();
      expect(identical(h.view.turns, shown), isTrue);
      expect(h.link.ops('ui_page').length, 2);
      await h.dispose();
    });

    test('much was written meanwhile: the newest at once, then the rest up to the kept copy', () async {
      final h = H(proto: 10);
      await h.open();
      h.link.deliver(opening(h));
      h.answerPage();
      h.answerPage();
      h.link.goOffline();
      for (var i = 230; i < 260; i++) {
        h.desk.add(h.desk.replyTurn('later $i'));
      }
      h.link.goOnline();
      h.link.deliver(opening(h));
      expect(isRun(h.view, 250, 259), isTrue);
      h.answerPage(); // 230..249
      expect(isRun(h.view, 180, 259), isTrue);
      h.answerPage(); // 210..229, all the same
      h.answerPage(); // what is shown below: checked too
      h.answerPage();
      expect(h.link.last('ui_page')!['before'], 190);
      expect(h.link.ops('ui_page').length, 2 + 4);
      await h.dispose();
    });

    test('a change comes as steps; rows that did not change stay the same objects', () async {
      final h = H(proto: 10, turns: 2);
      await h.open();
      h.desk.turns[1] = {
        ...h.desk.turns[1],
        'd': false,
        'rows': [
          {'t': 'text', 'x': 'one'},
          {'t': 'text', 'x': 'tw'},
        ],
      };
      h.link.deliver(opening(h));
      final was = h.view.turns.last;
      final b = h.desk.hashOf(1);
      h.desk.grow('o');
      final steps = [
        [['rows', 1, 'x'], 1, 'o'],
      ];
      h.link.deliver(
        part(h.desk, 0, [
          {'ix': 1, 'h': h.desk.hashOf(1), 'b': b, 'p': steps},
        ], extra: {
          'mp': [
            [['busy'], 0, true],
          ],
        }),
      );
      final now = h.view.turns.last;
      expect(now.json['rows'][1]['x'], 'two');
      expect(was.json['rows'][1]['x'], 'tw', reason: 'the version before stays as it was');
      expect(identical(now.json['rows'][0], was.json['rows'][0]), isTrue);
      expect(now.h, h.desk.hashOf(1));
      expect([h.view.meta!['busy'], h.view.meta!['mode']], [true, 'default']);

      // Steps on a version that is not here: left out, and the turn is asked for.
      h.clock.advance(const Duration(seconds: 5));
      final asked = h.link.ops('ui_attach').length;
      h.desk.grow('!');
      h.link.deliver(
        part(h.desk, 0, [
          {'ix': 1, 'h': h.desk.hashOf(1), 'b': 'other', 'p': steps},
        ]),
      );
      expect(h.view.turns.last.json['rows'][1]['x'], 'two');
      expect(h.link.ops('ui_attach').length, asked + 1);
      h.link.deliver(opening(h));
      expect(h.view.turns.last.json['rows'][1]['x'], 'two!');
      await h.dispose();
    });

    test('questions stay until told otherwise', () async {
      final h = H(proto: 10, turns: 1);
      await h.open();
      h.link.deliver(opening(h)..['pending'] = [{'r': 'q1', 'n': 'Bash'}]);
      expect(h.view.pending, hasLength(1));
      h.link.deliver(part(h.desk, 0, const []));
      expect(h.view.pending, hasLength(1));
      h.link.deliver(part(h.desk, 0, const [], extra: {'pending': <Json>[]}));
      expect(h.view.pending, isEmpty);
      await h.dispose();
    });

    test('a very long turn: in part, whole when asked, and kept that way', () async {
      final h = H(proto: 10, turns: 1, sid: 's');
      final rows = [for (var i = 0; i < 6; i++) {'t': 'text', 'x': 'row $i'}];
      h.desk.turns[0] = {...h.desk.turns[0], 'rows': rows};
      final cut = {...h.desk.stamped(0), 'rows': rows.sublist(4), 'cut': 4};
      await h.open();
      h.link.deliver(part(h.desk, 0, [cut], extra: {'meta': h.desk.meta, 'pending': <Json>[]}));
      expect(h.view.turns.single.cut, 4);
      await h.reopenStore();
      await h.open();
      expect(h.link.last('ui_attach')!['have'], [[0, h.desk.hashOf(0), 4]]);
      final last = h.view.turns.single.json['rows'][1];

      final whole = h.sync.loadWhole(0);
      expect(identical(h.sync.loadWhole(0), whole), isTrue, reason: 'asked once');
      expect(h.link.last('ui_page'), {'op': 'ui_page', 'id': 'c1', 'before': 1, 'n': 1, 'have': [], 'whole': true});
      h.answerPage();
      expect(await whole, isTrue);
      expect(h.view.turns.single.cut, 0);
      expect(h.view.turns.single.json['rows'], hasLength(6));
      expect(identical(h.view.turns.single.json['rows'][5], last), isTrue, reason: 'the same row, counted from the first');
      // The part again (a check): what is here is more.
      h.link.deliver(part(h.desk, 0, [cut]));
      expect(h.view.turns.single.cut, 0);
      await h.reopenStore();
      await h.open();
      expect(h.view.turns.single.cut, 0);
      await h.dispose();
    });

    test('a whole turn that does not come: false after a while, or when the connection drops', () async {
      final h = H(proto: 10, turns: 1);
      await h.open();
      h.link.deliver(part(h.desk, 0, [{...h.desk.stamped(0), 'cut': 4}]));
      final a = h.sync.loadWhole(0);
      h.clock.advance(ChatSync.pageTimeout);
      expect(await a, isFalse);
      final b = h.sync.loadWhole(0);
      h.link.goOffline();
      expect(await b, isFalse);
      expect(await h.sync.loadWhole(0), isFalse, reason: 'not connected');
      expect(await h.sync.loadWhole(7), isFalse, reason: 'no such turn');
      await h.dispose();
    });
  });

  // ---------------------------------------------------------------- wave 3

  group('wave 3: actions, slash commands, steps, pictures', () {
    Future<ChatStore> noStore() => Future<ChatStore>.error(StateError('no store'))..ignore();

    Future<(ChatSync, FakeLink, FakeClock, FakeDesktop)> engine({bool viewOnly = false}) async {
      final link = FakeLink(viewOnly: viewOnly);
      final clock = FakeClock();
      final desk = FakeDesktop('c1', 4);
      final sync = ChatSync(link: link, store: noStore(), computer: 'mac', rowId: 'c1', clock: clock);
      await sync.open();
      link.deliver(desk.attachReply(link.last('ui_attach')!));
      return (sync, link, clock, desk);
    }

    test('allow / deny send the CHAT-1 shapes; the reason is cut to 2000', () async {
      final (sync, link, _, _) = await engine();
      expect(sync.allow('p1'), isTrue);
      sync.allow('p1', always: true);
      sync.allow('p2', mode: 'acceptEdits');
      sync.allow('p3', answers: {'Which?': 'a, b', 'Where?': 'here'});
      sync.deny('p1');
      sync.deny('p1', message: '  not now ');
      sync.deny('p1', message: 'x' * 2500);
      final ops = [...link.ops('ui_allow'), ...link.ops('ui_deny')];
      expect(ops.sublist(0, 6), [
        {'op': 'ui_allow', 'req': 'p1', 'id': 'c1'},
        {'op': 'ui_allow', 'req': 'p1', 'always': true, 'id': 'c1'},
        {'op': 'ui_allow', 'req': 'p2', 'mode': 'acceptEdits', 'id': 'c1'},
        {'op': 'ui_allow', 'req': 'p3', 'answers': {'Which?': 'a, b', 'Where?': 'here'}, 'id': 'c1'},
        {'op': 'ui_deny', 'req': 'p1', 'id': 'c1'},
        {'op': 'ui_deny', 'req': 'p1', 'message': 'not now', 'id': 'c1'},
      ]);
      expect((ops[6]['message'] as String).length, ChatSync.maxDenyMessage);
      await sync.close();
    });

    test('a device that may only look sends no action', () async {
      final (sync, link, _, _) = await engine(viewOnly: true);
      expect(sync.allow('p1'), isFalse);
      expect(sync.deny('p1'), isFalse);
      expect(sync.interrupt(), isFalse);
      expect(sync.setEffort('high'), isFalse);
      expect(link.ops('ui_allow'), isEmpty);
      await sync.close();
    });

    test('effort / model / mode / interrupt ops', () async {
      final (sync, link, _, _) = await engine();
      sync.setEffort('high');
      sync.setEffort('ultracode', on: true);
      sync.setModel('opus');
      sync.setMode('plan');
      sync.interrupt();
      expect(link.ops('ui_effort'), [
        {'op': 'ui_effort', 'level': 'high', 'id': 'c1'},
        {'op': 'ui_effort', 'level': 'ultracode', 'on': true, 'id': 'c1'},
      ]);
      expect(link.last('ui_model')!['model'], 'opus');
      expect(link.last('ui_mode')!['mode'], 'plan');
      expect(link.last('ui_interrupt'), {'op': 'ui_interrupt', 'id': 'c1'});
      await sync.close();
    });

    test('cmds are parsed into commands and kept when a later event has none', () async {
      final (sync, link, _, desk) = await engine();
      link.deliver({
        ...desk.ui(fromIx: desk.n),
        'cmds': [
          ['compact', 'Clear history, keep a summary'],
          ['/review', 'Review the changes'],
          'init',
          ['', 'no name'],
        ],
      });
      expect(sync.view.commands, const [
        SlashCommand('compact', 'Clear history, keep a summary'),
        SlashCommand('review', 'Review the changes'),
        SlashCommand('init'),
      ]);
      final before = sync.view.commands;
      link.deliver(desk.ui(fromIx: desk.n));
      expect(identical(sync.view.commands, before), isTrue);
      await sync.close();
    });

    test('ui_steps: one request, the answer is kept; lost answers are asked again every 4 s, 3 tries', () async {
      final (sync, link, clock, _) = await engine();
      sync.loadSteps('t9', 'a1', tc: 12);
      expect(link.ops('ui_steps'), [
        {'op': 'ui_steps', 'id': 'c1', 'tool': 't9', 'agent': 'a1'},
      ]);
      // Asked again by the screen within 4 s: nothing more goes.
      sync.loadSteps('t9', 'a1', tc: 12);
      expect(link.ops('ui_steps').length, 1);
      expect(sync.view.stepAsks['t9:a1']!.tries, 1);
      clock.advance(const Duration(seconds: 4));
      expect(link.ops('ui_steps').length, 2);
      clock.advance(const Duration(seconds: 4));
      expect(link.ops('ui_steps').length, 3);
      clock.advance(const Duration(seconds: 4));
      expect(link.ops('ui_steps').length, 3, reason: 'at most 3 tries');
      expect(sync.view.stepAsks['t9:a1']!.failed, isTrue);
      // Opened again: the tries start over, and the answer is kept.
      sync.loadSteps('t9', 'a1', tc: 12, again: true);
      expect(link.ops('ui_steps').length, 4);
      link.deliver({
        'ev': 'ui_steps',
        'id': 'c1',
        'tool': 't9',
        'agent': 'a1',
        'count': 412,
        'steps': [for (var i = 0; i < 400; i++) 'step $i'],
      });
      final got = sync.view.steps['t9:a1']!;
      expect(got.count, 412);
      expect(got.steps.length, 400);
      expect(got.leftOut, 12);
      expect(got.tc, 12);
      expect(sync.view.stepAsks, isEmpty);
      // Same tool count: not asked again; a running agent that moved on is.
      sync.loadSteps('t9', 'a1', tc: 12);
      expect(link.ops('ui_steps').length, 4);
      sync.loadSteps('t9', 'a1', tc: 13);
      expect(link.ops('ui_steps').length, 5);
      clock.advance(const Duration(seconds: 30));
      await sync.close();
    });

    test('ui_steps for another chat or agent is ignored; a reconnect lets asks go again', () async {
      final (sync, link, clock, _) = await engine();
      sync.loadSteps('t9', 'a1');
      link.deliver({'ev': 'ui_steps', 'id': 'other', 'tool': 't9', 'agent': 'a1', 'count': 1, 'steps': ['x']});
      link.deliver({'ev': 'ui_steps', 'id': 'c1', 'tool': 't9', 'agent': 'a2', 'count': 1, 'steps': ['y']});
      expect(sync.view.steps.containsKey('t9:a1'), isFalse);
      expect(sync.view.steps['t9:a2']!.steps, ['y']);
      link.goOffline();
      link.goOnline();
      expect(sync.view.stepAsks, isEmpty);
      sync.loadSteps('t9', 'a1');
      expect(link.ops('ui_steps').length, 2);
      clock.advance(const Duration(seconds: 30));
      await sync.close();
    });

    test('ui_pic: the answer resolves; another type is refused', () async {
      final (sync, link, _, _) = await engine();
      final f = sync.loadPicture('k0_2', 0);
      expect(link.last('ui_pic'), {'op': 'ui_pic', 'id': 'c1', 'k': 'k0_2', 'n': 0});
      // The same picture asked twice shares one request.
      final f2 = sync.loadPicture('k0_2', 0);
      expect(link.ops('ui_pic').length, 1);
      link.deliver({'ev': 'ui_pic', 'id': 'c1', 'k': 'k0_2', 'n': 0, 'mime': 'image/png', 'data': 'AQID'});
      expect(await f, [1, 2, 3]);
      expect(await f2, [1, 2, 3]);

      final g = sync.loadPicture('k0_2', 1);
      link.deliver({'ev': 'ui_pic', 'id': 'c1', 'k': 'k0_2', 'n': 1, 'mime': 'text/html', 'data': 'AQID'});
      await expectLater(g, throwsA(isA<PictureError>().having((e) => e.code, 'code', 'type')));
      await sync.close();
    });

    test('ui_pic: asked again after 5 s, given up after 10 s; offline fails at once', () async {
      final (sync, link, clock, _) = await engine();
      final f = sync.loadPicture('k0_2', 0);
      var failed = false;
      unawaited(f.catchError((Object e) {
        failed = e is PictureError && e.code == 'timeout';
        return Uint8List(0);
      }));
      clock.advance(const Duration(seconds: 5));
      expect(link.ops('ui_pic').length, 2);
      clock.advance(const Duration(seconds: 4));
      await Future<void>.delayed(Duration.zero);
      expect(failed, isFalse);
      clock.advance(const Duration(seconds: 1));
      await Future<void>.delayed(Duration.zero);
      expect(failed, isTrue);
      expect(link.ops('ui_pic').length, 2);

      link.online = false;
      await expectLater(sync.loadPicture('k0_2', 0), throwsA(isA<PictureError>().having((e) => e.code, 'code', 'offline')));
      await sync.close();
    });
  });
}
