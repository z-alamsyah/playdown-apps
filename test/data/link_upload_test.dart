// Big messages on a slow network (companion proto 11), and how often a
// computer kept in the background is asked whether it is there.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/link/link.dart';

import '../features/background/support.dart';

void main() {
  late FakeClock clock;
  late FakeServer server;
  late LinkHub hub;
  final c = computer('a');

  setUp(() {
    clock = FakeClock();
    server = FakeServer();
    hub = LinkHub(opener: server.open, clock: clock);
  });
  tearDown(() => hub.dispose());

  Future<PdLink> up(int proto) async {
    hub.connect('a', targetOf(c));
    await settle();
    server.of('a')!.say({'ev': 'hello', 'proto': proto});
    server.of('a')!.sent.clear();
    return hub.link('a');
  }

  List<Map<String, dynamic>> sent(String op) => [
    for (final t in server.of('a')!.sent)
      if (jsonDecode(t) case final Map<String, dynamic> m when m['op'] == op) m,
  ];

  Map<String, Object?> message(String cid, int size) => {
    'op': 'ui_send',
    'id': 'c1',
    'cid': cid,
    'files': [
      {'data': 'x' * size},
    ],
  };

  test('goes in parts, four on their way; the rest of the app is not held up', () async {
    final link = await up(11);
    final seen = <String>[];
    link.on('upload', (e) => seen.add('${e['cid']} ${e['done']}/${e['of']}'));
    final m = message('m1', 6 * PdLink.partSize);
    expect(link.send(m), isTrue);
    // A later message of the same chat waits behind it, other ops do not.
    link.send({'op': 'ui_send', 'id': 'c1', 'cid': 'm2', 'text': 'and this'});
    link.send({'op': 'ui_interrupt', 'id': 'c1'});
    expect(sent('part'), hasLength(PdLink.partsOut));
    expect(sent('ui_send'), isEmpty);
    expect(sent('ui_interrupt'), hasLength(1));

    var answered = 0;
    while (answered < sent('part').length) {
      final p = sent('part')[answered++];
      server.of('a')!.say({'ev': 'part', 'k': p['k'], 'i': p['i']});
      expect(sent('part').length - answered, lessThanOrEqualTo(PdLink.partsOut));
    }
    final parts = sent('part');
    final keys = {for (final p in parts) p['k']};
    expect(keys, hasLength(2));
    String whole(Object? k) => [for (final p in parts) if (p['k'] == k) p['d']].join();
    expect(jsonDecode(whole(keys.first)), m);
    expect(jsonDecode(whole(keys.last))['cid'], 'm2');
    expect(seen.first, 'm1 1/7');
    expect(seen.where((s) => s.startsWith('m1')).last, 'm1 7/7');
    expect(seen.last, 'm2 1/1');
  });

  test('a dropped connection forgets the parts; one refused is said', () async {
    final link = await up(11);
    final refused = <Object?>[];
    link.on('upload', (e) => e['ok'] == false ? refused.add(e['cid']) : null);
    link.send(message('m1', 9 * PdLink.partSize));
    final k = sent('part').first['k'];
    server.of('a')!.say({'ev': 'part', 'k': k, 'ok': false});
    expect(refused, ['m1']);
    link.send(message('m2', 9 * PdLink.partSize));
    server.of('a')!.onClosed();
    clock.advance(const Duration(seconds: 2));
    await settle();
    server.of('a')!.say({'ev': 'hello', 'proto': 11});
    expect(sent('part'), isEmpty, reason: 'the chat sends it again');
  });

  test('an older companion: in one piece, and its silence meanwhile is not a dead link', () async {
    final link = await up(10);
    server.of('a')!.autoPong = false;
    link.send(message('m1', 2 * 1024 * 1024)); // about 82 s at 25 KB/s
    expect(sent('part'), isEmpty);
    expect(sent('ui_send'), hasLength(1));
    clock.advance(const Duration(seconds: 80));
    expect(server.opened('a'), 1);
    clock.advance(const Duration(seconds: 60));
    await settle();
    expect(server.opened('a'), 2, reason: 'now it is');
  });

  test('kept in the background: asked every 2 minutes, and says so; at once again in front', () async {
    final link = await up(11);
    hub.paused(keep: {'a'});
    final sock = server.of('a')!;
    expect(sock.sent.last, '{"op":"ping","every":120}');
    final before = sock.pings;
    clock.advance(const Duration(minutes: 20));
    expect(sock.pings - before, 10);
    expect(server.opened('a'), 1);

    hub.resumed();
    expect(sock.sent.last, '{"op":"ping","every":15}');
    final front = sock.pings;
    clock.advance(const Duration(minutes: 1));
    expect(sock.pings - front, 4);
    expect(link.online, isTrue);
  });

  test('proto 12: off screen is said too, and that it is over', () async {
    await up(12);
    hub.paused(keep: {'a'});
    expect(server.of('a')!.sent.last, '{"op":"ping","every":120,"quiet":true}');
    // Also on a new connection.
    server.of('a')!.onClosed();
    clock.advance(const Duration(seconds: 2));
    await settle();
    server.of('a')!.say({'ev': 'hello', 'proto': 12});
    expect(server.of('a')!.sent.last, '{"op":"ping","every":120,"quiet":true}');
    hub.resumed();
    expect(server.of('a')!.sent.last, '{"op":"ping","every":15}');
  });

  test('back in the background, greeted at once: how often it asks is still said', () async {
    await up(12);
    hub.paused(keep: {'a'});
    server.greeting = {'ev': 'hello', 'proto': 12};
    server.of('a')!.onClosed();
    clock.advance(const Duration(seconds: 2));
    await settle();
    expect(server.opened('a'), 2);
    expect(server.of('a')!.sent, ['{"op":"sessions"}', '{"op":"ping","every":120,"quiet":true}']);
  });

  test('a computer that is off: tried once a minute off screen, at once in front', () async {
    await up(12);
    Future<int> tries(Duration d) async {
      final before = server.attempts;
      for (var i = 0; i < d.inSeconds; i++) {
        clock.advance(const Duration(seconds: 1));
        await settle();
      }
      return server.attempts - before;
    }

    hub.paused(keep: {'a'});
    server.dead.add('a');
    server.of('a')!.onClosed();
    await tries(const Duration(minutes: 3));
    expect(await tries(const Duration(minutes: 10)), inInclusiveRange(9, 10));
    final before = server.attempts;
    hub.resumed();
    await settle();
    expect(server.attempts, before + 1);
    expect(await tries(const Duration(minutes: 2)), greaterThanOrEqualTo(11));
  });

  test('silent in the background: noticed after a while', () async {
    await up(11);
    hub.paused(keep: {'a'});
    server.of('a')!.autoPong = false;
    clock.advance(const Duration(minutes: 5));
    expect(server.opened('a'), 1);
    clock.advance(const Duration(minutes: 3));
    await settle();
    expect(server.opened('a'), 2);
  });
}
