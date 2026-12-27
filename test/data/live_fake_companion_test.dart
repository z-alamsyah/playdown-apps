// Against a real companion and the fake desktop (playdown-remote
// tests/fake_up.sh). Skipped unless PD_FAKE_WS is set to the printed ws URL:
//
//   PD_FAKE_WS='ws://127.0.0.1:PORT/ws?token=TOKEN' PD_FAKE_DIR=/tmp/pdr-fake.X \
//     flutter test test/data/live_fake_companion_test.dart
//
// PD_FAKE_DIR (optional) is the fake's folder: with it the busy switch is tried too.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/data/sync/chat_sync.dart';
import 'package:playdown_mobile/data/sync/models.dart';

import 'support.dart';

Future<void> until(bool Function() ok, {Duration timeout = const Duration(seconds: 10), String what = ''}) async {
  final end = DateTime.now().add(timeout);
  while (!ok()) {
    if (DateTime.now().isAfter(end)) fail('timed out waiting for $what');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  final url = Platform.environment['PD_FAKE_WS'];
  final dir = Platform.environment['PD_FAKE_DIR'];
  final oldUrl = Platform.environment['PD_FAKE_OLD_WS'];

  test('chat sync v2 against the fake companion', () async {
    // The test binding answers every HTTP request with 400; this test needs the real network.
    HttpOverrides.global = null;
    final u = Uri.parse(url!);
    final target = LinkTarget(host: u.host, port: u.port, token: u.queryParameters['token']!);
    if (dir != null) {
      File('$dir/cmd').writeAsStringSync('busy off\n');
      await until(() => !File('$dir/cmd').existsSync(), what: 'busy off');
    }
    final link = PdLink()..connect(target);
    await until(() => link.online && link.proto > 0, what: 'hello');
    expect(link.proto, greaterThanOrEqualTo(3));

    final file = StoreFile();
    final store = await file.open();
    var sync = ChatSync(link: link, store: Future.value(store), computer: 'fake', rowId: 'c1');
    var emits = 0;
    var sub = sync.views.listen((_) => emits++);
    await sync.open();
    await until(() => sync.view.seen && sync.view.turns.length >= 50, what: 'window');
    final n = sync.view.n!;
    expect(isRun(sync.view, n - 50, n - 1), isTrue);
    expect(sync.chatKey, contains('/s:')); // keyed by meta.sid

    // Page to the very top.
    while (!sync.view.atTop) {
      final lo = sync.view.lowestIx!;
      await sync.loadOlder();
      await until(() => !sync.view.loadingOlder && sync.view.lowestIx! < lo, what: 'page below $lo');
      expect(isRun(sync.view, sync.view.lowestIx!, sync.view.highestIx!), isTrue);
    }
    expect(sync.view.lowestIx, 0);

    // Instant send, confirmed by the turn with its cid.
    final p = sync.send('hello from the data layer test')!;
    expect(sync.view.sends.single.state, SendState.sending);
    await until(() => sync.view.sends.isEmpty, what: 'cid echo');
    final mine = sync.view.turns.where((t) => t.cid == p.cid).toList();
    expect(mine.length, 1);
    await until(() => sync.view.meta?['busy'] != true, timeout: const Duration(seconds: 15), what: 'reply done');

    if (dir != null) {
      // The fake's busy switch refuses sends without changing meta (read every 0.5 s).
      File('$dir/cmd').writeAsStringSync('busy on\n');
      await until(() => !File('$dir/cmd').existsSync(), what: 'busy on');
      final q = sync.send('while busy')!;
      await until(() => sync.view.sends.single.state == SendState.failed, what: 'busy ack');
      expect(sync.view.sends.single.why, 'busy');
      File('$dir/cmd').writeAsStringSync('busy off\n');
      await until(() => !File('$dir/cmd').existsSync(), what: 'busy off');
      sync.retry(q.cid);
      await until(() => sync.view.sends.isEmpty, what: 'retry echo');
      expect(sync.view.turns.where((t) => t.cid == q.cid).length, 1);
      await until(() => sync.view.meta?['busy'] != true, timeout: const Duration(seconds: 15), what: 'reply done');
    }

    // Reopen: the cached copy shows at once; the attach brings nothing new.
    final held = sync.view.turns.length;
    await sub.cancel();
    await sync.close();
    sync = ChatSync(link: link, store: Future.value(store), computer: 'fake', rowId: 'c1');
    emits = 0;
    sub = sync.views.listen((_) => emits++);
    await sync.open();
    expect(sync.view.turns.length, 50);
    expect(held, greaterThan(50));
    await until(() => sync.view.seen, what: 'attach reply');
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(isRun(sync.view, sync.view.lowestIx!, sync.view.highestIx!), isTrue);
    expect(emits, lessThanOrEqualTo(6)); // loaded in three steps, seen (+ meta)
    await sub.cancel();
    await sync.close();
    await store.close();
    file.delete();
    link.dispose();
  }, skip: url == null ? 'PD_FAKE_WS not set' : false, timeout: const Timeout(Duration(minutes: 2)));

  test('old desktop (FAKE_OLD_DESKTOP=1): whole window, no paging, text fallback confirms a send', () async {
    HttpOverrides.global = null;
    final u = Uri.parse(oldUrl!);
    final link = PdLink()..connect(LinkTarget(host: u.host, port: u.port, token: u.queryParameters['token']!));
    await until(() => link.online && link.proto > 0, what: 'hello');
    final file = StoreFile();
    final store = await file.open();
    final sync = ChatSync(link: link, store: Future.value(store), computer: 'old', rowId: 'c1');
    await sync.open();
    await until(() => sync.view.seen, what: 'window');
    expect(sync.view.legacy, isTrue);
    expect(sync.view.turns.length, 40);
    final before = link.status;
    await sync.loadOlder();
    expect(sync.view.loadingOlder, isFalse);
    expect(link.status.state, before.state);
    final p = sync.send('old desktop hello')!;
    await until(() => sync.view.sends.isEmpty, what: 'fallback confirm');
    expect(sync.view.turns.where((t) => t.userText?.startsWith('old desktop hello') ?? false).length, 1);
    expect(p.cid, isNotEmpty);
    await sync.close();
    await store.close();
    file.delete();
    link.dispose();
  }, skip: oldUrl == null ? 'PD_FAKE_OLD_WS not set' : false, timeout: const Timeout(Duration(minutes: 1)));
}
