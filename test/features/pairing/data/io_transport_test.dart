// The real HTTP path (IoPairTransport + PairClient) against a small fake
// companion on 127.0.0.1, written on raw sockets so the test sees exactly when
// the app closes the connection (Cancel → the companion logs `left`).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/pairing/data/pair_client.dart';
import 'package:playdown_mobile/features/pairing/data/pairing.dart';

/// A request the fake companion read.
class Req {
  Req(this.method, this.path, this.body);

  final String method, path, body;
}

/// What the fake answers: raw HTTP text, or null to never answer.
typedef Reply = Future<String?> Function(Req r);

class FakeCompanion {
  FakeCompanion._(this._server, this.reply) {
    _server.listen(_serve);
  }

  static Future<FakeCompanion> start(Reply reply) async =>
      FakeCompanion._(await ServerSocket.bind(InternetAddress.loopbackIPv4, 0), reply);

  final ServerSocket _server;
  final Reply reply;
  final requests = <Req>[];

  /// Completes with the request of a connection the client closed before it
  /// got its answer (the companion's `left`).
  final left = Completer<Req>();

  String get addr => '127.0.0.1:${_server.port}';

  Future<void> close() => _server.close();

  void _serve(Socket s) {
    final buf = <int>[];
    Req? req;
    var answered = false;
    s.listen(
      (data) async {
        buf.addAll(data);
        if (req != null) return;
        final text = latin1.decode(buf);
        final end = text.indexOf('\r\n\r\n');
        if (end < 0) return;
        final head = text.substring(0, end).split('\r\n');
        final len = head
            .where((l) => l.toLowerCase().startsWith('content-length:'))
            .map((l) => int.parse(l.split(':')[1].trim()))
            .fold(0, (a, b) => b);
        if (buf.length < end + 4 + len) return;
        final parts = head.first.split(' ');
        req = Req(parts[0], parts[1], utf8.decode(buf.sublist(end + 4, end + 4 + len)));
        requests.add(req!);
        final out = await reply(req!);
        if (out == null) return;
        answered = true;
        try {
          s.add(utf8.encode(out));
          await s.flush();
          await s.close();
        } catch (_) {}
      },
      onDone: () {
        if (req != null && !answered && !left.isCompleted) left.complete(req);
        s.destroy();
      },
      onError: (_) {},
    );
  }
}

String http(int status, Object body) {
  final b = utf8.encode(body is String ? body : jsonEncode(body));
  return 'HTTP/1.1 $status X\r\ncontent-type: application/json\r\ncontent-length: ${b.length}\r\nconnection: close\r\n\r\n${utf8.decode(b)}';
}

const info = {'name': 'Fake Mac', 'proto': 3, 'version': '0.7.0', 'pairing': true};

void main() {
  // flutter_test's binding answers every HttpClient request with a 400 mock;
  // these tests talk to a real socket on 127.0.0.1.
  setUp(() => HttpOverrides.global = null);

  test('full pairing over real HTTP; the companion sees the same digits', () async {
    late String serverConfirm;
    final c = await FakeCompanion.start((r) async {
      if (r.path == '/info') return http(200, info);
      final b = jsonDecode(r.body) as Map<String, dynamic>;
      serverConfirm = confirmDigits(b['code'] as String, b['nonce'] as String);
      await Future<void>.delayed(const Duration(milliseconds: 100)); // a person decides
      return http(200, {'token': 'tok', 'access': 'full', 'deviceId': 'd1', 'computerName': 'Fake Mac'});
    });
    addTearDown(c.close);
    final s = startPairing(addrs: [c.addr], code: 'K7Q2-9XMF', deviceName: 'Pixel 8', platform: 'Android 14');
    final waiting = s.progress.firstWhere((p) => p is PairWaiting);
    final r = await s.result;
    expect((await waiting as PairWaiting).confirm, serverConfirm);
    expect((r.token, r.access, r.deviceId, r.computerName, r.addr), ('tok', 'full', 'd1', 'Fake Mac', c.addr));
    expect(c.requests.map((q) => '${q.method} ${q.path}'), ['GET /info', 'POST /pair']);
    final body = jsonDecode(c.requests[1].body) as Map<String, dynamic>;
    expect(body.keys, unorderedEquals(['code', 'deviceName', 'platform', 'nonce']));
    expect(body['nonce'], matches(RegExp(r'^[0-9a-f]{32}$')));
  });

  test('error answers come through with their code', () async {
    final c = await FakeCompanion.start(
      (r) async => r.path == '/info' ? http(200, info) : http(403, {'error': 'declined'}),
    );
    addTearDown(c.close);
    final s = startPairing(addrs: [c.addr], code: 'K7Q2-9XMF', deviceName: 'P', platform: 'A');
    await expectLater(s.result, throwsA(const PairError('declined')));
  });

  test('a refused first address, then the live one', () async {
    final c = await FakeCompanion.start(
      (r) async => r.path == '/info' ? http(200, info) : http(200, {'token': 't', 'access': 'view', 'deviceId': 'd'}),
    );
    addTearDown(c.close);
    final r = await startPairing(
      addrs: ['127.0.0.1:1', c.addr],
      code: 'K7Q2-9XMF',
      deviceName: 'P',
      platform: 'A',
    ).result;
    expect(r.addr, c.addr);
    expect(r.access, 'view');
  });

  test('nothing listening → unreachable quickly', () async {
    final sw = Stopwatch()..start();
    final s = startPairing(addrs: ['127.0.0.1:1'], code: 'K7Q2-9XMF', deviceName: 'P', platform: 'A');
    await expectLater(s.result, throwsA(const PairError('unreachable', tried: ['127.0.0.1:1'])));
    expect(sw.elapsed, lessThan(const Duration(seconds: 3)));
  });

  test('Cancel while waiting closes the connection: the companion sees the app leave', () async {
    final c = await FakeCompanion.start((r) async => r.path == '/info' ? http(200, info) : null); // nobody decides
    addTearDown(c.close);
    final s = startPairing(addrs: [c.addr], code: 'K7Q2-9XMF', deviceName: 'P', platform: 'A');
    await s.progress.firstWhere((p) => p is PairWaiting);
    await Future<void>.delayed(const Duration(milliseconds: 100)); // /pair is on the wire
    s.cancel();
    await expectLater(s.result, throwsA(const PairError('user_cancelled')));
    final gone = await c.left.future.timeout(const Duration(seconds: 3));
    expect(gone.path, '/pair');
  });

  test('no decision within the wait → timeout, and the connection is closed', () async {
    final c = await FakeCompanion.start((r) async => r.path == '/info' ? http(200, info) : null);
    addTearDown(c.close);
    const t = PairTimeouts(pairWait: Duration(milliseconds: 300));
    final s = const PairClient(timeouts: t).start(addrs: [c.addr], code: 'K7Q2-9XMF', deviceName: 'P', platform: 'A');
    await expectLater(s.result, throwsA(const PairError('timeout')));
    expect((await c.left.future.timeout(const Duration(seconds: 3))).path, '/pair');
  });

  test('a silent /info → that address is skipped after its read timeout', () async {
    final c = await FakeCompanion.start((r) async => null);
    addTearDown(c.close);
    const t = PairTimeouts(infoRead: Duration(milliseconds: 200));
    final s = const PairClient(timeouts: t).start(addrs: [c.addr], code: 'K7Q2-9XMF', deviceName: 'P', platform: 'A');
    await expectLater(s.result, throwsA(PairError('unreachable', tried: [c.addr])));
  });

  group('IoPairTransport', () {
    test('reads a chunked body', () async {
      final c = await FakeCompanion.start(
        (r) async => 'HTTP/1.1 200 OK\r\ntransfer-encoding: chunked\r\n\r\n5\r\nhello\r\n6\r\n world\r\n0\r\n\r\n',
      );
      addTearDown(c.close);
      final t = IoPairTransport();
      addTearDown(t.close);
      final r = await t.request(
        c.addr,
        'GET',
        '/info',
        connect: const Duration(seconds: 2),
        read: const Duration(seconds: 2),
      );
      expect((r.status, r.body), (200, 'hello world'));
    });

    test('status and body of an error answer', () async {
      final c = await FakeCompanion.start((r) async => http(403, {'error': 'invalid_or_expired'}));
      addTearDown(c.close);
      final t = IoPairTransport();
      addTearDown(t.close);
      final r = await t.request(
        c.addr,
        'POST',
        '/pair',
        body: '{}',
        connect: const Duration(seconds: 2),
        read: const Duration(seconds: 2),
      );
      expect(r.status, 403);
      expect(r.body, contains('invalid_or_expired'));
      expect(c.requests.single.body, '{}');
    });

    test('a silent server times out with PairTimedOut', () async {
      final c = await FakeCompanion.start((r) async => null);
      addTearDown(c.close);
      final t = IoPairTransport();
      addTearDown(t.close);
      await expectLater(
        t.request(c.addr, 'GET', '/info', connect: const Duration(seconds: 1), read: const Duration(milliseconds: 200)),
        throwsA(isA<PairTimedOut>()),
      );
    });

    test('an answer over 1 MiB is refused', () async {
      final big = 'x' * (IoPairTransport.maxBody + 10);
      final c = await FakeCompanion.start((r) async => http(200, big));
      addTearDown(c.close);
      final t = IoPairTransport();
      addTearDown(t.close);
      await expectLater(
        t.request(c.addr, 'GET', '/info', connect: const Duration(seconds: 2), read: const Duration(seconds: 5)),
        throwsA(isNot(isA<PairTimedOut>())),
      );
    });

    test('close() ends a waiting request at once', () async {
      final c = await FakeCompanion.start((r) async => null);
      addTearDown(c.close);
      final t = IoPairTransport();
      final f = t.request(
        c.addr,
        'GET',
        '/pair',
        connect: const Duration(seconds: 1),
        read: const Duration(seconds: 30),
      );
      final sw = Stopwatch()..start();
      Timer(const Duration(milliseconds: 200), t.close);
      await expectLater(f, throwsA(anything));
      expect(sw.elapsed, lessThan(const Duration(seconds: 3)));
      await expectLater(
        t.request(c.addr, 'GET', '/info', connect: const Duration(seconds: 1), read: const Duration(seconds: 1)),
        throwsA(isA<StateError>()),
      );
    });
  });
}
