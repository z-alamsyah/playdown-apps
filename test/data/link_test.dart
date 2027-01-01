import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/link/io_socket.dart';
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/data/sync/models.dart';

import 'support.dart';

class FakeSock implements LinkSocket {
  FakeSock(this.addr, this.onText, this.onClosed);

  final String addr;
  final void Function(String) onText;
  final void Function() onClosed;
  final List<String> sent = [];
  bool closed = false;

  @override
  void send(String text) => sent.add(text);

  @override
  void close() => closed = true;

  void say(Json ev) => onText(jsonEncode(ev));

  List<String> get ops => [for (final s in sent) (jsonDecode(s) as Json)['op'] as String];
}

class FakeServer {
  final List<FakeSock> socks = [];
  final List<String> dialed = [];
  final Set<String> dead = {};
  int attempts = 0;
  bool fail = false;
  bool revoked = false;
  Duration? lastTimeout;

  Future<LinkSocket> open(
    LinkTarget t,
    LinkAddr a, {
    required Duration timeout,
    required void Function(String) onText,
    required void Function() onClosed,
  }) async {
    attempts++;
    dialed.add(a.addr);
    lastTimeout = timeout;
    if (revoked) throw const LinkRevoked();
    if (fail || dead.contains(a.addr)) throw const LinkError('could not connect');
    final s = FakeSock(a.addr, onText, onClosed);
    socks.add(s);
    return s;
  }

  FakeSock get last => socks.last;
}

const target = LinkTarget(host: '127.0.0.1', port: 7423, token: 't0k');

LinkTarget paired(List<String> addrs, {String key = 'k', String? preferred}) =>
    LinkTarget(addrs: [for (final a in addrs) LinkAddr(addr: a)], deviceToken: key, preferred: preferred);

void main() {
  group('a silent address, big texts', () {
    // Answers only when told to.
    ({PdLink link, FakeClock clock, List<String> dialed, void Function(String addr) answer, void Function(String addr) fail, Map<String, FakeSock> socks})
    slow() {
      final dialed = <String>[], waits = <String, Completer<LinkSocket>>{}, socks = <String, FakeSock>{};
      final clock = FakeClock();
      final link = PdLink(
        clock: clock,
        opener: (t, a, {required timeout, required onText, required onClosed}) {
          dialed.add(a.addr);
          socks[a.addr] = FakeSock(a.addr, onText, onClosed);
          return (waits[a.addr] = Completer<LinkSocket>()).future;
        },
      );
      return (
        link: link,
        clock: clock,
        dialed: dialed,
        answer: (a) => waits[a]!.complete(socks[a]),
        fail: (a) => waits[a]!.completeError(const LinkError('could not connect')),
        socks: socks,
      );
    }

    const wifi = '192.168.1.5:7423', tail = '100.88.14.7:7423';

    test('the next address is tried beside one that is silent; the first to answer is used', () async {
      final s = slow();
      s.link.connect(paired([wifi, tail]));
      await pumpEventQueue();
      expect(s.dialed, [wifi]);
      s.clock.advance(PdLink.nextAddrAfter);
      expect(s.dialed, [wifi, tail]);
      s.answer(tail);
      await pumpEventQueue();
      expect((s.link.online, s.link.status.addr), (true, tail));
      // The other one answers after all: closed, and nothing from it counts.
      s.answer(wifi);
      await pumpEventQueue();
      expect(s.socks[wifi]!.closed, isTrue);
      s.socks[wifi]!.onClosed();
      s.socks[wifi]!.say({'ev': 'hello', 'proto': 1});
      expect((s.link.online, s.link.status.addr, s.link.proto), (true, tail, 0));
    });

    test('an address that answers in time is the only one dialed', () async {
      final s = slow();
      s.link.connect(paired([wifi, tail]));
      await pumpEventQueue();
      s.answer(wifi);
      await pumpEventQueue();
      s.clock.advance(const Duration(seconds: 5));
      expect(s.link.online, isTrue);
      expect(s.dialed, [wifi]);
    });

    test('offline only once every address failed', () async {
      final s = slow();
      s.link.connect(paired([wifi, tail]));
      await pumpEventQueue();
      s.clock.advance(PdLink.nextAddrAfter);
      s.fail(tail);
      await pumpEventQueue();
      expect(s.link.status.state, LinkState.connecting);
      s.fail(wifi);
      await pumpEventQueue();
      expect(s.link.status.error, 'could not reach $wifi, $tail');
    });

    String ui(int from, String x, {int offset = 0, int pad = 40000}) =>
        '{"ev":"ui","from":$from,"id":"c1","meta":{},"n":9,"offset":$offset,"pending":[],"turns":["$x${'.' * pad}"],"win":[]}';

    test('texts behind a big one keep their order; an update a newer one replaces is skipped', () async {
      final server = FakeServer();
      final link = PdLink(opener: server.open, clock: FakeClock());
      final got = <String>[];
      link.on('ui', (e) => got.add(((e['turns'] as List).first as String).substring(0, 1)));
      link.on('note', (_) => got.add('note'));
      link.connect(target);
      await pumpEventQueue();
      link.send({'op': 'ui_attach', 'id': 'c1'});
      final s = server.last;
      s.onText(ui(3, 'a')); // being decoded
      s.onText(ui(3, 'b')); // c has all of it
      s.onText('{"ev":"note"}');
      s.onText(ui(2, 'c'));
      s.onText(ui(3, 'd', pad: 0)); // does not have c's turn 2
      expect(got, isEmpty);
      for (var i = 0; i < 100 && got.length < 4; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(got, ['a', 'note', 'c', 'd']);
    });

    test('a chat not open here is dropped before it is read; one that is open comes through', () async {
      final server = FakeServer();
      final link = PdLink(opener: server.open, clock: FakeClock());
      final got = <String>[];
      link.on('ui', (e) => got.add('ui ${e['id']}'));
      link.on('ui_page', (e) => got.add('page ${e['id']}'));
      link.connect(target);
      await pumpEventQueue();
      void say(String id) {
        // As the computer writes them (keys in order).
        server.last
          ..onText('{"ev":"ui","from":0,"id":"$id","meta":{},"offset":0,"turns":[]}')
          ..onText('{"cmds":[["a","b"]],"ev":"ui","from":0,"id":"$id","meta":{},"offset":0,"turns":[]}')
          ..onText('{"before":9,"ev":"ui_page","from":0,"id":"$id","n":9,"turns":[]}');
      }

      say('c1');
      expect(got, isEmpty);
      // Dropped unread: not even valid JSON, and nothing waits behind it.
      server.last.onText('{"ev":"ui","from":0,"id":"c1",${'x' * 100000}');
      link.send({'op': 'ui_attach', 'id': 'c1', 'v': 2, 'have': <Object>[]});
      say('c1');
      say('c2');
      expect(got, ['ui c1', 'ui c1', 'page c1']);
      got.clear();
      link.send({'op': 'ui_detach', 'id': 'c1'});
      say('c1');
      expect(got, isEmpty);
    });

    test('what came before the socket closed is handled before the close', () async {
      final server = FakeServer();
      final link = PdLink(opener: server.open, clock: FakeClock());
      final got = <String>[];
      link.on('ui', (_) => got.add('ui'));
      link.on('close', (_) => got.add('close'));
      link.connect(target);
      await pumpEventQueue();
      link.send({'op': 'ui_attach', 'id': 'c1'});
      server.last.onText(ui(0, 'a'));
      server.last.onClosed();
      expect(got, ['ui', 'close']);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(got, ['ui', 'close']);
    });
  });

  group('addresses', () {
    test('only local, private and Tailscale hosts are allowed (pair.rs vectors)', () {
      for (final ok in [
        '127.0.0.1:7423',
        '10.0.2.2:7433',
        '192.168.1.20:7423',
        '172.16.0.5:80',
        '100.88.14.7:7423',
        '100.127.255.1:1',
        'mac.tail1234.ts.net:7423',
        'localhost:7423',
        '169.254.1.1:80',
        '[::1]:7423',
        '[fd00::1]:7423',
        '[fe80::1]:7423',
        'https://mac.tail1234.ts.net',
      ]) {
        expect(isAllowedLinkHost(ok), isTrue, reason: ok);
      }
      for (final bad in [
        '8.8.8.8:7423',
        '100.128.0.1:7423',
        '172.32.0.1:80',
        'example.com:7423',
        'evil.ts.net.example.com:80',
        '192.168.1.20',
        '192.168.1.20:notaport',
        '192.168.1.20:0x10',
        '192.168.1.20:70000',
        '',
        ':7423',
        'foo bar.ts.net:80',
        '[2001:db8::1]:80',
        'https://example.com',
        'http://8.8.8.8:80',
      ]) {
        expect(isAllowedLinkHost(bad), isFalse, reason: bad);
      }
    });

    test('kinds', () {
      expect(linkAddrKind('100.88.14.7:7423'), 'tailscale');
      expect(linkAddrKind('mac.tail1234.ts.net:7423'), 'tailscale');
      expect(linkAddrKind('192.168.1.20:7423'), 'lan');
      expect(linkAddrKind('10.0.2.2:7433'), 'lan');
      expect(linkAddrKind('https://mac.tail1234.ts.net'), 'https');
      expect(const LinkAddr(addr: '10.0.2.2:7499', kind: 'tailscale').kind, 'tailscale', reason: 'stored kind wins');
    });

    test('access from hello', () {
      expect(accessFromHello({'ev': 'hello', 'view_only': true}), 'view');
      expect(accessFromHello({'ev': 'hello', 'view_only': false}), 'full');
      expect(accessFromHello({'ev': 'hello'}), isNull);
      expect(accessFromHello({'view_only': 'yes'}), isNull);
    });

    test('target urls: per-run token, paired key, IPv6, https, short form', () {
      expect(target.wsUri.toString(), 'ws://127.0.0.1:7423/ws?token=t0k');
      expect((target.host, target.port, target.addr, target.paired), ('127.0.0.1', 7423, '127.0.0.1:7423', false));
      final p = LinkTarget.parse('100.88.14.7:7500', 'key', paired: true);
      expect(p.wsUri.toString(), 'ws://100.88.14.7:7500/ws?dt=key&engine=1');
      expect(p.authUri.toString(), 'http://100.88.14.7:7500/auth?dt=key');
      expect((p.token, p.deviceToken, p.paired), ('key', 'key', true));
      expect(LinkTarget.parse('10.0.0.5', 'x').addr, '10.0.0.5:7423');
      final t = paired(['[fd7a::1]:7423', 'https://mac.tail1.ts.net', 'mac.tail1.ts.net:7423'], key: 'd');
      expect(t.wsUriFor(t.addrs[0]).toString(), 'ws://[fd7a::1]:7423/ws?dt=d&engine=1');
      expect(t.wsUriFor(t.addrs[1]).toString(), 'wss://mac.tail1.ts.net/ws?dt=d&engine=1');
      expect(t.authUriFor(t.addrs[1]).toString(), 'https://mac.tail1.ts.net/auth?dt=d');
      expect(t.wsUriFor(const LinkAddr(addr: 'mac.tail1.ts.net:8443', kind: 'https')).toString(), 'wss://mac.tail1.ts.net:8443/ws?dt=d&engine=1');
      expect(t.wsUriFor(t.addrs[2]).toString(), 'ws://mac.tail1.ts.net:7423/ws?dt=d&engine=1');
      // Contract form and short form agree.
      expect(LinkTarget(addrs: const [LinkAddr(addr: '127.0.0.1:7423')], token: 't0k'), target);
      expect(paired(['a:1']) == paired(['a:1'], preferred: 'a:1'), isFalse);
      expect(paired(['a:1']).sameKey(paired(['b:2'])), isTrue);
    });
  });

  test('connects, reads hello, sessions and workspaces, events by name', () async {
    final clock = FakeClock();
    final server = FakeServer();
    final link = PdLink(opener: server.open, clock: clock);
    final opened = <Json>[];
    link.on('open', opened.add);
    final ui = <Json>[];
    final sub = link.events('ui').listen(ui.add);
    final hellos = <Json>[];
    final hsub = link.hellos.listen(hellos.add);
    link.connect(target);
    await settle();
    expect(link.status.state, LinkState.up);
    expect(opened.length, 1);
    expect(server.last.ops, ['sessions']);
    server.last.say({'ev': 'hello', 'proto': 3, 'view_only': true, 'version': '0.7.0', 'tailscale': '100.88.14.7', 'device': 'Pixel 8'});
    server.last.say({
      'ev': 'sessions',
      'sessions': [
        {'id': 's1', 'label': 'a', 'status': 'idle', 'kind': 'claude-ui', 'ws': 'main'},
      ],
    });
    server.last.say({
      'ev': 'workspaces',
      'workspaces': [
        {'ws': 'main', 'root': '/p', 'name': 'p', 'open': true, 'sessions': 1, 'blocked': 0},
      ],
    });
    link.send({'op': 'ui_attach', 'id': 's1'});
    server.last.say({'ev': 'ui', 'id': 's1'});
    server.last.say({'ev': 'pong'});
    await settle();
    expect(link.proto, 3);
    expect(link.viewOnly, isTrue);
    expect((link.status.version, link.status.tailscale, link.status.device), ('0.7.0', '100.88.14.7', 'Pixel 8'));
    expect((link.status.addr, link.status.kind, link.status.encrypted), ('127.0.0.1:7423', 'lan', false));
    expect(link.status.sessions.single['id'], 's1');
    expect(link.status.workspaces.single.root, '/p');
    expect(ui.single['id'], 's1');
    expect(hellos.single['device'], 'Pixel 8');
    expect(link.send({'op': 'ui_attach', 'id': 's1'}), isTrue);
    // Playdown's greeting to the companion, relayed by an older companion
    // when Playdown starts again: ignored, the companion's hello stays.
    server.last.say({'ev': 'hello', 'v': 3, 'app': 'playdown', 'version': '0'});
    await settle();
    expect((link.proto, link.status.version, link.viewOnly), (3, '0.7.0', true));
    expect(hellos, hasLength(1));
    await sub.cancel();
    await hsub.cancel();
    link.dispose();
  });

  test('a late frame or close from an old socket is ignored (generation)', () async {
    final clock = FakeClock();
    final server = FakeServer();
    final link = PdLink(opener: server.open, clock: clock);
    final got = <Json>[];
    link.on('ui', got.add);
    link.connect(target);
    await settle();
    final old = server.last;
    link.connect(target); // a new socket
    await settle();
    expect(old.closed, isTrue);
    // (Both chats open here, so only the socket decides.)
    link.send({'op': 'ui_attach', 'id': 'x'});
    link.send({'op': 'ui_attach', 'id': 'y'});
    old.say({'ev': 'ui', 'id': 'x'});
    old.onClosed();
    expect(got, isEmpty);
    expect(link.status.state, LinkState.up);
    server.last.say({'ev': 'ui', 'id': 'y'});
    expect(got.single['id'], 'y');
    link.dispose();
  });

  test('backs off 1 -> 10 s with jitter, then connects', () async {
    final clock = FakeClock();
    final server = FakeServer()..fail = true;
    final link = PdLink(opener: server.open, clock: clock);
    link.connect(target);
    await settle();
    expect(link.status.state, LinkState.down);
    final waits = <int>[];
    for (var i = 0; i < 6; i++) {
      final t = clock.timers.where((t) => t.isActive).single;
      final ms = t.due.difference(clock.now()).inMilliseconds;
      waits.add(ms);
      clock.advance(Duration(milliseconds: ms));
      await settle();
    }
    final base = [1000, 2000, 4000, 8000, 10000, 10000];
    for (var i = 0; i < 6; i++) {
      expect(waits[i], inInclusiveRange(base[i], base[i] + 250));
    }
    server.fail = false;
    clock.advance(const Duration(seconds: 11));
    await settle();
    expect(link.status.state, LinkState.up);
    link.dispose();
  });

  test('pings every 15 s; a link silent for 40 s is dropped and reopened', () async {
    final clock = FakeClock();
    final server = FakeServer();
    final link = PdLink(opener: server.open, clock: clock);
    final closes = <Json>[];
    link.on('close', closes.add);
    link.connect(target);
    await settle();
    final first = server.last;
    clock.advance(const Duration(seconds: 15));
    expect(first.ops.where((o) => o == 'ping').length, 1);
    first.say({'ev': 'pong'});
    clock.advance(const Duration(seconds: 15));
    clock.advance(const Duration(seconds: 15));
    expect(first.ops.where((o) => o == 'ping').length, 3);
    clock.advance(const Duration(seconds: 15)); // 45 s since the pong
    await settle();
    expect(first.closed, isTrue);
    expect(closes.length, 1);
    expect(server.socks.length, 2);
    expect(link.status.state, LinkState.up);
    link.dispose();
  });

  test('background: no pings, closed after the grace period, reopened on resume', () async {
    final clock = FakeClock();
    final server = FakeServer();
    final link = PdLink(opener: server.open, clock: clock, backgroundGrace: const Duration(seconds: 30));
    link.connect(target);
    await settle();
    final s = server.last;
    link.paused();
    expect(link.background, isTrue);
    clock.advance(const Duration(seconds: 29));
    expect(s.ops.where((o) => o == 'ping'), isEmpty);
    expect(s.closed, isFalse);
    clock.advance(const Duration(seconds: 2));
    await settle();
    expect(s.closed, isTrue);
    expect(link.status.state, LinkState.down);
    clock.advance(const Duration(minutes: 5));
    await settle();
    expect(server.attempts, 1); // no reconnect in the background
    link.resumed();
    await settle();
    expect(server.attempts, 2);
    expect(link.status.state, LinkState.up);
    link.dispose();
  });

  test('resume with the socket still open: a ping, dropped if nothing comes in 3 s', () async {
    final clock = FakeClock();
    final server = FakeServer();
    final link = PdLink(opener: server.open, clock: clock);
    link.connect(target);
    await settle();
    final s = server.last;
    link.paused();
    clock.advance(const Duration(seconds: 5));
    link.resumed();
    expect(s.ops.last, 'ping');
    clock.advance(const Duration(seconds: 3));
    await settle();
    expect(s.closed, isTrue);
    expect(server.socks.length, 2);
    link.dispose();
  });

  test('resume with a request in flight: the ping gets longer before the socket is dropped (W4-DEV-2)', () async {
    final clock = FakeClock();
    final server = FakeServer();
    final link = PdLink(opener: server.open, clock: clock);
    link.connect(target);
    await settle();
    final s = server.last;
    link.paused();
    clock.advance(const Duration(seconds: 8)); // in the system picker
    // The picked file's upload goes out as the app comes back.
    final upload = link.rpc<Object?>('import_file', const {'dir': '/p', 'name': 'w4pic.png'}, const Duration(seconds: 60));
    link.resumed();
    clock.advance(const Duration(seconds: 3));
    await settle();
    expect(s.closed, isFalse); // the ping may sit behind the upload frame
    clock.advance(const Duration(seconds: 2));
    s.say({'ev': 'pong'});
    clock.advance(const Duration(seconds: 10));
    await settle();
    expect(s.closed, isFalse);
    final rid = (jsonDecode(s.sent.firstWhere((x) => x.contains('import_file'))) as Json)['rid'];
    s.say({'ev': 'rpc_result', 'rid': rid, 'ok': true, 'result': '/p/w4pic.png'});
    expect(await upload, '/p/w4pic.png');
    link.dispose();
  });

  test('resume with a request in flight and nothing heard: dropped after the longer wait', () async {
    final clock = FakeClock();
    final server = FakeServer();
    final link = PdLink(opener: server.open, clock: clock);
    link.connect(target);
    await settle();
    final s = server.last;
    link.paused();
    clock.advance(const Duration(seconds: 8));
    final upload = expectLater(
      link.rpc<Object?>('import_file', const {}, const Duration(seconds: 60)),
      throwsA(isA<LinkError>()),
    );
    link.resumed();
    clock.advance(const Duration(seconds: 3) + PdLink.busyPongWait);
    await settle();
    expect(s.closed, isTrue);
    await upload;
    link.dispose();
  });

  test('rpc: result, error, timeout, and failed when the link drops', () async {
    final clock = FakeClock();
    final server = FakeServer();
    final link = PdLink(opener: server.open, clock: clock);
    link.connect(target);
    await settle();
    final ok = link.rpc<Json>('read_file', {'path': '/a'});
    final sent = jsonDecode(server.last.sent.last) as Json;
    expect(sent['op'], 'rpc');
    expect(sent['cmd'], 'read_file');
    server.last.say({'ev': 'rpc_result', 'rid': sent['rid'], 'ok': true, 'result': {'text': 'hi'}});
    expect((await ok)['text'], 'hi');
    final bad = link.rpc<Object?>('x');
    final rid = (jsonDecode(server.last.sent.last) as Json)['rid'];
    server.last.say({'ev': 'rpc_result', 'rid': rid, 'ok': false, 'error': 'not available remotely'});
    await expectLater(bad, throwsA(isA<LinkError>()));
    final slow = link.rpc<Object?>('slow', const {}, const Duration(seconds: 5));
    clock.advance(const Duration(seconds: 5));
    await expectLater(slow, throwsA(isA<LinkError>()));
    final lost = link.rpc<Object?>('lost');
    server.last.onClosed();
    await expectLater(lost, throwsA(isA<LinkError>()));
    link.dispose();
  });

  test('revoked: refused, never retried', () async {
    final clock = FakeClock();
    final server = FakeServer()..revoked = true;
    final link = PdLink(opener: server.open, clock: clock);
    link.connect(LinkTarget.parse('127.0.0.1:7423', 'k', paired: true));
    await settle();
    expect(link.status.state, LinkState.refused);
    expect(link.status.error, 'revoked');
    expect(link.status.removed, isTrue);
    clock.advance(const Duration(minutes: 1));
    link.resumed();
    link.retryNow();
    await settle();
    expect(server.attempts, 1);
    link.dispose();
  });

  test('hub: one link per computer, paused and resumed together', () async {
    final clock = FakeClock();
    final server = FakeServer();
    final hub = LinkHub(opener: server.open, clock: clock);
    hub.connect('a', target);
    hub.connect('b', const LinkTarget(host: '10.0.0.2', port: 7423, token: 'x'));
    hub.connect('a', target); // same target: no new socket
    await settle();
    expect(server.socks.length, 2);
    expect(identical(hub.link('a'), hub.link('a')), isTrue);
    hub.paused();
    clock.advance(const Duration(seconds: 31));
    await settle();
    expect(server.socks.every((s) => s.closed), isTrue);
    hub.resumed();
    await settle();
    expect(server.socks.length, 4);
    hub.dispose();
  });

  test('disconnect tells the chats the link is gone', () async {
    final clock = FakeClock();
    final server = FakeServer();
    final link = PdLink(opener: server.open, clock: clock);
    final closes = <Json>[];
    link.on('close', closes.add);
    link.connect(target);
    await settle();
    expect(link.online, isTrue);
    link.disconnect();
    expect(closes.length, 1);
    expect(link.online, isFalse);
    link.disconnect(); // already down: no second close
    expect(closes.length, 1);
    link.dispose();
  });

  group('several addresses (PAIR-4)', () {
    test('a dead first address: the second answers, and is tried first next time', () async {
      final clock = FakeClock();
      final server = FakeServer()..dead.add('10.0.2.2:1');
      final link = PdLink(opener: server.open, clock: clock);
      link.connect(paired(['10.0.2.2:1', '10.0.2.2:7499']));
      await settle();
      expect(server.dialed, ['10.0.2.2:1', '10.0.2.2:7499']);
      expect(server.lastTimeout, const Duration(seconds: 4));
      expect((link.status.state, link.status.addr, link.status.kind), (LinkState.up, '10.0.2.2:7499', 'lan'));
      expect(server.last.addr, '10.0.2.2:7499');
      server.last.onClosed();
      clock.advance(const Duration(seconds: 2));
      await settle();
      expect(server.dialed.skip(2).first, '10.0.2.2:7499', reason: 'last good first');
      expect(link.status.state, LinkState.up);
      link.dispose();
    });

    test('the stored preferred address goes first; Tailscale kind shows', () async {
      final clock = FakeClock();
      final server = FakeServer();
      final link = PdLink(opener: server.open, clock: clock);
      link.connect(paired(['192.168.1.20:7423', '100.88.14.7:7423'], preferred: '100.88.14.7:7423'));
      await settle();
      expect(server.dialed, ['100.88.14.7:7423']);
      expect((link.status.addr, link.status.kind, link.status.encrypted), ('100.88.14.7:7423', 'tailscale', true));
      link.dispose();
    });

    test('a paired computer never dials an address outside the allowed hosts', () async {
      final clock = FakeClock();
      final server = FakeServer();
      final link = PdLink(opener: server.open, clock: clock);
      link.connect(paired(['8.8.8.8:7423', '10.0.0.2:7423', '10.0.0.2:7423']));
      await settle();
      expect(server.dialed, ['10.0.0.2:7423']);
      link.connect(paired(['8.8.8.8:7423']));
      await settle();
      expect(server.dialed, ['10.0.0.2:7423']);
      expect(link.status.state, LinkState.down);
      expect(link.status.error, contains('no address'));
      link.dispose();
    });

    test('every address dead: down, the error names them, backoff retries all', () async {
      final clock = FakeClock();
      final server = FakeServer()..fail = true;
      final link = PdLink(opener: server.open, clock: clock);
      link.connect(paired(['10.0.0.1:7423', '10.0.0.2:7423']));
      await settle();
      expect(link.status.state, LinkState.down);
      expect(link.status.error, 'could not reach 10.0.0.1:7423, 10.0.0.2:7423');
      clock.advance(const Duration(milliseconds: 1250));
      await settle();
      expect(server.dialed.length, 4);
      link.dispose();
    });

    test('a 401 on the first address stops at once: removed, the others untried', () async {
      final clock = FakeClock();
      final server = FakeServer()..revoked = true;
      final hub = LinkHub(opener: server.open, clock: clock);
      final notices = <LinkNotice>[];
      final sub = hub.notices.listen(notices.add);
      final t = paired(['10.0.0.1:7423', '10.0.0.2:7423']);
      hub.connect('a', t);
      await settle();
      expect(server.dialed, ['10.0.0.1:7423']);
      expect(hub.link('a').status.removed, isTrue);
      expect(notices.whereType<LinkRemoved>().single.computer, 'a');
      // The store feeding the same pairing again does not retry it...
      hub.connect('a', t);
      hub.connect('a', paired(['10.0.0.2:7423']));
      hub.retryNow('a');
      clock.advance(const Duration(minutes: 1));
      await settle();
      expect(server.attempts, 1);
      // ...a new pairing (new key) does.
      server.revoked = false;
      hub.connect('a', paired(['10.0.0.1:7423'], key: 'new'));
      await settle();
      expect(hub.link('a').status.state, LinkState.up);
      await sub.cancel();
      hub.dispose();
    });

    test('new addresses for the same key keep the open socket and are used next time', () async {
      final clock = FakeClock();
      final server = FakeServer();
      final hub = LinkHub(opener: server.open, clock: clock);
      hub.connect('a', paired(['10.0.0.1:7423']));
      await settle();
      final s = server.last;
      hub.connect('a', paired(['10.0.0.9:7423', '10.0.0.1:7423']));
      await settle();
      expect(server.socks.length, 1);
      expect(s.closed, isFalse);
      expect(hub.link('a').target!.addrs.first.addr, '10.0.0.9:7423');
      // The answered address is gone from the new list: back to the stored order.
      hub.connect('a', paired(['10.0.0.9:7423']));
      s.onClosed();
      clock.advance(const Duration(seconds: 2));
      await settle();
      expect(server.dialed.last, '10.0.0.9:7423');
      hub.dispose();
    });
  });

  group('retry, last online, hello write-back (PAIR-4, PAIR-5)', () {
    test('retryNow skips the backoff wait; nothing to do while up', () async {
      final clock = FakeClock();
      final server = FakeServer()..fail = true;
      final link = PdLink(opener: server.open, clock: clock);
      link.connect(target);
      await settle();
      for (var i = 0; i < 4; i++) {
        clock.advance(const Duration(seconds: 11));
        await settle();
      }
      final before = server.attempts;
      server.fail = false;
      link.retryNow();
      await settle();
      expect(server.attempts, before + 1);
      expect(link.status.state, LinkState.up);
      link.retryNow();
      await settle();
      expect(server.attempts, before + 1);
      // The backoff is back at 1 s after the retry.
      server.fail = true;
      server.last.onClosed();
      final t = clock.timers.where((t) => t.isActive && t.period == null).single;
      expect(t.due.difference(clock.now()).inMilliseconds, inInclusiveRange(1000, 1250));
      link.dispose();
    });

    test('online and offline notices carry when the computer was last heard', () async {
      final clock = FakeClock();
      final server = FakeServer();
      final link = PdLink(id: 'a', opener: server.open, clock: clock);
      final notices = <LinkNotice>[];
      final sub = link.notices.listen(notices.add);
      final t0 = clock.now();
      link.connect(paired(['10.0.0.1:7423']));
      await settle();
      expect(link.status.lastOnline, t0);
      clock.advance(const Duration(seconds: 10));
      server.last.say({'ev': 'pong'});
      final heard = clock.now();
      clock.advance(const Duration(seconds: 20));
      server.fail = true;
      server.last.onClosed(); // companion killed
      await settle();
      expect(link.status.state, LinkState.down);
      expect(link.status.lastOnline, heard);
      final on = notices.whereType<LinkOnline>().single;
      expect((on.computer, on.at, on.addr, on.kind), ('a', t0, '10.0.0.1:7423', 'lan'));
      expect(notices.whereType<LinkOffline>().single.lastOnline, heard);
      // Retries keep failing: no more offline notices, lastOnline stays.
      clock.advance(const Duration(seconds: 30));
      await settle();
      expect(notices.whereType<LinkOffline>().length, 1);
      expect(link.status.lastOnline, heard);
      await sub.cancel();
      link.dispose();
    });

    test('a computer gone silent (SIGSTOP) shows offline since the last frame', () async {
      final clock = FakeClock();
      final server = FakeServer();
      final link = PdLink(opener: server.open, clock: clock);
      link.connect(paired(['10.0.0.1:7423']));
      await settle();
      server.fail = true; // asleep: reconnects fail too
      final t0 = clock.now();
      clock.advance(const Duration(seconds: 45));
      await settle();
      expect(link.status.state, LinkState.down);
      expect(link.status.lastOnline, t0);
      server.fail = false; // SIGCONT
      clock.advance(const Duration(seconds: 3));
      await settle();
      expect(link.status.state, LinkState.up);
      link.dispose();
    });

    test('hello notices: access write-back, addresses from S-C2, an old companion says nothing', () async {
      final clock = FakeClock();
      final server = FakeServer();
      final hub = LinkHub(opener: server.open, clock: clock);
      final hellos = <LinkHello>[];
      final sub = hub.notices.listen((n) {
        if (n is LinkHello) hellos.add(n);
      });
      hub.connect('a', paired(['10.0.0.1:7423']));
      await settle();
      server.last.say({
        'ev': 'hello',
        'proto': 3,
        'version': '0.7.0',
        'view_only': false,
        'tailscale': null,
        'device': 'Pixel 8',
        'addrs': [
          {'addr': '100.88.14.7:7423', 'kind': 'tailscale'},
          {'addr': '8.8.8.8:7423', 'kind': 'lan'},
          {'addr': 'https://mac.tail1.ts.net', 'kind': 'https'},
        ],
      });
      await settle();
      final h = hellos.single;
      expect((h.computer, h.access, h.version, h.proto, h.tailscale, h.device), ('a', 'full', '0.7.0', 3, null, 'Pixel 8'));
      expect(h.addrs, const [
        LinkAddr(addr: '100.88.14.7:7423', kind: 'tailscale'),
        LinkAddr(addr: 'https://mac.tail1.ts.net', kind: 'https'),
      ]);
      server.last.say({'ev': 'hello', 'proto': 2});
      await settle();
      expect((hellos.last.access, hellos.last.addrs), (null, null));
      expect(hub.link('a').status.viewOnly, isFalse, reason: 'kept when hello does not say');
      await sub.cancel();
      hub.dispose();
    });

    test('access changed on the computer: closed, reconnected, view only from the new hello', () async {
      final clock = FakeClock();
      final server = FakeServer();
      final link = PdLink(opener: server.open, clock: clock);
      link.connect(paired(['10.0.0.1:7423']));
      await settle();
      server.last.say({'ev': 'hello', 'proto': 3, 'view_only': false});
      server.last.onClosed(); // no reason frame (today's companion)
      clock.advance(const Duration(milliseconds: 1250));
      await settle();
      expect(server.socks.length, 2);
      server.last.say({'ev': 'hello', 'proto': 3, 'view_only': true});
      expect(link.viewOnly, isTrue);
      link.dispose();
    });

    test('a bye frame (S-C5) reconnects at once instead of after the backoff', () async {
      final clock = FakeClock();
      final server = FakeServer();
      final link = PdLink(opener: server.open, clock: clock);
      final byes = <Json>[];
      link.on('bye', byes.add);
      link.connect(paired(['10.0.0.1:7423']));
      await settle();
      server.revoked = true;
      server.last.say({'ev': 'bye', 'why': 'revoked'});
      server.last.onClosed();
      await settle();
      expect(byes.single['why'], 'revoked');
      expect(server.attempts, 2);
      expect(link.status.removed, isTrue);
      link.dispose();
    });
  });

  group('kept connected in the background (LinkHub.paused keep)', () {
    test('kept computers stay open and keep pinging; the others close', () async {
      final clock = FakeClock();
      final server = FakeServer();
      final hub = LinkHub(opener: server.open, clock: clock);
      hub.connect('a', paired(['10.0.0.1:7423']));
      hub.connect('b', paired(['10.0.0.2:7423']));
      await settle();
      final a = server.socks.firstWhere((s) => s.addr == '10.0.0.1:7423');
      final b = server.socks.firstWhere((s) => s.addr == '10.0.0.2:7423');
      hub.paused(keep: {'a'});
      clock.advance(const Duration(seconds: 31));
      await settle();
      expect(a.closed, isFalse);
      expect(a.ops.where((o) => o == 'ping'), isNotEmpty);
      expect(b.closed, isTrue);
      // A link made while in the background follows the keep set.
      hub.link('c');
      expect(hub.link('c').background, isTrue);
      // Keep-connected switched off for a while in the background: a closes too.
      hub.paused();
      clock.advance(const Duration(seconds: 31));
      await settle();
      expect(a.closed, isTrue);
      // Switched on again: a reopens without waiting for the app.
      hub.paused(keep: {'a'});
      await settle();
      expect(hub.link('a').online, isTrue);
      expect(hub.link('b').online, isFalse);
      hub.resumed();
      await settle();
      expect(hub.link('b').online, isTrue);
      hub.dispose();
    });

    test('a kept computer that drops in the background reconnects there', () async {
      final clock = FakeClock();
      final server = FakeServer();
      final hub = LinkHub(opener: server.open, clock: clock);
      hub.connect('a', paired(['10.0.0.1:7423']));
      await settle();
      hub.paused(keep: {'a'});
      server.last.onClosed();
      clock.advance(const Duration(milliseconds: 1250));
      await settle();
      expect(server.socks.length, 2);
      expect(hub.link('a').online, isTrue);
      hub.dispose();
    });
  });

  group('dart:io socket against a local companion stand-in', () {
    HttpServer? srv;
    HttpOverrides? saved;
    var auths = 0;

    setUp(() async {
      // The test binding answers every HTTP request with 400; these tests need the real network.
      saved = HttpOverrides.current;
      HttpOverrides.global = null;
      auths = 0;
      srv = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      srv!.listen((req) async {
        final q = req.uri.queryParameters;
        if (req.uri.path == '/auth') {
          auths++;
          req.response.statusCode = q['dt'] == 'good' ? 204 : 401;
          await req.response.close();
          return;
        }
        if (req.uri.path == '/ws' && (q['dt'] == 'good' || q['token'] == 'run')) {
          final ws = await WebSocketTransformer.upgrade(req);
          ws.add(jsonEncode({'ev': 'hello', 'proto': 3, 'view_only': false, 'device': q['dt'] == null ? null : 'Pixel 8'}));
          ws.listen((m) {
            if (m == '{"op":"ping"}') ws.add('{"ev":"pong"}');
          });
          return;
        }
        req.response.statusCode = 401;
        await req.response.close();
      });
    });

    tearDown(() async {
      await srv?.close(force: true);
      HttpOverrides.global = saved;
    });

    Future<void> until(bool Function() ok) async {
      for (var i = 0; i < 100 && !ok(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }

    test('dead address then the live one: connected on the second, hello read', () async {
      final link = PdLink(connectTimeout: const Duration(seconds: 2));
      link.connect(paired(['127.0.0.1:1', '127.0.0.1:${srv!.port}'], key: 'good'));
      await until(() => link.online && link.status.device != null);
      expect(link.online, isTrue);
      expect(link.status.addr, '127.0.0.1:${srv!.port}');
      expect(link.status.device, 'Pixel 8');
      expect(auths, 0, reason: 'a dead address is not asked /auth');
      link.dispose();
    });

    test('removed device: 401, /auth confirms, refused', () async {
      final link = PdLink(connectTimeout: const Duration(seconds: 2));
      link.connect(paired(['127.0.0.1:${srv!.port}'], key: 'bad'));
      await until(() => link.status.state == LinkState.refused);
      expect(link.status.removed, isTrue);
      expect(auths, 1);
      link.dispose();
    });

    test('a per-run token refused is never "removed"', () async {
      final ok = await openIoSocket(
        LinkTarget(host: '127.0.0.1', port: srv!.port, token: 'run'),
        LinkAddr(addr: '127.0.0.1:${srv!.port}'),
        timeout: const Duration(seconds: 2),
        onText: (_) {},
        onClosed: () {},
      );
      ok.close();
      await expectLater(
        openIoSocket(
          LinkTarget(host: '127.0.0.1', port: srv!.port, token: 'nope'),
          LinkAddr(addr: '127.0.0.1:${srv!.port}'),
          timeout: const Duration(seconds: 2),
          onText: (_) {},
          onClosed: () {},
        ),
        throwsA(isA<LinkError>()),
      );
      expect(auths, 0);
    });
  });
}
